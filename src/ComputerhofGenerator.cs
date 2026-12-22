using System;
using System.Globalization;
using System.Linq;
using System.Xml.Linq;
using s2industries.ZUGFeRD;

namespace DlpXRechnung
{
    internal interface IInvoiceGenerator
    {
        string Generate(XElement root, string output);
    }

    internal sealed class ComputerhofGenerator : IInvoiceGenerator
    {
        public string Generate(XElement root, string output)
        {
            var settings = ExportSettings.Read(root);

            var descriptor = InvoiceBuilder.Create(root, settings);
            descriptor.Save(output, settings.Version, settings.InvoiceProfile, ZUGFeRDFormats.CII);
            VerifyGenerated(output, descriptor, settings, Transfer.Section(root, "Payment").Text("PaymentTerms") != "");
            return settings.Format + "/" + settings.ProfileName + "/" + settings.VersionName;
        }
        private static XDocument CheckCii(string xml)
        {
            var doc = Transfer.ReadXml(xml);
            if (doc.Root == null || doc.Root.Name != XName.Get("CrossIndustryInvoice", "urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100"))
                throw new InputException("Keine CII-Rechnungs-XML (CrossIndustryInvoice). Transfer-XML und UBL sind keine CII-Rechnungs-XML.");
            return doc;
        }
        private static void VerifyGenerated(string path, InvoiceDescriptor expected, ExportSettings settings, bool hasPaymentText)
        {
            var xml = CheckCii(path);
            // Verify that the serializer has not changed the document type, invoice ID or financial totals.
            var loaded = InvoiceDescriptor.Load(path);
            if (loaded.Profile != settings.InvoiceProfile || loaded.Type != expected.Type || loaded.InvoiceNo != expected.InvoiceNo ||
                loaded.Currency != expected.Currency || loaded.LineTotalAmount != expected.LineTotalAmount ||
                loaded.AllowanceTotalAmount.GetValueOrDefault() != expected.AllowanceTotalAmount.GetValueOrDefault() ||
                loaded.TaxBasisAmount != expected.TaxBasisAmount || loaded.TaxTotalAmount != expected.TaxTotalAmount ||
                loaded.GrandTotalAmount != expected.GrandTotalAmount || loaded.DuePayableAmount != expected.DuePayableAmount)
                throw new InputException("Kontroll-Lesen der erzeugten XML: Profil, Belegart oder Rechnungssummen weichen ab.");
            var written = xml.Descendants().Where(e => e.Name.LocalName == "SpecifiedTradeSettlementLineMonetarySummation")
                .Select(e => e.Elements().Single(x => x.Name.LocalName == "LineTotalAmount").Value).Select(v => decimal.Parse(v, CultureInfo.InvariantCulture)).ToArray();
            var intended = expected.GetTradeLineItems().Select(l => l.LineTotalAmount.GetValueOrDefault()).ToArray();
            if (!written.SequenceEqual(intended)) throw new InputException("Kontroll-Lesen: Positionsbetraege weichen ab.");
            XNamespace ram = "urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:100";
            XNamespace udt = "urn:un:unece:uncefact:data:standard:UnqualifiedDataType:100";
            var header = xml.Descendants(ram + "ApplicableHeaderTradeSettlement").Single();
            var allowances = header.Elements(ram + "SpecifiedTradeAllowanceCharge").ToArray();
            var expectedAllowances = expected.GetTradeAllowances().ToArray();
            if (allowances.Length != expectedAllowances.Length)
                throw new InputException("Kontroll-Lesen: Anzahl der Dokumentennachlaesse weicht ab.");
            for (int i = 0; i < allowances.Length; i++)
            {
                var actual = allowances[i];
                var target = expectedAllowances[i];
                var indicator = (string)actual.Element(ram + "ChargeIndicator")?.Element(udt + "Indicator");
                var actualTax = actual.Element(ram + "CategoryTradeTax");
                if (indicator != "false" || (decimal?)actual.Element(ram + "ActualAmount") != target.ActualAmount ||
                    (string)actual.Element(ram + "Reason") != target.Reason ||
                    (string)actualTax?.Element(ram + "TypeCode") != "VAT" ||
                    (string)actualTax?.Element(ram + "CategoryCode") != target.Tax.CategoryCode.ToString() ||
                    (decimal?)actualTax?.Element(ram + "RateApplicablePercent") != target.Tax.Percent)
                    throw new InputException("Kontroll-Lesen: Dokumentennachlass weicht ab.");
            }
            if (hasPaymentText)
            {
                var descriptions = header.Elements(ram + "SpecifiedTradePaymentTerms").Elements(ram + "Description").ToArray();
                var intendedText = expected.GetTradePaymentTerms().Single().Description.TrimEnd();
                if (descriptions.Length != 1 || descriptions[0].HasElements || descriptions[0].Value.TrimEnd() != intendedText)
                    throw new InputException("Kontroll-Lesen: Zahlungsbedingungen weichen ab.");
            }
        }
    }
}
