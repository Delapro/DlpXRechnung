using System;
using System.Collections.Generic;
using System.Linq;
using System.Net.Mail;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;
using s2industries.ZUGFeRD;

namespace DlpXRechnung
{
    // Transfer 2.0 header data. The CII nodes are the model at the generator boundary,
    // independent of the Computerhof singleton party/account API. No profile substitution.
    internal sealed class CiiTransferData
    {
        private static readonly XNamespace Ram = "urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:100";
        private static readonly XNamespace Rsm = "urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100";
        private static readonly XNamespace Qdt = "urn:un:unece:uncefact:data:standard:QualifiedDataType:100";
        private readonly XElement seller, buyer, reference;
        private readonly XElement[] payments;
        private readonly string[] comments;

        // EAS / ICD code lists: EN16931 CII BR-CL-25 / BR-CL-10 (2026 code lists).
        // Local structural checks do not replace the pinned official validator rules.
        private static readonly string Eas = "0002 0007 0009 0037 0060 0088 0096 0097 0106 0130 0135 0142 0147 0151 0154 0158 0170 0177 0183 0184 0188 0190 0191 0192 0193 0194 0195 0196 0198 0199 0200 0201 0202 0203 0204 0205 0208 0209 0210 0211 0212 0213 0215 0216 0217 0218 0221 0225 0230 0235 0240 0244 0242 0245 0246 0248 9910 9913 9914 9915 9918 9919 9920 9922 9923 9924 9925 9926 9927 9928 9929 9930 9931 9932 9933 9934 9935 9936 9937 9938 9939 9940 9941 9942 9943 9944 9945 9946 9947 9948 9949 9950 9951 9952 9953 9957 9959 9960 AN AQ AS AU EM";
        private static readonly HashSet<string> Icd = new HashSet<string>(Enumerable.Range(2, 250)
            .Where(n => n != 92 && n != 103 && n != 181 && n != 182).Select(n => n.ToString("D4", Transfer.Culture)), StringComparer.Ordinal);
        private static readonly string Currencies = "AED AFN ALL AMD AOA ARS AUD AWG AZN BAM BBD BDT BHD BIF BMD BND BOB BOV BRL BSD BTN BWP BYN BZD CAD CDF CHE CHF CHW CLF CLP CNY COP COU CRC CUP CVE CZK DJF DKK DOP DZD EGP ERN ETB EUR FJD FKP GBP GEL GHS GIP GMD GNF GTQ GYD HKD HNL HTG HUF IDR ILS INR IQD IRR ISK JMD JOD JPY KES KGS KHR KMF KPW KRW KWD KYD KZT LAK LBP LKR LRD LSL LYD MAD MDL MGA MKD MMK MNT MOP MRU MUR MVR MWK MXN MXV MYR MZN NAD NGN NIO NOK NPR NZD OMR PAB PEN PGK PHP PKR PLN PYG QAR RON RSD RUB RWF SAR SBD SCR SDG SEK SGD SHP SLE SOS SRD SSP STN SVC SYP SZL THB TJS TMT TND TOP TRY TTD TWD TZS UAH UGX USD USN UYI UYU UYW UZS VES VED VND VUV WST XAF XAG XAU XBA XBB XBC XBD XCD XCG XDR XOF XPD XPF XPT XSU XTS XUA XXX YER ZAR ZMW ZWG";
        private static readonly string Countries = "AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW";

        internal CiiTransferData(XElement root, ExportSettings settings)
        {
            var head = Transfer.Section(root, "Head");
            var currency = head.Required("Currency");
            if (!InList(Currencies, currency)) throw new InputException("Ungueltiges ISO-4217-Waehrungskuerzel.");
            Transfer.Code<CurrencyCodes>(currency, "Head/Currency");
            var sourceSeller = Transfer.Section(root, "Seller");
            var sourceBuyer = Transfer.Section(root, "Buyer");
            // Preserve the actual buyer ID. Head/CustomerNo is not a replacement for a missing BT-46.
            if (sourceBuyer.Text("CustomerNo") != "" && head.Text("CustomerNo") != "" && sourceBuyer.Text("CustomerNo") != head.Text("CustomerNo"))
                throw new InputException("Kundennummer im Kopf und Kaeufer weichen ab.");
            seller = Party(sourceSeller, true, settings.IsXRechnung);
            buyer = Party(sourceBuyer, false, settings.IsXRechnung);
            payments = Payment(Transfer.Section(root, "Payment"));
            var original = head.Text("OriginalInvoiceNo");
            var date = head.Date("OriginalInvoiceDate");
            if ((head.Required("DocumentType") == "384" && original == "") || (original == "" && date.HasValue) || original == head.Required("InvoiceNo"))
                throw new InputException("Ungueltige Ursprungsrechnungsreferenz (BT-25/26).");
            if (original != "")
                reference = new XElement(Ram + "InvoiceReferencedDocument", Node("IssuerAssignedID", original),
                    date.HasValue ? new XElement(Ram + "FormattedIssueDateTime", new XElement(Qdt + "DateTimeString",
                        new XAttribute("format", "102"), date.Value.ToString("yyyyMMdd", Transfer.Culture))) : null);
            comments = ReadComments(root);
        }
        private static bool InList(string list, string value)
        {
            return value.Length > 0 && !value.Any(char.IsWhiteSpace) && (" " + list + " ").Contains(" " + value + " ");
        }
        private static XElement Node(string name, string value, string scheme = "")
        {
            return value == "" ? null : new XElement(Ram + name, scheme == "" ? null : new XAttribute("schemeID", scheme), value);
        }
        private static XElement Field(XElement input, string from, string to)
        {
            return Node(to, input.Text(from));
        }
        private static void CheckIcd(string scheme)
        {
            if (scheme != "" && !Icd.Contains(scheme)) throw new InputException("Ungueltige Kennungs-SchemeID (ISO 6523 ICD).");
        }
        private static void Email(string text, string field)
        {
            try
            {
                var mail = new MailAddress(text);
                if (!string.Equals(mail.Address, text, StringComparison.OrdinalIgnoreCase) || text.Contains(";") || text.Contains(",")) throw new FormatException();
            }
            catch (FormatException) { throw new InputException("Genau eine gueltige E-Mail-Adresse erforderlich: " + field); }
            catch (ArgumentException) { throw new InputException("E-Mail-Adresse fehlt: " + field); }
        }
        private static XElement Electronic(XElement party, bool required)
        {
            var address = party.Text("ElectronicAddress");
            var scheme = party.Text("ElectronicAddressSchemeID");
            if (address == "" && scheme == "" && !required) return null;
            if (address == "" || !InList(Eas, scheme)) throw new InputException("Elektronische Adresse/SchemeID fehlt oder ist ungueltig: " + party.Name);
            if (scheme == "EM") Email(address, party.Name + "/ElectronicAddress");
            else if (address.Any(char.IsWhiteSpace) || address.Contains(";") || address.Contains(",") || address.Contains("@"))
                throw new InputException("Genau eine elektronische Adresse passend zur SchemeID erforderlich: " + party.Name);
            if (scheme == "0088" && !ValidGln(address)) throw new InputException("Ungueltige GLN als elektronische Adresse.");
            if (scheme == "0204" && !Regex.IsMatch(address, @"^[0-9]{2,12}(-[0-9A-Za-z]{1,30})?-[0-9]{2}$"))
                throw new InputException("Ungueltiges Leitweg-ID-Format als elektronische Adresse.");
            return new XElement(Ram + "URIUniversalCommunication", Node("URIID", address, scheme));
        }
        private static bool ValidGln(string value)
        {
            if (!Regex.IsMatch(value, @"^[0-9]{13}$")) return false;
            int sum = 0;
            for (int i = 0; i < 13; i++) sum += (value[i] - '0') * (i % 2 == 0 ? 1 : 3);
            return sum % 10 == 0;
        }
        private static XElement Party(XElement input, bool isSeller, bool xr)
        {
            var ids = new List<XElement>();
            string register = "", registerScheme = "";
            if (isSeller)
            {
                foreach (var entry in Transfer.Group(input, "Identifiers", "Identifier"))
                {
                    var scheme = entry.Text("SchemeID");
                    CheckIcd(scheme);
                    ids.Add(Node(scheme == "" ? "ID" : "GlobalID", entry.Required("ID"), scheme));
                }
                register = input.Text("LegalRegistrationID"); registerScheme = input.Text("LegalRegistrationSchemeID");
                CheckIcd(registerScheme);
                if (register == "" && registerScheme != "") throw new InputException("LegalRegistrationSchemeID ohne LegalRegistrationID.");
                if (input.Text("VatId") == "" && input.Text("TaxNo") == "") throw new InputException("USt-IdNr. oder Steuernummer des Verkaeufers fehlt.");
                if (ids.Count == 0 && register == "" && input.Text("VatId") == "") throw new InputException("Verkaeuferkennung BT-29/30/31 fehlt.");
            }
            else if (input.Text("CustomerNo") != "") ids.Add(Field(input, "CustomerNo", "ID"));
            var country = input.Required("Country");
            if (!InList(Countries, country)) throw new InputException("Ungueltiger ISO-3166-1-Laendercode: " + input.Name);
            var name = input.Required("Name");
            if (!isSeller) name = (name + " " + input.Text("Name2")).Trim();
            var legal = new XElement(Ram + "SpecifiedLegalOrganization", Node("ID", register, registerScheme), isSeller ? Field(input, "Name2", "TradingBusinessName") : null);
            XElement contact = null;
            if (isSeller)
            {
                string person = input.Text("ContactName"), phone = input.Text("ContactPhone"), email = input.Text("ContactEMail");
                if (xr && (person == "" || phone == "" || email == "")) throw new InputException("XRechnung: Verkaeuferkontakt (Name, Telefon, E-Mail) fehlt.");
                if (email != "") Email(email, "Seller/ContactEMail");
                if (person != "" || phone != "" || email != "") contact = new XElement(Ram + "DefinedTradeContact", Node("PersonName", person),
                    phone == "" ? null : new XElement(Ram + "TelephoneUniversalCommunication", Node("CompleteNumber", phone)),
                    email == "" ? null : new XElement(Ram + "EmailURIUniversalCommunication", Node("URIID", email)));
            }
            var address = new XElement(Ram + "PostalTradeAddress", Field(input, "Zip", "PostcodeCode"), Field(input, "Street", "LineOne"),
                isSeller ? Field(input, "AddressLine2", "LineTwo") : null, isSeller ? Field(input, "AddressLine3", "LineThree") : null,
                Field(input, "City", "CityName"), Node("CountryID", country), isSeller ? Field(input, "Region", "CountrySubDivisionName") : null);
            var vat = input.Text("VatId"); var tax = isSeller ? input.Text("TaxNo") : "";
            return new XElement(Ram + (isSeller ? "SellerTradeParty" : "BuyerTradeParty"),
                // D16B sequence has ID before GlobalID; order inside each kind is preserved.
                ids.OrderBy(e => e.Name == Ram + "ID" ? 0 : 1), Node("Name", name),
                isSeller ? Field(input, "LegalInformation", "Description") : null,
                legal.HasElements ? legal : null, contact, address, Electronic(input, xr),
                vat == "" ? null : new XElement(Ram + "SpecifiedTaxRegistration", Node("ID", vat, "VA")),
                tax == "" ? null : new XElement(Ram + "SpecifiedTaxRegistration", Node("ID", tax, "FC")));
        }
        private static XElement[] Payment(XElement input)
        {
            var code = input.Required("PaymentMeansCode");
            var text = input.Text("PaymentMeansText");
            var accounts = Transfer.Group(input, "BankAccounts", "BankAccount");
            if (code != "10" && code != "30" && code != "58") throw new InputException("PaymentMeansCode: nur 10, 30, 58 unterstuetzt.");
            if ((code == "10" && accounts.Length != 0) || (code != "10" && accounts.Length == 0))
                throw new InputException("BankAccounts: bei 30/58 mindestens ein Konto, bei 10 kein Konto erlaubt.");
            if (code == "10") return new[] { new XElement(Ram + "SpecifiedTradeSettlementPaymentMeans", Node("TypeCode", code), Node("Information", text)) };
            var result = new List<XElement>();
            foreach (var account in accounts)
            {
                var id = account.Required("AccountID");
                var iban = Regex.Replace(id.ToUpperInvariant(), @"\s+", "");
                bool validIban = ValidIban(iban);
                if (code == "58" && !validIban) throw new InputException("Payment/BankAccount/AccountID: ungueltige IBAN.");
                var bic = account.Text("BIC");
                if (bic != "" && (!Regex.IsMatch(bic, @"^[A-Z]{6}[A-Z0-9]{2}([A-Z0-9]{3})?$") || !InList(Countries, bic.Substring(4, 2))))
                    throw new InputException("Payment/BankAccount/BIC ungueltig.");
                result.Add(new XElement(Ram + "SpecifiedTradeSettlementPaymentMeans", Node("TypeCode", code),
                    // BT-82 is a single payment-means description, not a per-account field.
                    result.Count == 0 ? Node("Information", text) : null,
                    new XElement(Ram + "PayeePartyCreditorFinancialAccount", validIban ? Node("IBANID", iban) : null,
                        Field(account, "AccountName", "AccountName"), validIban ? null : Node("ProprietaryID", id)),
                    bic == "" ? null : new XElement(Ram + "PayeeSpecifiedCreditorFinancialInstitution", Node("BICID", bic))));
            }
            return result.ToArray();
        }
        private static bool ValidIban(string value)
        {
            if (!Regex.IsMatch(value, @"^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$")) return false;
            // IBAN registry lengths (also non-EU countries); no guessed country lengths.
            const string lengths = "AD24 AE23 AL28 AT20 AZ28 BA20 BE16 BG22 BH22 BI27 BR29 BY28 CH21 CR22 CY28 CZ24 DE22 DJ27 DK18 DO28 EE20 EG29 ES24 FI18 FK18 FO18 FR27 GB22 GE22 GI23 GL18 GR27 GT28 HR21 HU28 IE22 IL23 IQ23 IS26 IT27 JO30 KW30 KZ20 LB28 LC32 LI21 LT20 LU20 LV21 LY25 MC27 MD24 ME22 MK19 MN20 MR27 MT31 MU30 NI28 NL18 NO15 OM23 PK24 PL28 PS29 PT25 QA29 RO24 RS22 RU33 SA24 SC31 SD18 SE24 SI19 SK24 SM27 SO23 ST25 SV28 TL23 TN24 TR26 UA29 VA22 VG24 XK20";
            var expected = lengths.Split(' ').SingleOrDefault(x => x.StartsWith(value.Substring(0, 2), StringComparison.Ordinal));
            if (expected == null || value.Length != int.Parse(expected.Substring(2), Transfer.Culture)) return false;
            int rest = 0;
            foreach (char c in value.Substring(4) + value.Substring(0, 4))
                rest = char.IsDigit(c) ? (rest * 10 + c - '0') % 97 : (rest * 100 + c - 'A' + 10) % 97;
            return rest == 1;
        }
        private static string[] ReadComments(XElement root)
        {
            var meta = root.Element("Meta");
            if (meta == null) return new string[0];
            var result = new List<string>();
            foreach (var comment in Transfer.Group(meta, "InvoiceComments", "Comment"))
            {
                if (comment.HasElements) throw new InputException("InvoiceComments/Comment muss Text sein.");
                if (string.IsNullOrWhiteSpace(comment.Value)) continue;
                // XML 1.0 forbids '--' and a final '-'. Reject, never silently change the released text.
                if (comment.Value.Contains("--") || comment.Value.EndsWith("-", StringComparison.Ordinal))
                    throw new InputException("Ungueltiger XML-Belegkommentar.");
                result.Add(comment.Value);
            }
            return result.ToArray();
        }
        private static XElement Agreement(XDocument doc)
        {
            return doc.Root.Elements(Rsm + "SupplyChainTradeTransaction").Single().Elements(Ram + "ApplicableHeaderTradeAgreement").Single();
        }
        private static XElement Settlement(XDocument doc)
        {
            return doc.Root.Elements(Rsm + "SupplyChainTradeTransaction").Single().Elements(Ram + "ApplicableHeaderTradeSettlement").Single();
        }
        internal void Apply(string path)
        {
            var doc = Transfer.ReadXml(path);
            var agreement = Agreement(doc);
            agreement.Elements(seller.Name).Single().ReplaceWith(new XElement(seller));
            agreement.Elements(buyer.Name).Single().ReplaceWith(new XElement(buyer));
            var header = Settlement(doc);
            header.Elements(Ram + "SpecifiedTradeSettlementPaymentMeans").Remove();
            // All supported profiles write ApplicableTradeTax. PaymentMeans precedes it in D16B.
            header.Elements(Ram + "ApplicableTradeTax").First().AddBeforeSelf(payments.Select(e => new XElement(e)));
            // Computerhof already receives the explicit original reference. Correct a writer omission
            // (including dates) at this same CII boundary; references follow the monetary summation.
            header.Elements(Ram + "InvoiceReferencedDocument").Remove();
            if (reference != null)
                header.Elements(Ram + "SpecifiedTradeSettlementHeaderMonetarySummation").Single().AddAfterSelf(new XElement(reference));
            Save(path, doc);
            var actual = Transfer.ReadXml(path);
            if (!Equal(doc.Root, actual.Root)) throw new InputException("Kontroll-Lesen: CII-Daten durch Serialisierung geaendert.");
            Verify(actual);
        }
        private void Verify(XDocument actual)
        {
            var agreement = Agreement(actual);
            var settlement = Settlement(actual);
            if (!Equal(seller, agreement.Elements(seller.Name).Single()) ||
                !Equal(buyer, agreement.Elements(buyer.Name).Single()) ||
                !Same(payments, settlement.Elements(Ram + "SpecifiedTradeSettlementPaymentMeans")) ||
                !Same(reference == null ? new XElement[0] : new[] { reference }, settlement.Elements(Ram + "InvoiceReferencedDocument")))
                throw new InputException("Kontroll-Lesen: Stammdaten, Zahlungsart, Konten oder Ursprungsreferenz weichen ab.");
        }
        private static bool Equal(XElement a, XElement b)
        {
            // Prefix declarations are serialization details, not business attributes.
            var x = new XElement(a); var y = new XElement(b);
            x.DescendantsAndSelf().Attributes().Where(attr => attr.IsNamespaceDeclaration).Remove();
            y.DescendantsAndSelf().Attributes().Where(attr => attr.IsNamespaceDeclaration).Remove();
            return XNode.DeepEquals(x, y);
        }
        private static bool Same(IEnumerable<XElement> expected, IEnumerable<XElement> actual)
        {
            var a = expected.ToArray(); var b = actual.ToArray();
            return a.Length == b.Length && a.Zip(b, (x, y) => Equal(x, y)).All(equal => equal);
        }
        internal void FinalizeInvoice(string path, string buildIdentity, string profile)
        {
            // Attachment processing has already checked final BT-24 and every binary hash.
            // Verify all new BTs again after that processing. Comments never modify the CII tree.
            var before = Transfer.ReadXml(path);
            Verify(before);
            if (comments.Length == 0) return;
            var expected = comments.Concat(new[] { buildIdentity, "ExportSettings: " + profile }).ToArray();
            // Existing XML comments of the generator are not part of the transfer contract.
            before.DescendantNodes().OfType<XComment>().Remove();
            var copy = new XDocument(before);
            foreach (var text in expected) copy.Root.AddBeforeSelf(new XComment(text));
            Save(path, copy);
            var actual = Transfer.ReadXml(path);
            if (!actual.Nodes().OfType<XComment>().Select(c => c.Value).SequenceEqual(expected) ||
                actual.Root.DescendantNodes().OfType<XComment>().Any() || !Equal(before.Root, actual.Root))
                throw new InputException("Kontroll-Lesen: Belegkommentare oder CII-Baum weichen ab.");
            Verify(actual);
        }
        private static void Save(string path, XDocument doc)
        {
            var settings = new XmlWriterSettings { Encoding = new UTF8Encoding(false), Indent = true, NewLineChars = "\n", NewLineHandling = NewLineHandling.Entitize };
            using (var writer = XmlWriter.Create(path, settings)) doc.Save(writer);
        }
    }
}
