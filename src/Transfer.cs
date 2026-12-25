using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Xml;
using System.Xml.Linq;
using s2industries.ZUGFeRD;

namespace DlpXRechnung
{
    internal sealed class InputException : Exception
    {
        internal InputException(string message) : base(message) { }
    }

    internal static class Transfer
    {
        internal static readonly CultureInfo Culture = CultureInfo.InvariantCulture;
        internal static XDocument ReadXml(string path)
        {
            using (var input = File.OpenRead(path)) return ReadXml(input);
        }
        internal static XDocument ReadXml(Stream input)
        {
            var settings = new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null, MaxCharactersInDocument = 32 * 1024 * 1024 };
            using (var reader = XmlReader.Create(input, settings)) return XDocument.Load(reader);
        }
        internal static XElement Load(Stream input)
        {
            var root = ReadXml(input).Root;
            if (root == null || root.Name != "DelaproInvoiceTransfer" || (string)root.Attribute("version") != "2.0")
                throw new InputException("Erwartet: DelaproInvoiceTransfer version=2.0.");
            CheckCardinality(root, "", 0);
            // Legacy fields are not part of 2.0. Reject them rather than use or silently ignore them.
            RejectLegacy(root, "Seller", "IBAN BIC BankName EMail Phone Fax");
            RejectLegacy(root, "Buyer", "EMail");
            RejectLegacy(root, "Payment", "IBAN BIC");
            return root;
        }
        private static void RejectLegacy(XElement root, string section, string fields)
        {
            var parent = root.Element(section);
            if (parent != null && fields.Split(' ').Any(f => parent.Element(f) != null))
                throw new InputException("Transfer 2.0: nicht mehr zulaessige Felder in " + section + ".");
        }
        private static void CheckCardinality(XElement parent, string path, int depth)
        {
            if (depth > 32) throw new InputException("Transfer-XML zu tief verschachtelt.");
            foreach (var group in parent.Elements().GroupBy(e => e.Name))
            {
                var childPath = path + "/" + group.Key;
                bool repeated = childPath == "/Seller/Identifiers/Identifier" || childPath == "/Payment/BankAccounts/BankAccount" ||
                    childPath == "/Lines/Line" || childPath == "/Attachments/Attachment" || childPath == "/Meta/InvoiceComments/Comment";
                if (!repeated && group.Count() > 1) throw new InputException("Mehrfaches Feld oder Gruppe: " + childPath);
                foreach (var child in group) CheckCardinality(child, childPath, depth + 1);
            }
        }
        internal static XElement[] Group(XElement parent, string name, string item)
        {
            var groups = parent.Elements(name).ToArray();
            if (groups.Length > 1) throw new InputException("Mehrfache Gruppe: " + name);
            if (groups.Length == 0) return new XElement[0];
            if (groups[0].Elements().Any(e => e.Name != item) ||
                groups[0].Nodes().OfType<XText>().Any(t => !string.IsNullOrWhiteSpace(t.Value)))
                throw new InputException("Ungueltige Gruppe: " + name);
            return groups[0].Elements(item).ToArray();
        }
        internal static XElement Section(XElement parent, string name)
        {
            var elements = parent.Elements(name).ToArray();
            if (elements.Length != 1) throw new InputException("Abschnitt " + name + " fehlt oder ist mehrfach vorhanden.");
            return elements[0];
        }
        internal static string Text(this XElement section, string name)
        {
            var elements = section.Elements(name).ToArray();
            if (elements.Length > 1 || (elements.Length == 1 && elements[0].HasElements))
                throw new InputException("Mehrdeutiges Feld: " + section.Name + "/" + name);
            return elements.Length == 0 ? "" : elements[0].Value.Trim();
        }
        internal static string Required(this XElement section, string name)
        {
            var value = section.Text(name);
            if (value.Length == 0) throw new InputException("Pflichtfeld fehlt: " + section.Name + "/" + name);
            return value;
        }
        internal static decimal Number(this XElement section, string name)
        {
            decimal value;
            if (!decimal.TryParse(section.Required(name), NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint, Culture, out value))
                throw new InputException("Ungueltige Zahl: " + section.Name + "/" + name);
            return value;
        }
        internal static decimal Money(this XElement section, string name)
        {
            var value = section.Number(name);
            if (Round(value) != value) throw new InputException("Geldbetrag hat mehr als zwei Nachkommastellen: " + section.Name + "/" + name);
            return value;
        }
        internal static decimal Round(decimal value) { return Math.Round(value, 2, MidpointRounding.AwayFromZero); }
        internal static DateTime? Date(this XElement section, string name, bool required = false)
        {
            var value = required ? section.Required(name) : section.Text(name);
            if (value == "") return null;
            DateTime date;
            if (!DateTime.TryParseExact(value, "yyyy-MM-dd", Culture, DateTimeStyles.None, out date))
                throw new InputException("Ungueltiges Datum: " + section.Name + "/" + name);
            return date;
        }
        internal static int Days(this XElement section, string name)
        {
            var value = section.Number(name);
            if (value < 0 || value > 3650 || value != decimal.Truncate(value)) throw new InputException("Ungueltige Tagesanzahl: " + name);
            return (int)value;
        }
        internal static T Code<T>(string text, string field) where T : struct
        {
            T value;
            if (!Enum.TryParse(text, true, out value) || !Enum.IsDefined(typeof(T), value) || !string.Equals(value.ToString(), text, StringComparison.OrdinalIgnoreCase))
                throw new InputException("Nicht unterstuetzter Code: " + field);
            return value;
        }
    }

    internal sealed class ExportSettings
    {
        internal string Format, ProfileName, VersionName, Rules;
        internal Profile InvoiceProfile;
        internal ZUGFeRDVersion Version;
        internal bool IsXRechnung { get { return InvoiceProfile == Profile.XRechnung; } }
        internal bool IsExtension { get { return Format == "XRECHNUNG" && ProfileName == "EXTENSION"; } }
        internal static ExportSettings Read(XElement root)
        {
            var s = Transfer.Section(root, "ExportSettings");
            return Resolve(s.Text("Format"), s.Text("Profile"), s.Text("Version"), s.Text("ValidationRules"));
        }
        internal static ExportSettings Resolve(string format, string profile, string version, string rules)
        {
            format = format.ToUpperInvariant(); profile = profile.ToUpperInvariant(); version = version.ToUpperInvariant(); rules = rules.ToUpperInvariant();
            if (format == "" || format == "AUTO") format = "ZUGFERD";
            if (format != "ZUGFERD" && format != "XRECHNUNG") throw new InputException("Format: ZUGFERD oder XRECHNUNG erwartet.");
            if (profile == "" || profile == "AUTO") profile = format == "XRECHNUNG" ? "XRECHNUNG" : "EN16931";
            var result = new ExportSettings { Format = format, ProfileName = profile };
            switch (profile)
            {
                case "EN16931": result.InvoiceProfile = Profile.Comfort; break;
                case "EXTENDED": result.InvoiceProfile = Profile.Extended; break;
                case "XRECHNUNG": result.InvoiceProfile = Profile.XRechnung; break;
                case "EXTENSION":
                    if (format != "XRECHNUNG") throw new InputException("Profil EXTENSION verlangt Format XRECHNUNG.");
                    // The generator writes the normal XRechnung CIUS. CII postprocessing sets BT-24.
                    result.InvoiceProfile = Profile.XRechnung; break;
                default: throw new InputException("Profil nicht unterstuetzt.");
            }
            if (format == "XRECHNUNG" && !result.IsXRechnung) throw new InputException("Format XRECHNUNG verlangt Profil XRECHNUNG oder EXTENSION.");
            if (version == "" || version == "AUTO") version = format == "XRECHNUNG" ? "3.0" : "2.3";
            if (format == "XRECHNUNG")
            {
                if (version != "3.0") throw new InputException("XRechnung: nur Versionsfamilie 3.0 oder AUTO; keine Zusage fuer einzelne Bundles (z.B. 3.0.2).");
                result.Version = ZUGFeRDVersion.Version23;
            }
            else
            {
                switch (version)
                {
                    case "2.0": result.Version = ZUGFeRDVersion.Version20; break;
                    case "2.3": result.Version = ZUGFeRDVersion.Version23; break;
                    default: throw new InputException("ZUGFeRD: nur 2.0, 2.3 oder AUTO; 1.0 ist kein EN16931-Format.");
                }
                if (result.IsXRechnung && result.Version != ZUGFeRDVersion.Version23) throw new InputException("Profil XRECHNUNG verlangt ZUGFeRD 2.3.");
            }
            if (rules == "" || rules == "AUTO") rules = result.IsXRechnung ? "XRECHNUNG" : "EN16931";
            if (rules == "PEPPOL") throw new InputException("PEPPOL-BIS-Regelwerk nicht implementiert: kein Peppol-Profil im Fork und keine offiziellen Regeln enthalten. Kein stiller Fallback.");
            if (rules != "EN16931" && rules != "XRECHNUNG") throw new InputException("Unbekanntes Regelwerk.");
            if (rules == "XRECHNUNG" && !result.IsXRechnung) throw new InputException("Regelwerk XRECHNUNG verlangt Profil XRECHNUNG.");
            result.Rules = rules; result.VersionName = version;
            return result;
        }
    }
}
