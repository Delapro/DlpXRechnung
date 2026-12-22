using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Mail;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using s2industries.ZUGFeRD;

namespace DlpXRechnung
{
    internal static class InvoiceBuilder
    {
        internal static InvoiceDescriptor Create(XElement root, ExportSettings settings)
        {
            var head = Transfer.Section(root, "Head");
            var seller = Transfer.Section(root, "Seller");
            var buyer = Transfer.Section(root, "Buyer");
            var payment = Transfer.Section(root, "Payment");
            var totals = Transfer.Section(root, "Totals");
            var taxes = Transfer.Section(root, "Taxes");
            var lines = Transfer.Section(root, "Lines");
            var date = head.Date("InvoiceDate", true).Value;
            var currency = Transfer.Code<CurrencyCodes>(head.Required("Currency"), "Head/Currency");
            var id = head.Required("InvoiceNo");
            var invoice = InvoiceDescriptor.CreateInvoice(id, date, currency, id);
            invoice.Type = DocumentType(head.Required("DocumentType"));
            invoice.ReferenceOrderNo = NullIfEmpty(head.Text("BuyerReference"));
            invoice.ActualDeliveryDate = head.Date("DeliveryDate");
            if (settings.IsXRechnung)
            {
                if (invoice.ReferenceOrderNo == null) throw new InputException("BT-10 BuyerReference fehlt (XRechnung).");
                invoice.BusinessProcess = "urn:fdc:peppol.eu:2017:poacc:billing:01:1.0";
            }
            // OrderNo is the laboratory's own order number, not a buyer purchase order.
            // Keep the reference as text; an actual buyer order can be supplied separately.
            var notes = new List<string>();
            var ownOrder = head.Text("OrderNo");
            if (ownOrder != "") notes.Add("DeLaPro-Auftrag: " + ownOrder + (head.Text("OrderPart") == "" ? "" : "-" + head.Text("OrderPart")));
            if (head.Text("BuyerOrderNo") != "") invoice.SetBuyerOrderReferenceDocument(head.Text("BuyerOrderNo"), head.Date("BuyerOrderDate"));
            if (invoice.Type == InvoiceType.Correction || invoice.Type == InvoiceType.CreditNote)
            {
                // The old transfer has no preceding invoice number. Never substitute OrderNo.
                invoice.AddInvoiceReferencedDocument(head.Required("OriginalInvoiceNo"), head.Date("OriginalInvoiceDate"));
            }
            else if (head.Text("OriginalInvoiceNo") != "") invoice.AddInvoiceReferencedDocument(head.Text("OriginalInvoiceNo"), head.Date("OriginalInvoiceDate"));

            SetParties(invoice, seller, buyer, head, settings);
            decimal net = totals.Money("NetAmount"), tax = totals.Money("TaxAmount"), gross = totals.Money("GrossAmount");
            decimal rate = taxes.Number("VatRate");
            if (rate < 0 || rate > 100) throw new InputException("Ungueltiger Auftragssteuersatz.");
            if (net + tax != gross || net != taxes.Money("TaxBase") || tax != taxes.Money("TaxAmount"))
                throw new InputException("Kopf- und Steuersummen widersprechen sich.");
            if (Transfer.Round(net * rate / 100m) != tax) throw new InputException("Umsatzsteuer stimmt nicht mit Bemessungsgrundlage und Auftragssteuersatz ueberein.");
            var category = TaxCategory(taxes, rate);
            var exemption = NullIfEmpty(taxes.Text("TaxExemptionReason"));
            if (category == TaxCategoryCodes.E && exemption == null) throw new InputException("Taxes/TaxExemptionReason fehlt bei steuerbefreitem Umsatz.");

            decimal lineSum = 0, allowanceSum = 0;
            var seen = new HashSet<string>(StringComparer.Ordinal);
            int lineCount = 0;
            bool differentLineRates = false;
            foreach (var line in lines.Elements())
            {
                if (line.Name != "Line") throw new InputException("Unbekanntes Element im Abschnitt Lines.");
                var lineNo = line.Number("LineNo");
                if (lineNo <= 0 || lineNo != decimal.Truncate(lineNo)) throw new InputException("LineNo muss eine positive Ganzzahl sein.");
                var lineId = lineNo.ToString("0", Transfer.Culture);
                if (!seen.Add(lineId)) throw new InputException("LineNo mehrfach vorhanden.");
                var quantity = line.Number("Quantity");
                var price = line.Number("UnitPrice");
                var amount = line.Money("LineAmount");
                var description = line.Text("Description");
                var item = line.Text("ItemNo");
                var lineRate = line.Number("VatRate");
                if (lineRate != rate) differentLineRates = true;
                var allowanceFlag = line.Text("IsDocumentAllowance");
                // AVX serializes logical fields as true/false. Missing means the old transfer format.
                if (line.Element("IsDocumentAllowance") != null && allowanceFlag != "true" && allowanceFlag != "false")
                    throw new InputException("Ungueltiges Line/IsDocumentAllowance (LineNo " + lineId + ").");
                if (allowanceFlag == "true")
                {
                    // APD_GetRabatt stores the discount as quantity -1 and a negative GPreis.
                    // Use the supplied amount, not a recalculated percentage or inferred basis.
                    if (amount > 0 || quantity != -1m || price < 0 || Transfer.Round(quantity * price) != amount || lineRate != rate)
                        throw new InputException("Ungueltiger Dokumentennachlass (LineNo " + lineId + "). Vorzeichen, Menge, Betrag und Steuer pruefen.");
                    if (description == "") throw new InputException("Nachlassgrund fehlt (LineNo " + lineId + ").");
                    if (amount == 0) { notes.Add(description); continue; }
                    invoice.AddTradeAllowance(null, currency, -amount, description, TaxTypes.VAT, category, rate);
                    allowanceSum -= amount;
                    continue;
                }
                if (quantity == 0 && price == 0 && amount == 0)
                {
                    // DeLaPro also stores text/blank lines in AuftrPos; no invented quantity.
                    if (description != "") notes.Add(description);
                    continue;
                }
                if (description == "") description = item;
                if (description == "") throw new InputException("Positionsbezeichnung fehlt (LineNo " + lineId + ").");
                if (price < 0) { price = -price; quantity = -quantity; }
                if (quantity == 0 || Transfer.Round(quantity * price) != amount)
                    throw new InputException("Menge * Einzelpreis stimmt nicht mit GPreis ueberein (LineNo " + lineId + "). Kein automatischer Ausgleich.");
                var unit = line.Text("UnitCode") == "" ? QuantityCodes.C62 : Transfer.Code<QuantityCodes>(line.Text("UnitCode"), "Line/UnitCode");
                var trade = invoice.AddTradeLineItem(lineID: lineId, name: description, netUnitPrice: price,
                    unitCode: unit, unitQuantity: 1m, billedQuantity: quantity, lineTotalAmount: amount,
                    taxType: TaxTypes.VAT, categoryCode: category, taxPercent: rate, sellerAssignedID: item);
                if (settings.InvoiceProfile == Profile.Extended && settings.Version == ZUGFeRDVersion.Version23)
                    trade.BatchID = NullIfEmpty(line.Text("Charge"));
                lineSum += amount;
                lineCount++;
            }
            if (notes.Count > 0) invoice.AddNote(string.Join("\n", notes));
            if (lineCount == 0) throw new InputException("Keine abrechenbaren Positionen vorhanden.");
            if (lineSum - allowanceSum != net) throw new InputException("Summe der Positionen abzueglich Dokumentennachlaessen stimmt nicht mit NetAmount ueberein. Sammelrechnung, Storno-Vorzeichen, Preisart, Rabatte oder Rundung pruefen.");
            if (differentLineRates) Console.Error.WriteLine("HINWEIS: Positions-MwSt weicht ab; gem. AVD-Rechnungsberechnung gilt der Auftragssteuersatz (Taxes/VatRate).");
            invoice.AddApplicableTradeTax(net, rate, tax, TaxTypes.VAT, category, exemptionReason: exemption);
            invoice.SetTotals(lineTotalAmount: lineSum, chargeTotalAmount: 0m, allowanceTotalAmount: allowanceSum,
                taxBasisAmount: net, taxTotalAmount: tax, grandTotalAmount: gross, totalPrepaidAmount: 0m, duePayableAmount: gross);
            SetPayment(invoice, seller, payment, date, gross, settings);
            // Patient and internal metadata are intentionally NOT exported; see README.
            return invoice;
        }

        private static void SetParties(InvoiceDescriptor invoice, XElement seller, XElement buyer, XElement head, ExportSettings settings)
        {
            var sellerName = FullName(seller);
            if (seller.Required("Name") == "Name" || seller.Text("Street") == "Strasse") throw new InputException("Verkaeuferstammdaten enthalten AVX_MAIN-Platzhalter.");
            invoice.SetSeller(sellerName, seller.Required("Zip"), seller.Required("City"), seller.Required("Street"),
                Transfer.Code<CountryCodes>(seller.Required("Country"), "Seller/Country"));
            var buyerId = buyer.Text("CustomerNo");
            if (buyerId == "") buyerId = head.Text("CustomerNo");
            if (buyer.Text("CustomerNo") != "" && head.Text("CustomerNo") != "" && buyer.Text("CustomerNo") != head.Text("CustomerNo"))
                throw new InputException("Kundennummer im Kopf und Kaeufer weichen ab.");
            invoice.SetBuyer(FullName(buyer), buyer.Required("Zip"), buyer.Required("City"), buyer.Required("Street"),
                Transfer.Code<CountryCodes>(buyer.Required("Country"), "Buyer/Country"), id: NullIfEmpty(buyerId));
            var vatId = seller.Text("VatId"); var taxNo = seller.Text("TaxNo");
            if (vatId == "" && taxNo == "") throw new InputException("USt-IdNr. oder Steuernummer des Verkaeufers fehlt.");
            if (vatId != "") invoice.AddSellerTaxRegistration(vatId, TaxRegistrationSchemeID.VA);
            if (taxNo != "") invoice.AddSellerTaxRegistration(taxNo, TaxRegistrationSchemeID.FC);
            if (buyer.Text("VatId") != "") invoice.AddBuyerTaxRegistration(buyer.Text("VatId"), TaxRegistrationSchemeID.VA);
            var sellerMail = Email(seller.Text("EMail"), "Seller/EMail", settings.IsXRechnung);
            var buyerMail = Email(buyer.Text("EMail"), "Buyer/EMail", settings.IsXRechnung);
            if (sellerMail != null) invoice.SetSellerElectronicAddress(sellerMail, ElectronicAddressSchemeIdentifiers.ElectronicMailSmtp);
            if (buyerMail != null) invoice.SetBuyerElectronicAddress(buyerMail, ElectronicAddressSchemeIdentifiers.ElectronicMailSmtp);
            var contactName = seller.Text("ContactName");
            var contactPhone = seller.Text("ContactPhone");
            if (contactPhone == "") contactPhone = seller.Text("Phone");
            var contactEmail = seller.Text("ContactEMail");
            if (contactEmail == "") contactEmail = sellerMail ?? "";
            if (settings.IsXRechnung && (contactName == "" || contactPhone == "")) throw new InputException("XRechnung: Verkaeuferkontakt (Name und Telefon) fehlt.");
            if (contactName != "" || contactPhone != "" || contactEmail != "")
                invoice.SetSellerContact(name: contactName, emailAddress: Email(contactEmail, "Seller/ContactEMail", settings.IsXRechnung), phoneno: contactPhone, faxno: seller.Text("Fax"));
        }
        private static string FullName(XElement party)
        {
            return (party.Required("Name") + " " + party.Text("Name2")).Trim();
        }
        private static string Email(string text, string field, bool required)
        {
            if (text == "" && !required) return null;
            try
            {
                var mail = new MailAddress(text);
                if (!string.Equals(mail.Address, text, StringComparison.OrdinalIgnoreCase) || text.Contains(";") || text.Contains(",")) throw new FormatException();
                return mail.Address;
            }
            catch (FormatException) { throw new InputException("Genau eine gueltige E-Mail-Adresse erforderlich: " + field); }
            catch (ArgumentException) { throw new InputException("E-Mail-Adresse fehlt: " + field); }
        }
        private static TaxCategoryCodes TaxCategory(XElement taxes, decimal rate)
        {
            string explicitCode = taxes.Text("TaxCategory");
            if (rate > 0)
            {
                if (explicitCode != "" && explicitCode != "S") throw new InputException("Steuerkategorie widerspricht positivem Steuersatz.");
                return TaxCategoryCodes.S; // EN16931: also reduced German VAT uses S.
            }
            if (explicitCode == "Z") return TaxCategoryCodes.Z;
            if (explicitCode == "E") return TaxCategoryCodes.E;
            throw new InputException("0% MwSt: Taxes/TaxCategory (Z oder E) erforderlich; steuerfrei ist nicht automatisch Nullsteuersatz. Andere Steuerfaelle sind nicht abgebildet.");
        }
        private static InvoiceType DocumentType(string code)
        {
            // InvoiceType is NOT numerically equal to UNTDID 1001. Its members have code attributes.
            foreach (var field in typeof(InvoiceType).GetFields(BindingFlags.Public | BindingFlags.Static))
                foreach (var attribute in CustomAttributeData.GetCustomAttributes(field))
                    if (attribute.AttributeType.Name == "EnumStringValueAttribute" && attribute.ConstructorArguments.Count > 0 &&
                        string.Equals(attribute.ConstructorArguments[0].Value as string, code, StringComparison.Ordinal))
                        return (InvoiceType)field.GetValue(null);
            throw new InputException("Unbekannter DocumentType (UNTDID 1001).");
        }
        private static void SetPayment(InvoiceDescriptor invoice, XElement seller, XElement payment, DateTime date, decimal gross, ExportSettings settings)
        {
            int dueDays = payment.Days("ZielTage"), discountDays = payment.Days("SkontoTage");
            decimal service = payment.Number("SkontoLeis"), material = payment.Number("SkontoMat");
            if (service < 0 || service > 100 || material < 0 || material > 100) throw new InputException("Skontosatz ausserhalb 0..100.");
            var iban = Regex.Replace(seller.Required("IBAN").ToUpperInvariant(), @"\s+", "");
            if (!ValidIban(iban)) throw new InputException("Seller/IBAN ist ungueltig. Zahlungskonto des Kaeufers wird nicht als Empfaenger verwendet.");
            var bic = Regex.Replace(seller.Text("BIC").ToUpperInvariant(), @"\s+", "");
            if (bic != "" && !Regex.IsMatch(bic, @"^[A-Z]{6}[A-Z0-9]{2}([A-Z0-9]{3})?$")) throw new InputException("Seller/BIC ist ungueltig.");
            invoice.SetPaymentMeans(PaymentMeansTypeCodes.SEPACreditTransfer);
            invoice.AddCreditorFinancialAccount(iban, NullIfEmpty(bic), bankName: NullIfEmpty(seller.Text("BankName")), name: invoice.Seller.Name);
            // No direct debit: the transfer has neither creditor ID nor mandate reference.
            var terms = new List<string>();
            // BT-20: free text from AVX, then the existing calculated discount terms.
            var paymentText = payment.Text("PaymentTerms").Replace("\r\n", "\n").Replace('\r', '\n');
            if (paymentText != "")
            {
                // In XRechnung lines beginning with # are reserved for structured Skonto.
                // Do not accept duplicate/conflicting structured terms from free text.
                if (settings.IsXRechnung && paymentText.Split('\n').Any(t => t.TrimStart().StartsWith("#", StringComparison.Ordinal)))
                    throw new InputException("Payment/PaymentTerms enthaelt eine reservierte #-Zeile; Skonto nur ueber die numerischen Felder uebergeben.");
                terms.Add(paymentText);
            }
            if (gross > 0 && (service > 0 || material > 0))
            {
                if (discountDays == 0 || (dueDays > 0 && discountDays > dueDays)) throw new InputException("Skontofrist ungueltig.");
                bool explicitBases = payment.Text("SkontoBasisLeis") != "" || payment.Text("SkontoBasisMat") != "";
                if (!explicitBases && service != material) throw new InputException("Unterschiedliche Skontosaetze: Payment/SkontoBasisLeis und SkontoBasisMat (Bruttobasen) fehlen. PriceType ist keine Materialklassifikation.");
                if (explicitBases)
                {
                    var sb = payment.Money("SkontoBasisLeis"); var mb = payment.Money("SkontoBasisMat");
                    if (sb < 0 || mb < 0 || sb + mb > gross) throw new InputException("Skontobasen ungueltig.");
                    if (service > 0 && sb > 0) terms.Add(Skonto(discountDays, service, sb, settings));
                    if (material > 0 && mb > 0) terms.Add(Skonto(discountDays, material, mb, settings));
                }
                else terms.Add(Skonto(discountDays, service, null, settings));
            }
            DateTime? due = gross > 0 ? (DateTime?)date.AddDays(dueDays) : null;
            if (terms.Count > 0 || due.HasValue) invoice.AddTradePaymentTerms(terms.Count == 0 ? null : string.Join("\n", terms) + (settings.IsXRechnung ? "\n" : ""), due);
        }
        private static string Skonto(int days, decimal percent, decimal? basis, ExportSettings settings)
        {
            if (settings.IsXRechnung)
                return "#SKONTO#TAGE=" + days.ToString(Transfer.Culture) + "#PROZENT=" + percent.ToString("0.00", Transfer.Culture) + "#" +
                    (basis.HasValue ? "BASISBETRAG=" + basis.Value.ToString("0.00", Transfer.Culture) + "#" : "");
            return percent.ToString("0.00", CultureInfo.GetCultureInfo("de-DE")) + "% Skonto innerhalb " + days + " Tagen" +
                (basis.HasValue ? " auf Bruttobasis " + basis.Value.ToString("0.00", Transfer.Culture) : " auf Rechnungsbetrag");
        }
        private static bool ValidIban(string value)
        {
            if (!Regex.IsMatch(value, @"^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$") || (value.StartsWith("DE", StringComparison.Ordinal) && value.Length != 22)) return false;
            int rest = 0;
            foreach (char c in value.Substring(4) + value.Substring(0, 4))
                rest = char.IsDigit(c) ? (rest * 10 + c - '0') % 97 : (rest * 100 + c - 'A' + 10) % 97;
            return rest == 1;
        }
        private static string NullIfEmpty(string value) { return value == "" ? null : value; }
    }
}
