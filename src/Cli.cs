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
                bool options = true;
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
            var root = Transfer.Load(input);
            IInvoiceGenerator generator = new ComputerhofGenerator();
            string summary = null;
            WriteAtomic(output, temp => summary = generator.Generate(root, temp));
            var message = "OK: CII-XML erzeugt (" + summary + "). Lokale Plausibilitätsprüfung, keine offizielle Validierung.";
            if (!quiet) Console.WriteLine(message); Log(message);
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
  --               Ende der Optionen

Transfer: DelaproInvoiceTransfer version=1.0; XML-Encoding laut Deklaration.
ExportSettings: ZUGFERD / XRECHNUNG; EN16931 / EXTENDED / XRECHNUNG;
Version AUTO, 2.0, 2.3 (ZUGFERD) bzw. AUTO, 3.0 (XRECHNUNG).
Regelwerk AUTO / EN16931 / XRECHNUNG: lokale Prüfung.
PEPPOL und nicht implementierte Versionen: Fehler, kein Fallback.
Exitcodes: 0 OK, 2 Aufruf, 3 Daten/Optionen, 4 Datei/I/O, 5 Generator.
Nur XML; keine PDF-Verarbeitung und keine offizielle Schematron-Validierung.");
        }
    }
}
