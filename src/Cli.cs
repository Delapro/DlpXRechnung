using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Xml;
using System.Xml.Linq;

namespace DlpXRechnung
{
    internal static class Cli
    {
        private static readonly string BuildFramework = typeof(Cli).Assembly
            .GetCustomAttributes(typeof(AssemblyMetadataAttribute), false).Cast<AssemblyMetadataAttribute>()
            .Single(attribute => attribute.Key == "DlpTargetFramework").Value;
        private static readonly string BuildIdentity = "DlpXRechnung " + typeof(Cli).Assembly.GetName().Version.ToString(3)
            + " [" + BuildFramework + "] (Computerhof v18.3.0)";
        private static bool debug, verbose, quiet;
        private static string logFile;
        internal static int Run(string[] args)
        {
            debug = verbose = quiet = false;
            logFile = null;
            try
            {
                if (args.Length == 0 || (args.Length == 1 && (args[0] == "--help" || args[0] == "-h"))) { Help(); return 0; }
                if (args.Length == 1 && args[0] == "--version") { Console.WriteLine(BuildIdentity); return 0; }
                if (args.Length == 1 && args[0] == "--licenses") { Console.WriteLine(BuildIdentity); Program.PrintLicenses(); return 0; }
                if (args[0] == "--export-licenses")
                {
                    if (args.Length > 2 || (args.Length == 2 && (string.IsNullOrWhiteSpace(args[1]) || args[1].StartsWith("-", StringComparison.Ordinal))))
                        throw new ArgumentException("--export-licenses erwartet optional genau ein Verzeichnis.");
                    Console.WriteLine(BuildIdentity);
                    Program.ExportLicenses(args.Length == 2 ? args[1] : Directory.GetCurrentDirectory());
                    Console.WriteLine("OK: LICENSE, NOTICE und THIRD-PARTY-NOTICES.txt exportiert.");
                    return 0;
                }
                var paths = new System.Collections.Generic.List<string>();
                bool options = true, mock = false;
                int? mockExitCode = null;
                string requestedLog = null;
                for (int i = 0; i < args.Length; i++)
                {
                    string arg = args[i];
                    if (options && arg == "--") { options = false; continue; }
                    if (options && arg.StartsWith("-", StringComparison.Ordinal))
                    {
                        switch (arg)
                        {
                            case "--debug": debug = true; break;
                            case "--verbose": verbose = true; break;
                            case "--quiet": quiet = true; break;
                            case "--mock": mock = true; break;
                            case "--mock-exitcode":
                                int code;
                                if (mockExitCode.HasValue || ++i >= args.Length ||
                                    !int.TryParse(args[i], NumberStyles.None, CultureInfo.InvariantCulture, out code) ||
                                    (code != 0 && code != 2 && code != 3 && code != 4 && code != 5))
                                    throw new ArgumentException("--mock-exitcode verlangt genau einen Exitcode: 0, 2, 3, 4 oder 5.");
                                mockExitCode = code; break;
                            case "--log-file":
                                if (requestedLog != null || ++i >= args.Length || string.IsNullOrWhiteSpace(args[i]) || args[i].StartsWith("--", StringComparison.Ordinal))
                                    throw new ArgumentException("--log-file verlangt genau einen Dateipfad.");
                                requestedLog = args[i]; break;
                            default: throw new ArgumentException("Unbekannte Option. Siehe --help.");
                        }
                    }
                    else paths.Add(arg);
                }
                if (paths.Count != 2 || (quiet && (verbose || debug))) throw new ArgumentException("Zwei XML-Dateipfade angeben; --quiet nicht mit --verbose/--debug kombinieren. Siehe --help.");
                if (mockExitCode.HasValue && !mock) throw new ArgumentException("--mock-exitcode ist nur mit --mock erlaubt.");
                var input = Path.GetFullPath(paths[0]);
                var output = Path.GetFullPath(paths[1]);
                Distinct(input, output);
                if (!EqualsOption(Path.GetExtension(input), ".xml") || !EqualsOption(Path.GetExtension(output), ".xml")) throw new ArgumentException("XML-Dateien erwartet.");
                if (requestedLog != null || debug)
                {
                    var candidate = Path.GetFullPath(requestedLog ?? "DlpXRechnung.log");
                    Distinct(input, output, candidate);
                    // Never write a log into an input/output XML or the legacy printer log.
                    if (EqualsOption(Path.GetExtension(candidate), ".xml") || EqualsOption(Path.GetFileName(candidate), "PrnDrv.LOG"))
                        throw new ArgumentException("Separate UTF-8-Logdatei erforderlich (kein XML, kein PrnDrv.LOG).");
                    // Do not mix encodings with an existing arbitrary file.
                    if (File.Exists(candidate))
                    {
                        using (var reader = new StreamReader(candidate, new UTF8Encoding(false, true), false))
                        { var buffer = new char[4096]; while (reader.Read(buffer, 0, buffer.Length) > 0) { } }
                    }
                    using (var stream = File.Open(candidate, FileMode.Append, FileAccess.Write, FileShare.Read)) { }
                    logFile = candidate;
                }
                if (!quiet) Console.WriteLine(BuildIdentity);
                Log("Start; CLR " + Environment.Version);
                if (mock) return RunMock(input, output, mockExitCode ?? 0);
                if (verbose && !quiet) Console.WriteLine("Transfer-XML wird geprüft und in CII umgesetzt.");
                Generate(input, output);
                return 0;
            }
            catch (InputException e) { return Error(3, e.Message); }
            catch (XmlException e) { return Error(3, "XML ungültig (Zeile " + e.LineNumber + ", Spalte " + e.LinePosition + ")."); }
            catch (DecoderFallbackException) { return Error(4, "Logdatei ist nicht gültig UTF-8."); }
            catch (UnauthorizedAccessException) { return Error(4, "Zugriff verweigert."); }
            catch (IOException) { return Error(4, "Datei-/I/O-Fehler."); }
            catch (ArgumentException e) { return Error(2, e.Message); }
            catch (Exception e) { return Error(5, e.GetType().Name + ": Fehler bei XML-Erzeugung."); }
        }
        private static bool EqualsOption(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }
        private static void Generate(string inputName, string outputName)
        {
            var input = Path.GetFullPath(inputName); var output = Path.GetFullPath(outputName);
            Distinct(input, output);
            if (!EqualsOption(Path.GetExtension(input), ".xml") || !EqualsOption(Path.GetExtension(output), ".xml")) throw new ArgumentException("XML-Dateien erwartet.");
            XElement root;
            CiiAttachmentProcessor attachments;
            CiiTransferData data;
            using (var source = File.OpenRead(input))
            {
                root = Transfer.Load(source);
                var settings = ExportSettings.Read(root);
                data = new CiiTransferData(root, settings);
                attachments = CiiAttachmentProcessor.Prepare(root, settings, source, input, output, logFile);
            }
            if (attachments.IncludesOriginal)
            {
                const string warning = "ORIGINAL: Ungefilterte Transferdaten werden eingebettet; Datenschutz beachten.";
                Console.Error.WriteLine(BuildIdentity + ": WARNUNG: " + warning); Log(warning);
            }
            IInvoiceGenerator generator = new ComputerhofGenerator();
            string summary = null;
            WriteAtomic(output, temp =>
            {
                summary = generator.Generate(root, temp); // Existing generator control-read first.
                data.Apply(temp); // Transfer 2.0 header groups, with serialized control-read.
                attachments.Apply(temp); // Check final BT-24, attachments and unchanged invoice before publication.
                data.FinalizeInvoice(temp, BuildIdentity, summary); // Explicit comments; verify unchanged CII again.
            });
            var message = "OK: CII-XML erzeugt (" + summary + "). Lokale Plausibilitätsprüfung, keine offizielle Validierung.";
            if (!quiet) Console.WriteLine(message); Log(message);
        }
        private static int RunMock(string input, string output, int exitCode)
        {
            const string warning = "MOCK: Nur Integrationstest; keine E-Rechnung und keine fachliche Validierung.";
            Console.Error.WriteLine(BuildIdentity + ": WARNUNG: " + warning);
            Log(warning);
            if (Environment.GetEnvironmentVariable("DLPXRECHNUNG_ALLOW_MOCK") != "1")
                throw new ArgumentException("MOCK nicht freigegeben: DLPXRECHNUNG_ALLOW_MOCK=1 nur in der Testumgebung setzen.");

            // Use the real secure reader and settings resolver, but never invoke the invoice mapper/writer.
            XElement root;
            using (var source = File.OpenRead(input))
            {
                root = Transfer.Load(source);
                // Validate the attachment contract too, but do not generate or embed any payload in mock mode.
                CiiAttachmentProcessor.Prepare(root, ExportSettings.Read(root), source, input, output, logFile);
            }
            var head = Transfer.Section(root, "Head");
            head.Required("InvoiceNo");
            head.Date("InvoiceDate", true);
            foreach (var section in new[] { "Seller", "Buyer", "Payment", "Totals", "Taxes" })
                Transfer.Section(root, section);
            var lines = Transfer.Section(root, "Lines");
            if (!lines.Elements("Line").Any() || lines.Elements().Any(line => line.Name != "Line"))
                throw new InputException("Lines muss mindestens ein Line-Element und keine anderen Elemente enthalten.");

            // Actual argument/input errors take precedence over a requested simulated error.
            if (exitCode != 0)
            {
                Log("MOCK: simulierter Exitcode " + exitCode.ToString(CultureInfo.InvariantCulture));
                return Error(exitCode, "MOCK: simulierter Fehler; keine Ausgabedatei geschrieben.");
            }
            WriteAtomic(output, temp =>
            {
                var settings = new XmlWriterSettings { Encoding = new UTF8Encoding(false), Indent = true };
                using (var writer = XmlWriter.Create(temp, settings))
                    new XElement("DlpXRechnungMock", new XAttribute("version", "1.0"),
                        new XAttribute("mock", "true")).Save(writer);
            });
            const string message = "MOCK: OK (Test-XML erzeugt; keine E-Rechnung).";
            if (!quiet) Console.WriteLine(message);
            Log(message);
            return 0;
        }
        private static void Distinct(params string[] files)
        {
            if (files.Distinct(Path.DirectorySeparatorChar == '\\' ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal).Count() != files.Length) throw new ArgumentException("Eingabe- und Ausgabepfad muessen verschieden sein.");
        }
        private static string TempPath(string output)
        {
            return Path.Combine(Path.GetDirectoryName(output), ".dlpx-" + Guid.NewGuid().ToString("N") + ".tmp" + Path.GetExtension(output));
        }
        private static void WriteAtomic(string output, Action<string> write)
        {
            if (!Directory.Exists(Path.GetDirectoryName(output))) throw new DirectoryNotFoundException("Zielverzeichnis fehlt.");
            var temporary = TempPath(output);
            try
            {
                write(temporary);
                if (File.Exists(output)) File.Replace(temporary, output, null);
                else File.Move(temporary, output);
            }
            finally { SafeDelete(temporary); }
        }
        private static void SafeDelete(string file)
        {
            try { if (File.Exists(file)) File.Delete(file); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        }
        private static int Error(int code, string message)
        {
            Console.Error.WriteLine(BuildIdentity + ": FEHLER " + code + ": " + message);
            Log("FEHLER " + code + "; Details siehe stderr.");
            return code;
        }
        private static void Log(string message)
        {
            if (logFile == null) return;
            try { File.AppendAllText(logFile, DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture) + " " + BuildIdentity + " " + message.Replace('\r', ' ').Replace('\n', ' ') + Environment.NewLine, new UTF8Encoding(false)); }
            catch (IOException) { Console.Error.WriteLine("WARNUNG: Logdatei konnte nicht geschrieben werden."); }
            catch (UnauthorizedAccessException) { Console.Error.WriteLine("WARNUNG: Logdatei konnte nicht geschrieben werden."); }
        }
        private static void Help()
        {
            Console.WriteLine(BuildIdentity + @"
DeLaPro E-Rechnungskonverter

DlpXRechnung <Transfer-XML> <Rechnungs-XML> [Optionen]
  --help, -h       Hilfe (auch ohne Argumente)
  --version        Programmversion, Build-Zielframework und Bibliotheksversion
  --licenses       Vollständige eingebettete Lizenzinformationen anzeigen
  --export-licenses [PATH]
                   Drei Lizenzdateien im aktuellen/angegebenen Verzeichnis erzeugen
                   (vorhandene Dateien werden nicht überschrieben)
  --debug          Debug-Log (Standard: DlpXRechnung.log, UTF-8)
  --verbose        Erweiterte Konsolenausgabe
  --quiet          Nur Fehler/Hinweise, keine Erfolgsausgabe
  --log-file PATH  Eigenständiges UTF-8-Log, auch ohne --debug
  --mock           Nur Integrationstest, keine E-Rechnung; Freigabe über
                   DLPXRECHNUNG_ALLOW_MOCK=1 in der Prozessumgebung erforderlich
  --mock-exitcode N
                   Nur mit --mock; 0 (Standard), 2, 3, 4 oder 5 simulieren
                   Bei Fehler keine Zieldatei erzeugen/überschreiben
  --               Ende der Optionen

Transfer: DelaproInvoiceTransfer version=2.0; XML-Encoding laut Deklaration.
PaymentMeansCode 10 / 30 / 58; BankAccounts nur fuer 30/58.
ExportSettings: ZUGFERD / XRECHNUNG; EN16931 / EXTENDED / XRECHNUNG / EXTENSION;
EXTENSION nur Format XRECHNUNG, Version 3.0 (oder AUTO).
Optionale BG-24-Anhänge: Attachments/Attachment (relativer FilePath), nur Format XRECHNUNG.
TransferAttachment NONE / ORIGINAL / SANITIZED; XML nur EXTENSION.
Version AUTO, 2.0, 2.3 (ZUGFERD) bzw. AUTO, 3.0 (XRECHNUNG).
Regelwerk AUTO / EN16931 / XRECHNUNG: lokale Prüfung.
PEPPOL und nicht implementierte Versionen: Fehler, kein Fallback.
Exitcodes: 0 OK, 2 Aufruf, 3 Daten/Optionen, 4 Datei/I/O, 5 Generator.
Nur XML; keine PDF-Verarbeitung und keine offizielle Schematron-Validierung.");
        }
    }
}
