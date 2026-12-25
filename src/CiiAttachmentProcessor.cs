using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Xml;
using System.Xml.Linq;

namespace DlpXRechnung
{
    // CII-specific, deliberately independent of the invoice descriptor/writer library.
    internal sealed class CiiAttachmentProcessor
    {
        internal const string StandardGuideline = "urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0";
        internal const string ExtensionGuideline = StandardGuideline + "#conformant#urn:xeinkauf.de:kosit:extension:xrechnung_3.0";
        private const string TransferId = "DLP-TRANSFER-XML";
        private const int MaxBytes = 16 * 1024 * 1024;
        private const int MaxAttachments = 64;
        private static readonly XNamespace Rsm = "urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100";
        private static readonly XNamespace Ram = "urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:100";
        private static readonly HashSet<string> MimeCodes = new HashSet<string>(StringComparer.Ordinal)
        {
            "application/pdf", "image/png", "image/jpeg", "text/csv",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/vnd.oasis.opendocument.spreadsheet"
        };
        private static readonly HashSet<XName> AfterAdditional = new HashSet<XName>(new[]
        {
            Ram + "RequisitionerReferencedDocument", Ram + "BuyerAgentTradeParty", Ram + "PurchaseConditionsReferencedDocument",
            Ram + "SpecifiedProcuringProject", Ram + "UltimateCustomerOrderReferencedDocument"
        });
        private sealed class Attachment
        {
            internal string Id, Name, FileName, MimeCode;
            internal byte[] Bytes, Hash;
            internal XElement ToCii()
            {
                return new XElement(Ram + "AdditionalReferencedDocument",
                    new XElement(Ram + "IssuerAssignedID", Id), new XElement(Ram + "TypeCode", "916"),
                    Name == "" ? null : new XElement(Ram + "Name", Name),
                    new XElement(Ram + "AttachmentBinaryObject", new XAttribute("mimeCode", MimeCode),
                        new XAttribute("filename", FileName), Convert.ToBase64String(Bytes)));
            }
        }
        private readonly bool extension;
        internal bool IncludesOriginal { get; private set; }
        private readonly List<Attachment> items = new List<Attachment>();
        private long bytes;
        private readonly HashSet<string> sourcePaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        private CiiAttachmentProcessor(bool extension) { this.extension = extension; }

        internal static CiiAttachmentProcessor Prepare(XElement root, ExportSettings settings, Stream input, string inputPath, string outputPath, string logPath)
        {
            var result = new CiiAttachmentProcessor(settings.IsExtension);
            var export = Transfer.Section(root, "ExportSettings");
            var mode = export.Text("TransferAttachment");
            if (export.Element("TransferAttachment") == null) mode = "NONE";
            if (mode != "NONE" && mode != "ORIGINAL" && mode != "SANITIZED")
                throw new InputException("ExportSettings/TransferAttachment: NONE, ORIGINAL oder SANITIZED erwartet.");
            if (mode != "NONE" && !settings.IsExtension)
                throw new InputException("Transfer-XML als Anhang verlangt XRECHNUNG/EXTENSION.");
            var sections = root.Elements("Attachments").ToArray();
            if (sections.Length > 1) throw new InputException("Attachments mehrfach vorhanden.");
            if (sections.Length == 1)
            {
                var section = sections[0];
                CheckContainer(section);
                foreach (var node in section.Elements())
                {
                    if (node.Name != "Attachment" || node.Attributes().Any() || HasText(node) ||
                        node.Elements().Any(e => e.Name != "IssuerAssignedID" && e.Name != "Name" && e.Name != "MimeCode" && e.Name != "FileName" && e.Name != "FilePath") ||
                        node.Elements().Any(e => e.Attributes().Any() || e.HasElements))
                        throw new InputException("Ungueltige Struktur in Attachments/Attachment.");
                    if (settings.Format != "XRECHNUNG") throw new InputException("Anhaenge werden nur fuer Format XRECHNUNG unterstuetzt.");
                    var id = node.Required("IssuerAssignedID");
                    if (string.Equals(id, TransferId, StringComparison.OrdinalIgnoreCase)) throw new InputException("DLP-TRANSFER-XML ist fuer TransferAttachment reserviert.");
                    var mime = node.Required("MimeCode");
                    CheckMime(mime, settings.IsExtension);
                    var relative = node.Required("FilePath");
                    var filename = node.Text("FileName");
                    if (filename == "") filename = relative.Split('/').Last();
                    var path = ResolveAttachmentPath(relative, inputPath, outputPath, logPath);
                    if (!result.sourcePaths.Add(path)) throw new InputException("Anhang-Dateipfad mehrfach vorhanden.");
                    result.Add(id, node.Text("Name"), filename, mime, result.ReadAttachment(path));
                }
            }
            if (mode != "NONE")
            {
                result.IncludesOriginal = mode == "ORIGINAL";
                var data = result.IncludesOriginal ? ReadOriginal(input, root) : result.Sanitize(root);
                result.Add(TransferId, mode == "ORIGINAL" ? "Original-Transferdatei" : "Datenminimierte Transferdatei",
                    "source.transfer.xml", "application/xml", data);
            }
            return result;
        }
        private static bool HasText(XElement node)
        {
            return node.Nodes().OfType<XText>().Any(t => !string.IsNullOrWhiteSpace(t.Value));
        }
        private static void CheckContainer(XElement node)
        {
            if (node.Attributes().Any() || HasText(node)) throw new InputException("Ungueltige Struktur in Attachments.");
        }
        private static void CheckMime(string mime, bool extension)
        {
            if (!MimeCodes.Contains(mime) && !(extension && mime == "application/xml"))
                throw new InputException("MIME-Code fuer gewaehltes XRechnungsprofil nicht zugelassen.");
        }
        private static byte[] Decode(string value)
        {
            try { return Convert.FromBase64String(value); }
            catch (FormatException) { throw new InputException("Ungueltiger Base64-Inhalt im Anhang."); }
        }
        // A portable relative path, never a URL, drive, UNC path, ADS or device name.
        private static bool SafeSegment(string value)
        {
            if (string.IsNullOrWhiteSpace(value) || value != value.Trim() || value == "." || value == ".." ||
                value.EndsWith(".", StringComparison.Ordinal) || value.Any(c => char.IsControl(c) || "<>:\"/\\|?*".Contains(c))) return false;
            var stem = value.Split('.')[0].TrimEnd().ToUpperInvariant();
            return stem != "CON" && stem != "PRN" && stem != "AUX" && stem != "NUL" && stem != "CONIN$" && stem != "CONOUT$" &&
                !(stem.Length == 4 && (stem.StartsWith("COM", StringComparison.Ordinal) || stem.StartsWith("LPT", StringComparison.Ordinal)) && "123456789¹²³".Contains(stem[3]));
        }
        private static string ResolveAttachmentPath(string relative, string input, string output, string log)
        {
            if (Path.IsPathRooted(relative) || relative.Split('/').Any(s => !SafeSegment(s)))
                throw new InputException("FilePath muss ein sicherer relativer Pfad mit / sein.");
            var directory = Path.GetDirectoryName(input);
            if (directory.StartsWith(@"\\", StringComparison.Ordinal) || directory.StartsWith("//", StringComparison.Ordinal))
                throw new InputException("Anhaenge auf UNC-Pfaden sind nicht erlaubt.");
            if (Path.DirectorySeparatorChar == '\\' && new DriveInfo(Path.GetPathRoot(directory)).DriveType == DriveType.Network)
                throw new InputException("Anhaenge auf Netzlaufwerken sind nicht erlaubt.");
            var path = Path.GetFullPath(Path.Combine(directory, relative));
            var comparison = Path.DirectorySeparatorChar == '\\' ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
            var prefix = directory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar) + Path.DirectorySeparatorChar;
            if (!path.StartsWith(prefix, comparison) || string.Equals(path, input, comparison) ||
                string.Equals(path, output, comparison) || string.Equals(path, log, comparison))
                throw new InputException("Anhangpfad ausserhalb des Transferverzeichnisses oder Kollision mit Ein-/Ausgabe/Log.");
            // Inspect the complete path, including ancestors of the transfer directory.
            // This is a preflight check, not a sandbox against concurrent changes/hard links.
            for (var current = path; !string.IsNullOrEmpty(current); current = Path.GetDirectoryName(current))
                if ((File.GetAttributes(current) & FileAttributes.ReparsePoint) != 0)
                    throw new InputException("Symlinks/Junctions als Anhangpfad sind nicht erlaubt.");
            if ((File.GetAttributes(path) & (FileAttributes.Directory | FileAttributes.Device)) != 0)
                throw new InputException("Anhang muss eine regulaere Datei sein.");
            return path;
        }
        private byte[] ReadAttachment(string path)
        {
            if (items.Count >= MaxAttachments) throw new InputException("Anhangslimit ueberschritten.");
            using (var stream = File.OpenRead(path))
            {
                var length = stream.Length;
                if (length <= 0 || length > MaxBytes - bytes)
                    throw new InputException("Anhang leer oder Groessenlimit ueberschritten.");
                var data = new byte[(int)length];
                int offset = 0;
                while (offset < data.Length)
                {
                    int count = stream.Read(data, offset, data.Length - offset);
                    if (count == 0) throw new IOException("Anhang waehrend des Lesens geaendert.");
                    offset += count;
                }
                if (stream.ReadByte() != -1) throw new IOException("Anhang waehrend des Lesens geaendert.");
                return data;
            }
        }
        private static byte[] Sha256(byte[] data)
        {
            using (var sha = SHA256.Create()) return sha.ComputeHash(data);
        }
        private void Add(string id, string name, string filename, string mime, byte[] data)
        {
            if (!SafeSegment(filename))
                throw new InputException("Anhang-Dateiname muss ein einfacher Dateiname ohne Pfad sein.");
            if (items.Any(a => string.Equals(a.Id, id, StringComparison.OrdinalIgnoreCase) || string.Equals(a.FileName, filename, StringComparison.OrdinalIgnoreCase)))
                throw new InputException("Anhang-Dokumentenreferenz oder Dateiname mehrfach vorhanden.");
            if (data.Length == 0 || bytes + data.LongLength > MaxBytes || items.Count >= MaxAttachments)
                throw new InputException("Anhang leer oder Limit (64 Anhaenge, 16 MiB insgesamt) ueberschritten.");
            if (mime == "application/xml")
            {
                // Reject malformed XML and DTD/external entities without interpreting arbitrary XML vocabularies.
                using (var stream = new MemoryStream(data, false)) Transfer.ReadXml(stream);
            }
            items.Add(new Attachment { Id = id, Name = name, FileName = filename, MimeCode = mime, Bytes = data, Hash = Sha256(data) });
            bytes += data.LongLength;
        }
        private static byte[] ReadOriginal(Stream input, XElement parsed)
        {
            // Read the same open input stream; preserve original bytes including relative references.
            if (input.Length > MaxBytes) throw new InputException("Original-Transferdatei zu gross.");
            input.Position = 0;
            var data = new byte[(int)input.Length];
            int offset = 0;
            while (offset < data.Length)
            {
                int count = input.Read(data, offset, data.Length - offset);
                if (count == 0) throw new IOException("Transferdatei geaendert.");
                offset += count;
            }
            if (input.ReadByte() != -1) throw new IOException("Transferdatei geaendert.");
            using (var stream = new MemoryStream(data, false))
                if (!XNode.DeepEquals(parsed, Transfer.ReadXml(stream).Root)) throw new InputException("Transferdatei waehrend der Verarbeitung geaendert.");
            return data;
        }
        private static XElement CopyFields(XElement section, string fields)
        {
            // Explicit allowlist; never copy unknown elements, attributes, comments or PIs.
            var copy = new XElement(section.Name);
            foreach (var field in fields.Split(' '))
                if (section.Element(field) != null) copy.Add(new XElement(field, section.Text(field)));
            return copy;
        }
        private static XElement CopyGroup(XElement section, string fields, string group, string item, string itemFields)
        {
            var copy = CopyFields(section, fields);
            var items = Transfer.Group(section, group, item);
            if (section.Element(group) != null)
                copy.Add(new XElement(group, items.Select(e => CopyFields(e, itemFields))));
            return copy;
        }
        private byte[] Sanitize(XElement root)
        {
            var settings = CopyFields(Transfer.Section(root, "ExportSettings"), "Format Profile Version ValidationRules");
            settings.Add(new XElement("TransferAttachment", "NONE")); // No recursive self-attachment.
            var sanitized = new XElement("DelaproInvoiceTransfer", new XAttribute("version", "2.0"), settings,
                CopyFields(Transfer.Section(root, "Head"), "InvoiceNo InvoiceDate DeliveryDate Currency DocumentType BuyerReference CustomerNo OriginalInvoiceNo OriginalInvoiceDate BuyerOrderNo BuyerOrderDate"),
                CopyGroup(Transfer.Section(root, "Seller"), "Name Name2 LegalRegistrationID LegalRegistrationSchemeID LegalInformation ElectronicAddress ElectronicAddressSchemeID Street AddressLine2 AddressLine3 Zip City Region Country VatId TaxNo ContactName ContactPhone ContactEMail",
                    "Identifiers", "Identifier", "ID SchemeID"),
                CopyFields(Transfer.Section(root, "Buyer"), "CustomerNo Name Name2 Street Zip City Country ElectronicAddress ElectronicAddressSchemeID VatId"),
                CopyGroup(Transfer.Section(root, "Payment"), "PaymentMeansCode PaymentMeansText SkontoTage SkontoLeis SkontoMat ZielTage PaymentTerms SkontoBasisLeis SkontoBasisMat",
                    "BankAccounts", "BankAccount", "AccountID AccountName BIC"),
                CopyFields(Transfer.Section(root, "Totals"), "NetAmount TaxAmount GrossAmount"),
                CopyFields(Transfer.Section(root, "Taxes"), "VatRate TaxBase TaxAmount TaxCategory TaxExemptionReason"),
                new XElement("Lines", Transfer.Section(root, "Lines").Elements("Line").Select(line =>
                    CopyFields(line, "LineNo ItemNo Description Quantity UnitPrice LineAmount VatRate UnitCode IsDocumentAllowance"))));
            // Preserve only public attachment metadata; use the embedded filename as the
            // replay path, so internal subdirectories need not be disclosed.
            if (items.Count != 0)
                sanitized.Add(new XElement("Attachments", items.Select(a => new XElement("Attachment",
                    new XElement("IssuerAssignedID", a.Id),
                    a.Name == "" ? null : new XElement("Name", a.Name),
                    new XElement("MimeCode", a.MimeCode), new XElement("FilePath", a.FileName)))));
            using (var stream = new MemoryStream())
            {
                using (var writer = XmlWriter.Create(stream, WriterSettings())) sanitized.Save(writer);
                return stream.ToArray();
            }
        }
        private static XmlWriterSettings WriterSettings()
        {
            return new XmlWriterSettings { Encoding = new UTF8Encoding(false), Indent = true, NewLineChars = "\n", NewLineHandling = NewLineHandling.Entitize };
        }
        private static XElement Guideline(XDocument doc)
        {
            return doc.Root.Elements(Rsm + "ExchangedDocumentContext").Single()
                .Elements(Ram + "GuidelineSpecifiedDocumentContextParameter").Single().Elements(Ram + "ID").Single();
        }
        private static XElement Agreement(XDocument doc)
        {
            return doc.Root.Elements(Rsm + "SupplyChainTradeTransaction").Single().Elements(Ram + "ApplicableHeaderTradeAgreement").Single();
        }
        internal void Apply(string path)
        {
            if (!extension && items.Count == 0) return; // Normal legacy output is not even reserialized.
            var original = Transfer.ReadXml(path);
            if (original.Root == null || original.Root.Name != Rsm + "CrossIndustryInvoice" || Guideline(original).Value != StandardGuideline)
                throw new InputException("CII-Postprocessing: XRechnung-3.0-Basisprofil erwartet.");
            var modified = new XDocument(original);
            var agreement = Agreement(modified);
            var existing = agreement.Elements(Ram + "AdditionalReferencedDocument").ToArray();
            foreach (var attachment in items)
            {
                if (existing.Any(e => string.Equals((string)e.Element(Ram + "IssuerAssignedID"), attachment.Id, StringComparison.OrdinalIgnoreCase) ||
                    e.Elements(Ram + "AttachmentBinaryObject").Any(b => string.Equals((string)b.Attribute("filename"), attachment.FileName, StringComparison.OrdinalIgnoreCase))))
                    throw new InputException("Anhang kollidiert mit vorhandener CII-Dokumentenreferenz.");
            }
            // D16B HeaderTradeAgreementType: AdditionalReferencedDocument before the following schema members.
            var anchor = agreement.Elements().FirstOrDefault(e => AfterAdditional.Contains(e.Name));
            foreach (var attachment in items)
            {
                if (anchor == null) agreement.Add(attachment.ToCii());
                else anchor.AddBeforeSelf(attachment.ToCii());
            }
            if (extension) Guideline(modified).Value = ExtensionGuideline;
            using (var writer = XmlWriter.Create(path, WriterSettings())) modified.Save(writer);

            // Read the FINAL serialization, not the in-memory nodes. Verify each binary hash and metadata,
            // then undo exactly the intentional changes and compare the entire remaining invoice.
            var actual = Transfer.ReadXml(path);
            if (Guideline(actual).Value != (extension ? ExtensionGuideline : StandardGuideline))
                throw new InputException("Kontroll-Lesen: BT-24 stimmt nicht.");
            var documents = Agreement(actual).Elements(Ram + "AdditionalReferencedDocument").ToArray();
            if (documents.Length != existing.Length + items.Count) throw new InputException("Kontroll-Lesen: Anzahl Dokumentenreferenzen stimmt nicht.");
            for (int i = 0; i < items.Count; i++)
            {
                var expected = items[i];
                var node = documents[existing.Length + i];
                var binary = node.Elements(Ram + "AttachmentBinaryObject").Single();
                if (!XNode.DeepEquals(node, expected.ToCii()) ||
                    !Sha256(Decode(binary.Value)).SequenceEqual(expected.Hash))
                    throw new InputException("Kontroll-Lesen: Anhang oder SHA-256 stimmt nicht.");
                node.Remove();
            }
            Guideline(actual).Value = StandardGuideline;
            if (!XNode.DeepEquals(original.Root, actual.Root))
                throw new InputException("Kontroll-Lesen: Rechnungsdaten durch Postprocessing geaendert.");
        }
    }
}
