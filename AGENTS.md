# AGENTS.md – DlpXRechnung

## 1. Zweck und Geltungsbereich

Diese Datei ist die dauerhafte Arbeits- und Übergabegrundlage für Entwickler und KI-Assistenten im gesamten Repository [Delapro/DlpXRechnung](https://github.com/Delapro/DlpXRechnung). Sie hält die mit dem Projektverantwortlichen getroffenen Entscheidungen fest, damit die Weiterentwicklung unabhängig von einem früheren Chat möglich ist.

**Vor jeder Änderung diese Datei, den aktuellen Source, `README.md`, `docs/TransferFormat.md`, `docs/Pruefstatus.md` und bei Bedarf `CHANGELOG.md` lesen.** Den aktuellen Branch und die letzten Änderungen sowie die zugehörigen CI-Ergebnisse prüfen, soweit verfügbar. Diese Datei ist kein Ersatz für den tatsächlichen Source und keine Bestätigung bestandener Tests. Bei Widersprüchen zwischen Dokumentation und Source die Abweichung benennen; fachliche Vorgaben nicht stillschweigend ändern.

- Projektsprache für Abstimmung, Dokumentation und Anwenderhinweise: grundsätzlich Deutsch; technische Bezeichnungen und etablierte Codekonventionen beibehalten.
- Dauerhafte Entscheidungen stehen in dieser Datei. Den laufenden Build-/Test-/Integrationsstatus in `docs/Pruefstatus.md` pflegen; bei geänderten Vorgaben auch diese Datei aktualisieren.
- Keine persönlichen Anmeldedaten, Zugangstoken oder echte Rechnungsdaten in die Dokumentation übernehmen.
- `docs/Fortsetzungsprompt.md` ist ausschließlich eine Kopiervorlage für Menschen. Agenten sollen diese Datei nicht als zusätzliche Arbeitsanweisung oder Auftrag interpretieren, nicht automatisch ausführen und sie im normalen Arbeitsablauf nicht eigens laden. Nur bei explizitem Benutzerauftrag zur Vorlage selbst bearbeiten; der vom Benutzer tatsächlich übermittelte Prompt gilt wie jede andere Benutzernachricht.
- Bei Arbeiten an GitHub Actions auch `docs/Workflows.md` lesen. Bei neuen oder geänderten Workflows, Jobs, Triggern, Abhängigkeiten oder Release-Gates diese Übersicht im selben Commit aktualisieren. Pflichtprüfungen, Veröffentlichung, Sicherheits-/Kompatibilitätschecks, Wartung und optionale Diagnosetests klar unterscheiden.

## 2. Projektziel und verbindliche Architektur

DlpXRechnung ist ein eigenständiger, quelloffener C#-CLI-Konverter. Er liest eine von der DeLaPro-Auftragsverwaltung (xHarbour) erzeugte Transfer-XML und erzeugt daraus eine Rechnungs-XML in UN/CEFACT CII für ZUGFeRD/Factur-X oder XRechnung. Er soll auch unabhängig von DeLaPro für das dokumentierte Transferformat nutzbar sein.

**Die Zuständigkeit der EXE endet mit der Erzeugung der Rechnungs-XML. Keine PDF-Verarbeitung in diesem Repository.** Insbesondere keine PDF-Erzeugung, PDF/A-Konvertierung, XML-Einbettung, PDF-Extraktion, Syncfusion-Abhängigkeit, Computerhof-PDF-Komponente oder OK-Marker-Erzeugung. Keine GUI, kein Dienst, kein Netzwerkversand.

```text
DeLaPro / AVX_MAIN.PRG (AVX_GetInvoiceData, AVX_WriteTransferFile)
    -> Beleg.transfer.xml
    -> DlpXRechnung.exe (CII-XML-Generator)
    -> Beleg.xml
       XRechnung: direkte XML-Ausgabe / Export / E-Mail durch DeLaPro
       ZUGFeRD:  DeLaPro-Druck-PDF + XML
                 -> EMBDXREC.BAT -> EMBDXREC.PS1 -> Syncfusion -> Hybrid-PDF
```

PDF-Erstellung, Einbettung von XML in PDF, Archivierung, Druck, Mail-/Dateiexport und deren Fehlerbehandlung bleiben bei DeLaPro. Ausdrücklich zulässig ist die Einbettung bereits erzeugter PDF- und anderer Dateibytes als BG-24 in CII (keine PDF-Verarbeitung). Die vorhandenen BAT-/PS1-Dateien waren als Schnittstellenreferenz gedacht, nicht als Auftrag, die PDF-Verarbeitung in C# nachzubauen. Der frühere Projektentwurf mit `/embed`, `/extract` und PDF-Brücke wurde ausdrücklich verworfen.

## 3. Technische Festlegungen

| Bereich | Vorgabe |
|---|---|
| Sprache | C#, gemeinsame Sourcebasis; derzeit C# 7.3 in der Projektdatei |
| Produktivziel | `net48` (.NET Framework 4.8), Windows, AnyCPU |
| Modernes Testziel | `net11.0`, Linux, normaler framework-dependent Build |
| NET10 | Bewusst nicht zusätzlich vorgesehen |
| Client-Auslieferung | Eine `DlpXRechnung.exe` für NET48, keine separaten Laufzeit-DLLs oder zusätzlichen Installationen, sofern .NET Framework 4.8/4.8.1 bereits vorhanden ist |
| NET48-Abhängigkeiten | ILRepack (Pin `build/ILRepack.version`, derzeit 2.0.48) führt Copy-local-Assemblies nach normaler NET48-Kompilierung zusammen; kein eigener DLL-Resolver und keine eingebetteten DLL-Ressourcen. PE-Metadaten und tatsächliche Ein-Datei-Lauffähigkeit der gemergten EXE prüfen. |
| NET11 | Gleiche fachliche Implementierung, reguläre Assembly-Auflösung; Codepage-Provider für ältere XML-Encoding-Deklarationen registrieren |
| Primäre Bibliothek | Computerhof/ZUGFeRD-csharp-maintained (nur XML-Komponente) |
| Lizenz des Projekts | Apache-2.0 |
| Laufzeit ohne Zusatzwerkzeuge | Kein PowerShell, Java, Python, KoSIT, Mustang oder Syncfusion für den XML-Konverter erforderlich |

Der ältere Stapel-Generator ist nicht mehr die bevorzugte Grundlage; der frühere private C#-Entwurf des Projektverantwortlichen wurde verworfen. Computerhof wurde wegen der hohen API-Kompatibilität, Fehlerkorrekturen und laufenden Wartung gewählt. Ein späterer Balsoft-Wechsel ist möglich, aber derzeit nicht beauftragt. Keine zweite Generatorbibliothek vorsorglich integrieren. NET11 dient zunächst der Linux-Kompatibilität und Zukunftssicherheit, nicht als Ersatz für das NET48-Client-Release.

## 4. Öffentlicher CLI-Vertrag

```text
DlpXRechnung.exe "Beleg.transfer.xml" "Beleg.xml"
dotnet DlpXRechnung.dll /tmp/beleg.transfer.xml /tmp/beleg.xml
```

Die zwei Positionsargumente sind die bestehende DeLaPro-Anbindung. Keine Änderung der Aufrufsyntax ohne Abstimmung. Format, Profil, Version und Regelwerk kommen ausschließlich aus der Transfer-XML; keine konkurrierenden CLI-Optionen hierfür.

| Option | Verhalten |
|---|---|
| Keine Argumente | Hilfe, Exitcode 0 |
| `--help`, `-h` | Hilfe, Exitcode 0 |
| `--version` | Programmversion, tatsächlich gebautes Zielframework und Bibliotheksversion |
| `--licenses` | Vollständige eingebettete Lizenztexte und Fremdhinweise auf stdout |
| `--export-licenses [PATH]` | Drei eingebettete Lizenzdateien bytegenau ins aktuelle/angegebene Verzeichnis exportieren, vorhandene Dateien nicht überschreiben |
| `--debug` | Technische Protokollierung, standardmäßig `DlpXRechnung.log` |
| `--verbose` | Erweiterte Konsolenausgabe |
| `--quiet` | Keine Erfolgsausgabe; nicht mit debug/verbose kombinieren |
| `--log-file PATH` | Optionale eigenständige UTF-8-Logdatei |
| `--mock` | Nur Integrationstest; zusätzlich Prozessfreigabe `DLPXRECHNUNG_ALLOW_MOCK=1` erforderlich |
| `--mock-exitcode N` | Nur mit `--mock`: 0 (Standard), 2, 3, 4, 5; bei simuliertem Fehler kein Schreibzugriff auf Ziel-XML |
| `--` | Ende der Optionen |

Die Build-Kennung (`DlpXRechnung VERSION [net48]` bzw. `[net11.0]` plus Bibliotheksversion) muss aus dem tatsächlichen Build-Zielframework stammen und in Hilfe, Versionsanzeige, normaler Konsolenausgabe, Fehlern und optionalen UTF-8-Logs sichtbar sein. Nicht das installierte Laufzeitframework mit dem kompilierten Zielframework verwechseln. `--quiet` bleibt ohne Erfolgsausgabe. Lizenzbefehle sind eigenständige Modi ohne Rechnungsdateien.

Nur übliche Bindestrichoptionen. **Kein `/?`, `/xml`, `/DEBUG` oder sonstiger Slash-Alias** in der EXE. Absolute Linux-Pfade dürfen nicht als Optionen fehlinterpretiert werden. Der separate `/DEBUG`-Schalter der DeLaPro-BAT bleibt davon unberührt.

Exitcodes gemäß aktuellem `Cli.cs`: 0 = Erfolg; 2 = Kommandozeilenfehler; 3 = Daten-, XML- oder ExportSettings-Fehler; 4 = Datei-/I/O-Fehler; 5 = sonstiger Generatorfehler. Keine Änderung dieser Zuordnung ohne Prüfung der Aufrufer und Tests. Die ältere Idee eines allgemeinen Exitcodes 1 ist nicht Bestandteil des aktuellen Vertrags. Bei der vorgesehenen DeLaPro-Anbindung das Ergebnis von `SwapRunEXE()` und das Vorhandensein/die Größe der XML prüfen; die tatsächliche Auswertung der numerischen Exitcodes ist anhand des aktuellen xHarbour-Aufrufers zu verifizieren. Textausgaben sind keine maschinenlesbare Rückantwort an DeLaPro.

**Mock-Ausnahme für DelaproAutomate (22.12.2026):** Dieselbe EXE/DLL; nur explizites `--mock` zusammen mit der exakt auf `1` gesetzten Prozessvariable erlaubt den Testmodus. Kein CII-Generator, keine fachliche Validierung. Sichere Transfer-/ExportSettings-/Strukturprüfung zuerst, reale Eingabefehler vor Simulation. Erfolg schreibt atomar die rechnungsdatenfreie XML `DlpXRechnungMock`, bei simuliertem Fehler bestehendes Ziel erhalten. Deutliche Mock-Warnung auch bei `--quiet` auf stderr und Kennung im optionalen Log. Keine produktive Verwendung, keine dauerhafte systemweite Freigabe. Schnittstelle und Aufruferpflichten siehe [TransferFormat.md](docs/TransferFormat.md#mock-modus-für-delaproautomate-ausschließlich-integrationstests). Normale Konvertierung, Validatoren und Release-Gates nicht abschwächen; Mock-XMLs niemals in das Rechnungsmanifest übernehmen.

## 5. Zeichensätze, Logging und Datensicherheit

- Source, neue Dokumentation, stdout/stderr, Rechnungs-XML und eigenständiges Log: UTF-8. Log ohne BOM. Eingabe-XML nach tatsächlicher XML-Encoding-Deklaration lesen (mindestens Windows-1252 und UTF-8). Windows-1252 ist Altkompatibilität, kein Zielzeichensatz für neue Dateien.
- Textdateien im Repository grundsätzlich mit LF (`\n`) speichern, unabhängig von Windows/Linux und `core.autocrlf`. `.gitattributes` ist verbindlich (`* text=auto eol=lf`); Binärdateien nicht konvertieren. `Tests/sample.transfer.xml` und `Tests/AVX_Transfer_2_0_Beispiel.xml` als Windows-1252-/CRLF-Testfixtures und `Tests/AttachmentFixtures/*` als bytegenaue Anhangsfixtures erhalten (`-text !eol`); weitere fachlich notwendige Ausnahmen ausdrücklich festlegen. Keine globale Git-Konfiguration ändern und keine pauschale Neuformatierung oder Renormalisierung ohne gesonderten Anlass.
- `PrnDrv.LOG` / `PRNDRV.LOG` niemals durch den Konverter verändern. Diese Datei gehört DeLaPro bzw. den externen Skripten. Ohne `--debug` oder `--log-file` kein neues Log anlegen. Fehler nach stderr, technischer Status ins optionale Log; keine vollständigen Rechnungen, Patienten-, Kunden-, Bankdaten, Zugangsdaten oder unbereinigte sensible Ausnahmeinhalte loggen.
- DTD und externe Entitäten unterbinden. Eingabe, Ausgabe und Log dürfen nicht dieselbe Datei sein. XML zunächst temporär im Zielverzeichnis erzeugen und prüfen; vorhandene Zieldatei bei Fehler nicht zerstören. Keine scheinbar erfolgreichen leeren/teilweisen Ausgabedateien.
- Ausschließlich synthetische Testdaten im öffentlichen Repository und in CI-Artefakten. Freitexte können personenbezogene Informationen enthalten, auch wenn `Patient` nicht separat exportiert wird.

## 6. Schnittstelle zu DeLaPro / AVX_MAIN

Vertrag: ausschließlich `DelaproInvoiceTransfer version="2.0"`, siehe `docs/TransferFormat.md`, `Tests/sample.transfer.xml` und `Tests/AVX_Transfer_2_0_Beispiel.xml`. Maßgeblich sind die vom Projektverantwortlichen am 25.12.2026 gelieferte BTV-Transfer-2.0-Spezifikation und der Auftrag zu Belegkommentaren. Keine Migration oder Fallbacks zu 1.0. Die frühere AVX-Fassung vom 22.12.2026 ist historische Referenz. Proprietärer Source gehört nicht in das öffentliche Repository.

Abschnitte: `ExportSettings`, `Head`, `Seller`, `Buyer`, `Payment`, `Totals`, `Taxes`, `Lines`, `Patient`, `Meta`, optional `Attachments`. Datumswerte `yyyy-MM-dd`, Dezimalzahlen mit Punkt, kulturunabhängig verarbeiten. `ERFormat`, `ERProfil`, `ERVersion`, `ERRegel` sind vorhandene Kundeneinstellungen in DeLaPro. Die Version ist dort eine freie Texteingabe. Keine Änderung an Kundendatenbank, PRG oder Schnittstelle allein wegen eines internen Bibliothekswechsels.

### Unterstützte ExportSettings im Source-Kandidaten 1.0.2

| Format | Profil | Version | Regelwerk |
|---|---|---|---|
| ZUGFERD | AUTO (= EN16931), EN16931, EXTENDED | AUTO (= 2.3), 2.0, 2.3 | AUTO (= EN16931), EN16931 |
| ZUGFERD | XRECHNUNG | AUTO (= 2.3), 2.3 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |
| XRECHNUNG | AUTO (= XRECHNUNG), XRECHNUNG | AUTO (= 3.0), 3.0 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |
| XRECHNUNG | EXTENSION | AUTO (= 3.0), 3.0 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |

Zuordnung Computerhof: EN16931 = `Profile.Comfort`, EXTENDED = `Profile.Extended`, XRECHNUNG = `Profile.XRechnung`. Writer-Versionen `Version20`/`Version23`. XRechnung wird als CII erzeugt, nicht als UBL. ZUGFeRD 1.0 bewusst ausgeschlossen. Keine garantierte exakte Unterversion (etwa 2.3.3 oder 3.0.2), keine 2.4+ oder PEPPOL-Unterstützung behaupten, solange nicht tatsächlich implementiert und nachgewiesen. Nicht unterstützte Optionen verständlich ablehnen, niemals still auf eine andere Version ausweichen. AUTO nur auf bewusst freigegebene Standards abbilden.

Regelwerk bedeutet derzeit lokale Plausibilitäts-/Pflichtfeldprüfung plus profilbezogene Writer-Ausgabe, **nicht** vollständige XSD-/Schematron-Konformität zur Laufzeit. XRechnung-Pflichtfelder auch bei gewähltem EN16931-Regelwerk nicht reduzieren. Versionsfamilie, konkrete Release-Version, XML-Profil und verwendetes Validator-Regelwerk sind getrennte Sachverhalte. Bei Erweiterungen zuerst tatsächliche Writer-API, Standards und offizielle Tests prüfen.

### Fachliche Grundsätze

- DeLaPro ist maßgeblich für die gedruckten Rechnungsbeträge. Die EXE darf Preise, Steuer, Skonto oder Endbeträge nicht eigenmächtig korrigieren oder künstliche Ausgleichspositionen erfinden. Positions-, Steuer- und Kopfwerte prüfen; erzeugte XML erneut lesen und wesentliche Beträge/Belegart/Profil/Positionen vergleichen.
- BEL-/BEB-Positionen, Preisarten, Textzeilen, Material-/Leistungsanteile und Steuerlogik nach tatsächlicher AVX-/AVD-Implementierung abbilden. Interne Auftragsnummer nicht als Käuferbestellnummer erfinden. `Patient` und interne `Meta`-Felder nicht als zusätzliche Rechnungsdaten übernehmen. Ausnahme: ausdrücklich freigegebene `Meta/InvoiceComments/Comment` als XML-Kommentare vor dem CII-Wurzelelement. Nur bei explizitem TransferAttachment=ORIGINAL werden sie als Teil der unveränderten Quelldatei mitgegeben; nicht bei NONE oder SANITIZED.
- Fehlende Pflichtdaten oder nicht eindeutig bestimmbare fachliche Sachverhalte mit verständlichem Fehler melden, statt Platzhalter, Referenzen, Steuerkategorien, Bankdaten oder Bemessungsgrundlagen zu erfinden.
- Optionale Schnittstellenerweiterungen dokumentieren, testen und zwischen beiden Projekten abstimmen. 2.0 ersetzt bewusst 1.0. Weiter vorbereitete optionale Felder: `Head.BuyerOrderNo/BuyerOrderDate`, `Payment.SkontoBasisLeis/SkontoBasisMat`, `Line.UnitCode`.
- Aktuelle AVX-Ausgabe: `Payment.PaymentTerms` als Freitext für BT-20 (ergänzt, ersetzt nicht die bisherige numerische Skontologik), `Taxes.TaxCategory/TaxExemptionReason` und `Line.IsDocumentAllowance` (true/false; fehlend = bisheriges Positionsverhalten). Auftragssteuer in `Line.VatRate`. Dokumentennachlässe BG-20 aus ausdrücklich markierten Rabattzeilen mit Menge -1, nichtnegativem Einzelpreis und nichtpositivem GPreis bilden; keine Bemessungsgrundlage oder Prozentsätze aus Freitext erfinden. Positive Nachlasspositionen, abweichende Steuer oder widersprüchliche Beträge ablehnen. Details in `docs/TransferFormat.md`. Die echte DeLaPro-Rechnungsdatei und der aktuelle AVD-Aufruf bleiben vor Freigabe zu prüfen.

- Transfer 2.0: alle Verkäuferkennungen und Bankkonten mit zugehörigen Schemata, Kontonamen und BICs vollständig abbilden. Explizite Zahlungsarten 10/30/58; keine SEPA- oder E-Mail-Fallbacks. BT-25/26 nur ausdrücklich, 384 mit abweichender Referenz, 381 auch ohne. CII-Postprocessing und Kontroll-Lesen dürfen keine gelieferten zulässigen Daten zur Profilerfüllung weglassen. SANITIZED nur explizite rekursive Positivliste; ORIGINAL bytegleich. Belegkommentare nur bei freigegebenen Texten, keine in Mock oder SANITIZED.

## 7. Source- und Build-Struktur

| Datei/Verzeichnis | Zuständigkeit |
|---|---|
| `src/Program.cs` | Einstieg, Encoding, Lizenzressourcen (kein eigener Assembly-Resolver) |
| `src/Cli.cs` | Argumente, Exitcodes, Dateiverarbeitung, UTF-8-Log |
| `src/Transfer.cs` | Sicherer XML-Parser, ExportSettings, Werte und Eingabeprüfung |
| `src/InvoiceBuilder.cs` | Fachliche AVX-zu-Computerhof-Zuordnung |
| `src/ComputerhofGenerator.cs` | `IInvoiceGenerator`, aktive Implementierung, CII-Ausgabe und Kontroll-Lesen |
| `src/CiiTransferData.cs` | Transfer-2.0-Stammdaten, Zahlungsgruppen, Ursprungsreferenzen und Belegkommentare an der CII-Generatorgrenze mit Kontroll-Lesen |
| `src/CiiAttachmentProcessor.cs` | Generatorunabhängiges CII-Postprocessing: BG-24, BT-24, SHA-256 und Kontrolle der unveränderten restlichen Rechnung vor atomarer Veröffentlichung |
| `src/DlpXRechnung.csproj` | Multi-Targeting, normale Projekt-/Assembly-Referenzen, Lizenzeinbettung |
| `Build.ps1` / `build/Prepare-Vendor.ps1` | Build, Bezug des festgelegten Upstream-Commits, Lizenzsammlung, Tests |
| `build/Computerhof.version` | Maßgeblicher Computerhof-Commit |
| `build/Merge-Net48.ps1` / `build/ILRepack.version` | NET48-Assembly-Merge, gepinntes Build-Werkzeug und verpflichtende PE-Metadatenprüfung |
| `build/Validators.json` | PS-E-Rechnung-Commit und Validator-Tags |
| `Tests/` | Synthetische Fixture, native PowerShell-CLI-/XML-Tests, Plattformvergleich und Validierung |
| `build/Write-JobSummary.ps1` | Markdown-Job-Zusammenfassung und dynamische Artefaktbäume |
| `.github/workflows/ci.yml` | Build, Tests, Vergleich, Validierung, Kompatibilitätslauf, Release |
| `.github/workflows/codeql.yml` / `.github/dependabot.yml` | Sicherheitsanalyse / Updates |
| `Export-RepositorySnapshot.ps1` | Manueller lokaler Export des Arbeitsstands für Chat-Wechsel (PowerShell 7.4+, kein CI-/Release-Schritt); ZIP-Name mit 12-stelligem HEAD und ggf. `-dirty` |
| `docs/TransferFormat.md` / `docs/Pruefstatus.md` | Schnittstellenreferenz / laufender Prüfstatus |

Die Generatorgrenze erlaubt einen späteren Balsoft-Adapter. Der derzeitige fachliche Mapper ist Computerhof-spezifisch; kein vollständig neutrales Rechnungsdatenmodell behaupten. Keine unnötige Abstraktion oder Migration ohne konkreten Bedarf.

### Bibliotheken und Lizenz

- Computerhof: https://github.com/Computerhof/ZUGFeRD-csharp-maintained (19.0.0, Upgrade-Kandidat, gepinnter Commit `500daee147956a07c258d5f81bf6912081fd0705`). Der Build prüft zusätzlich die Zuordnung zum Release-Tag `v19.0.0`; gebaut wird ausschließlich der feste Commit. Kompatibilität, tatsächliche Upstream-Lizenz-/NOTICE-Dateien und transitive Abhängigkeiten vor Freigabe prüfen; kein Rückfall auf 18.3.0 und keine Abschwächung der Pflichtprüfungen. Bezug aus Source beim Build; kein GitHub-Packages-Token erforderlich. Upstream-Projektdatei lokal für den XML-Build vorbereiten, nicht den gesamten Fremdsource einchecken. NET11 verwendet derzeit die NET8-Upstream-Assembly.
- Historische Basis: https://github.com/stephanstapel/ZUGFeRD-csharp; nicht als zusätzliche Abhängigkeit verwenden.
- Mögliche spätere Alternative: https://github.com/balsoft-gmbh/Balsoft.Hive.EInvoice. Computerhof und Balsoft waren bei der bisherigen Untersuchung Apache-2.0-lizenziert. Bei einem Wechsel den tatsächlich verwendeten Stand, Zielframeworks, API, Transitivlizenzen und Standard-/Versionsunterstützung neu überprüfen. Keine stillschweigende Migration.
- `LICENSE`, `NOTICE`, `THIRD-PARTY-NOTICES.txt` und fremde Lizenz-/NOTICE-Texte bei Distribution erhalten. Die drei vollständigen Build-Dateien sind als Ressourcen einzubetten; `--licenses` zeigt dieselben Texte an, `--export-licenses [PATH]` stellt die drei Originaldateien ohne Umkodierung und ohne Überschreiben vorhandener Dateien wieder her. Kein Build mit unvollständigem Fremdhinweis-Fallback. `Build.ps1` erzeugt die Fremdhinweise in `build/GeneratedNotices.txt`. Die tatsächlichen Lizenzpflichten aller Abhängigkeiten vor Auslieferung separat prüfen. Änderungen an Fremddateien kennzeichnen. Standardunterlagen und Beispiele können abweichende Rechte haben; nicht ungeprüft veröffentlichen. Keine Syncfusion-Distribution über dieses Projekt. Copyright-Inhaber im NOTICE vor endgültiger Freigabe bestätigen.
- Pins zentral pflegen; keine unkontrollierten `main`-Abhängigkeiten. Aktualisierungen bewusst testen, keine erfundenen Commit-Hashes, Versions- oder Lizenzangaben. Nach erstem erfolgreichem Restore NuGet-Lockfile und transitive Abhängigkeiten prüfen.

## 8. CI, Validierung und Releases

- **Verbindliche Testvorgabe:** Tests und Build-Hilfsskripte nativ in PowerShell 7 schreiben, plattformübergreifend und ohne Python oder zusätzliche PowerShell-Module als Voraussetzung. Die bisherige Python-Testimplementierung wurde ersetzt. Offizielle Validierung mit PS-E-Rechnung bleibt vorerst Windows-spezifisch.
- Für eigene Workflows am Job-Ende nach Möglichkeit auch bei Fehlern lesbare Markdown-Zusammenfassungen über `GITHUB_STEP_SUMMARY` schreiben. Kategorien aus `docs/Workflows.md` verwenden, zur Artefakt-Erklärung verlinken; vorhandene Artefakte mit tatsächlichen Dateinamen als aufklappbare Bäume, Validatorergebnisse und Status aus den realen Job-/Step-Ergebnissen ausgeben. Zusammenfassungen sind reine Anzeige; keine fehlgeschlagenen Pflichtprüfungen dadurch als erfolgreich darstellen. Von GitHub verwaltete Workflows (Dependabot) nicht künstlich umbauen. Jede eigene Summary nennt den vollständigen Ereignis-Commit, Repository, Run-ID, Versuch und Lauf-Link; bei Checkout-Jobs zusätzlich den tatsächlich ermittelten Git-HEAD. Fehlende Zuordnung ausdrücklich kennzeichnen; CodeQL und CI nur bei übereinstimmendem Checkout-Commit demselben Source-Stand zuordnen. Validator-`summary.json` enthält die Laufidentität; kopierte Ergebnisse allein sind kein verifizierter Commit-Nachweis.

Entwicklung: Git, .NET SDK 11, PowerShell 7 (`pwsh`, 7.0 oder neuer); NET48-Build unter Windows mit Developer Pack. Diese Werkzeuge sind keine Client-Voraussetzungen außer dem bereits vorhandenen NET48-Laufzeitframework.

```powershell
pwsh -File ./Build.ps1 -Framework net48
pwsh -File ./Build.ps1 -Framework net11.0
```

- Windows Server 2022: NET48-Build mit ILRepack; CLI- und XML-Tests der gemergten EXE; Einzel-EXE-Test in leerem Verzeichnis ohne zusätzliche DLLs/Config. Linux (Ubuntu 24.04): NET11-Build **und tatsächliche Ausführung** derselben fachlichen Tests; nicht nur Kompilierbarkeit.
- `Tests/SmokeTest.ps1`: positive und negative Tests, u.a. Hilfe, Optionen, UTF-8/CP1252, absolute Pfade, Profile, Belegarten, Steuer, Skonto, Rundung, ungültige Daten/XML, nicht unterstützte Versionen, Exitcodes und Erhaltung des Ziels bei Fehler. Tests bei funktionalen Änderungen ergänzen. Keine Tests überspringen, um ein Release grün zu bekommen.
- XML-Ergebnisse beider Plattformen als Artefakte an Windows weiterreichen und mit `Tests/CompareResults.ps1` semantisch vergleichen. Abweichungen fachlich untersuchen; bloßes Formatieren ist kein Fehler. `Tests/TestCompareResults.ps1` prüft den XML-Vergleich selbst (positive und negative Fälle).
- Offizielle XML-Validierung durch das separate Repository [Delapro/PS-E-Rechnung](https://github.com/Delapro/PS-E-Rechnung) wiederverwenden. Vorläufig **nur Windows** für diesen Validierungsjob; keine Linux-Portierung von PS-E-Rechnung als Voraussetzung. Java 21, Mustang für ZUGFeRD-XML, KoSIT für XRechnung-XML. `Tests/Validate.ps1` nutzt explizit den erwarteten Validator. Positive Fälle erfordern `IsValid=true`; ausdrücklich im Testmanifest markierte KoSIT-Negativfälle erfordern eine tatsächliche Ablehnung mit der erwarteten Fehlerregel (BR-CL-24 bzw. BR-DEX-01), niemals bloß eine Ausnahme. Kein PDF-Validator in diesem Projekt. Fehlende/unvollständige Prüfergebnisse müssen als Fehler gelten.
- Baseline-Pins in `build/Validators.json`: PS-E-Rechnung `8ae17adbcd5205d53d0dbc5c6233ba5282de4855`; Mustang `core-2.27.0`; KoSIT `v1.6.3`; Konfiguration `v2026-08-31`. Aktuelle Datei ist maßgeblich, nicht diese historischen Werte. Passendes Regelwerk je erzeugter Versionsfamilie überprüfen.
- CI für Änderungen und Pull Requests; wöchentlicher zusätzlicher Kompatibilitätstest mit aktuellen Validator-Releases, ohne Veröffentlichung. Regulärer Build/Release verwendet die festgelegten Versionen. CI-/Release-Actions auf verifizierten Commit-SHAs halten, Dependabot und separaten CodeQL-Scan pflegen. Nicht behaupten, dass CodeQL bereits verpflichtendes Release-Gate ist (in der Baseline nicht der Fall).
- Das CI-Distributionsartefakt `net48-dist` und der generierte `dist/`-Ordner enthalten nur die einzelne NET48-EXE. Beide Zielframeworks auf richtige Build-Kennung und Lizenzanzeige/-export prüfen; im CI die exportierten Dateien bytegenau gegen die beim Build verwendeten Lizenzdateien vergleichen. Der Release-Job stellt die drei separaten Lizenzdateien aus genau der getesteten EXE wieder her, bevor das vollständige ZIP erstellt wird; ein Fehler dabei blockiert die Veröffentlichung.
- Release nur bei bewusst gesetztem Versions-Tag `vMAJOR.MINOR.PATCH` und erfolgreichen Build-/Test-/Validierungsjobs. Die bereits getestete NET48-EXE veröffentlichen, nicht erneut bauen. Artefakte: `DlpXRechnung.exe`, `DlpXRechnung-net48.zip` inklusive Lizenzhinweise, `SHA256SUMS.txt`, `ValidationReports.zip`. NET11 vorerst kein Produktiv-Release. Vor erstem Release zusätzlich fachliche Abnahme mit DeLaPro und Prüfung der Lizenzhinweise.
- Minimale Workflow-Berechtigungen; `contents: write` nur für den Release-Job. Keine secrets oder unnötigen Berechtigungen für reguläre Builds. Fehlgeschlagene Checks nicht durch `continue-on-error` oder gelockerte fachliche Assertions kaschieren. Nur reine Anzeige-/Summary-Schritte dürfen nicht blockierend sein; niemals Build-, Test-, Validierungs-, Upload- oder Release-Schritte.

## 9. Bekannte offene Fachthemen / Integrationsgrenzen

Diese Punkte sind keine automatisch beauftragten Änderungen. Bei Bearbeitung zuerst aktuellen AVX-/AVD-Source und vorhandene Daten prüfen.

1. BTV-Stammdatenanbindung laut Transfer-2.0-Spezifikation durch aktuelle AVX-Exporte und Druckbelege praktisch bestätigen. Rechnungsnummer, Rechnungsdatum und historischer Liefertermin fachlich bestätigen.
2. Kopfsteuer gemäß AVD-Auftragssteuersatz; gemischte Positionssteuersätze nicht ungeprüft abbilden. Einheit C62 ist eine bisherige Annahme. Rundung, Preisarten, Textzeilen und Vorzeichen gegen Druckbelege testen.
3. Unterschiedliches Material-/Leistungsskonto: Skontobasen fehlen in der aktuellen AVX-Ausgabe. Nicht aus `PriceType` ableiten. Optionale Bruttobasen sind vorbereitet; tatsächliche Berechnung abgleichen.
4. Gutschriften/Storno (381/384): 384 benötigt ausdrücklich abweichende Ursprungsreferenz, 381 auch ohne möglich. Eigene Stornorechnungsnummer und Vorzeichen fachlich klären; nicht automatisch umkehren.
5. 0 % Umsatzsteuer ist nicht automatisch eine bestimmte Steuerkategorie. Aktuell S/Z/E, bei E expliziter Befreiungsgrund. Reverse Charge und andere Kategorien nicht ohne Nachweis hinzufügen. Lastschrift, Gläubiger-ID, Mandat, Vorauszahlungen und sonstige Zahlungsabzüge sind nicht vollständig abgedeckt; Zahlungsarten 10/30/58 werden explizit geliefert, keine implizite SEPA-Annahme.
6. XRechnung: Käuferreferenz BT-10, elektronische Adressen, Verkäuferkontakt, Geschäftsprozesskennung. Leitweg-ID-Pflicht aus DeLaPro nicht mit einer pauschalen Pflicht für alle Rechnungen verwechseln; Mehrfach-E-Mail-Adressen fachlich klären.
7. Mehrere gemeinsam gedruckte Teilaufträge: AVX erfasst derzeit nur einen Teilauftrag; vorhandener DeLaPro-Patch lehnt diese Konstellation im E-Rechnungsmodus ab. Keine unvollständige XML erzeugen. Separate XML-Archivierung und Zusatzexporte sind DeLaPro-Themen.
8. `EMBDXREC.PS1` setzt fest `ZugferdVersion::FacturX`; die gewählte Standardversion wird nicht übergeben. XML-Writer-Unterstützung ist deshalb keine Garantie für das fertige Hybrid-PDF. Syncfusion-Metadaten, Profil, Dateiname und PDF/A-Konformität separat in DeLaPro prüfen. Keine Lösung durch Übernahme der PDF-Funktion in diese EXE.

## 10. Arbeitsregeln für künftige Änderungen

Kleine, gezielte Änderungen im Stil des bestehenden Codes. Erst vergleichbare Implementierungen lesen und wiederverwenden; keine unnötigen Refactorings, Formatierungsänderungen, neuen Abhängigkeiten oder fachlichen Annahmen. Bestehende Verträge und Fehlerbehandlung respektieren. Bei neuen Standards Bibliotheks-API und Spezifikation für den konkreten Stand prüfen. Testfälle aus dem gemeldeten Fehler ableiten; Korrektur nicht durch Abschwächen der Tests erzwingen.

Falls ausdrücklich auch DeLaPro/xHarbour bearbeitet werden soll, gelten zusätzlich die mitgelieferten DeLaPro-Programmierstilvorgaben (ursprünglich `_DLPSource-PROMPT-Programmierstil(20261220-073045).md`): aktueller Source vor historischer Dokumentation; bei Sonderlogik zusätzlich `PROT.DOC` konsultieren, sofern vorhanden; GEN/FORM/MRK/SEEK-Framework verwenden; vor `GEN_Open()` mit `GEN_IsOpen()` prüfen und Öffnungserfolg kontrollieren; nur selbst geöffnete Dateien schließen; DB-Zugriffe aliasiert; Dialoge über `FORM_Requester()` usw.; STATIC und Modulgrenzen respektieren; keine globalen Umgehungen; reguläres Funktionsende mit RETURN bevorzugen; minimal-invasive, stilechte Patches ohne vorsorgliche Modernisierung. Fehlende Feldnamen/INI-Bedeutung zuerst im tatsächlichen Source recherchieren, erst bei verbleibender fachlicher Unklarheit gezielt nachfragen.

**Git-Befehle zur lokalen Übernahme durch den Projektverantwortlichen:** Einen gemeinsamen PowerShell-Codeblock bereitstellen. Als erste Zeile stets den Kommentar `# Repository aktualisieren` verwenden, damit ein noch unbestätigter Kommentar aus dem vorherigen Einfügevorgang keinen Befehl auskommentiert. Danach explizit `Set-Location` zum vom Benutzer angegebenen lokalen Repository setzen, gefolgt von `git add` mit den konkret betroffenen Dateien, `git commit -m` mit aussagekräftigem englischem Betreff und `git push`. Als letzte Zeile stets den Kommentar `# Push erfolgreich?` ergänzen, damit der Push beim Einfügen nicht auf eine abschließende Eingabe wartet. Keine routinemäßigen `git status --short`, `git diff --stat` oder `git diff` als zusätzlichen manuellen Schritt verlangen; eigene fachliche und technische Prüfungen bleiben Pflicht. Konkrete absolute lokale Pfade nur in den für den Benutzer bestimmten Befehlen verwenden, nicht in der Repository-Dokumentation.

Nach jeder relevanten Änderung:

1. Betroffene Schnittstellen, Tests und Dokumentation synchron halten.
2. Verfügbare Tests tatsächlich ausführen; ausgeführte, bestandene, fehlgeschlagene und nicht ausführbare Tests klar unterscheiden. CI-Log/Commit/Version festhalten, falls verfügbar.
3. `docs/Pruefstatus.md` mit Datum, Bezugs-Commit, Ergebnissen, offenen Problemen und dem nächsten konkreten Schritt aktualisieren; `CHANGELOG.md` bei funktionalen Änderungen ergänzen. Diese Datei nur bei dauerhaften Entscheidungen oder wesentlichen Projektgrenzen ändern.
4. Im Übergabebericht geänderte Dateien, Gründe, Einschränkungen und nicht verifizierte Annahmen nennen. Keine produktive Freigabe aus einem syntaktisch gültigen Workflow oder einem einzelnen grünen Smoke-Test ableiten.

## 11. Übergabestand (21.12.2026)

- Maßgebliche gelieferte Basis: `DlpXRechnung_GitHub_Ready_1.0.2.zip` (Source-Kandidat, ersetzt NET48-XML-only-Entwurf und älteren PDF-Entwurf). Der Projektverantwortliche hat den ersten Push nach GitHub als erfolgreich gemeldet. Der tatsächliche Remote-Commit, Status der laufenden Actions und eine etwaige spätere Änderung wurden beim Erstellen dieser Datei **nicht** unabhängig verifiziert.
- In der bisherigen Erstellungsumgebung geprüft: ZIP-Integrität, Parsing der Projekt-/XML-/JSON-/YAML-Dateien, Python-Syntax, Test des XML-Vergleichers sowie bytegenauer Abgleich der fachlichen AVX-Zuordnung mit der vorherigen XML-only-Fassung. Diese Prüfungen sind keine C#-Build- oder Konformitätsnachweise.
- Der Projektverantwortliche meldet den erfolgreichen CI-Lauf [50791306201](https://github.com/Delapro/DlpXRechnung/actions/runs/50791306201) für die bisherige Python-Testfassung mit vier Artefakten. Dies ist der bisherige erfolgreiche Referenzstand, nicht der Nachweis für die neue PowerShell-Testfassung. Aktueller und detaillierter Prüfstatus: `docs/Pruefstatus.md`.
- Nächster sinnvoller Schritt: regulären CI-Lauf nach der ILRepack-Integration auf beiden Plattformen prüfen. Diagnose 50813357103: 11/11 XMLs bytegleich, 11/11 gültig laut den vorliegenden Artefakten; dies bestätigt den Diagnosebuild, nicht den neuen regulären Build. Danach tatsächliche DeLaPro-Rechnungsfälle und separat erzeugte Hybrid-PDFs fachlich abnehmen, die Chrome-Warnung unabhängig prüfen, Lizenz-/NOTICE-, Lockfile- und Signierpunkte klären; erst dann Release-Tag/Freigabe.
- Weiterführende private Referenzen, nur wenn für DeLaPro-Änderungen nötig: `_DLPSource(20261220-073046).ZIP`, `_DLPSource-FORMREP(9).zip`, `DeLaPro_XRechnung_ZUGFeRD_Patch(1).zip`, `DeLaPro_ERechnung_Aenderungen.zip`, `DeLaPro_ERechnung_Source_20261220.zip` und `README_Integration.txt`. Bei späteren Arbeiten aktuelle Dateien vom Projektverantwortlichen beziehen, falls sie nicht verfügbar sind. Der frühere Chat ist keine notwendige Voraussetzung.

**Bei einem neuen Chat:** Diese Datei und den aktuellen Repository-Stand als Arbeitsgrundlage verwenden. Zunächst den neuesten tatsächlichen Prüfstatus ermitteln; die hier dokumentierten Architekturgrenzen und Benutzervorgaben respektieren. Keine bereits entschiedenen Grundlagen erneut zur Diskussion stellen, sofern neue technische Erkenntnisse keine Änderung erfordern.


### NET48-Verpackung und Release-Signierung

- CodeSigning ausschließlich beim tatsächlichen Release, nicht bei normalen CI-/Diagnose-Läufen. Signierverfahren und Schlüsselverwaltung sind noch festzulegen; nach Signierung Signatur und Funktion prüfen, dann SHA256-Prüfsummen der endgültigen Dateien erzeugen. Kein Zugriff auf Signierschlüssel in Test-Workflows.
- ILRepack ist nach erfolgreichem Diagnose-Lauf [50813357103](https://github.com/Delapro/DlpXRechnung/actions/runs/50813357103) und ausdrücklicher Entscheidung des Projektverantwortlichen das reguläre NET48-Verpackungsverfahren. `Build.ps1` ruft `build/Merge-Net48.ps1` auf; Merge, PE-Prüfung und Einzel-EXE-Tests sind Pflicht im regulären CI-Build. Keine Rückfalloption auf den entfernten DLL-Resolver. Der temporäre Diagnoseworkflow und dessen Vergleichsbuild sind entfernt. NET11 verwendet weiterhin normale Referenzen. Bibliotheken bleiben separat gepinnt; keine dauerhafte Sourcekopie oder unnötiger Fork. Der ILRepack-Pin gilt nur für das Build-Werkzeug. Die drei Lizenzressourcen bleiben erhalten. Sicherheitswarnungen unabhängig prüfen, nicht umgehen; ein erfolgreicher Funktionsvergleich ist kein Sicherheitsnachweis.

### CII-Anhänge und XRechnung Extension

Direktes Format XRECHNUNG unterstützt optional mehrere BG-24-Anhänge. Nur explizites Profil EXTENSION (Version 3.0 oder AUTO) erlaubt zusätzlich application/xml; kein automatischer Profilwechsel und keine Anhangserweiterung der ZUGFeRD-Hybridprofile. Eingabevertrag und erlaubte MIME-Codes siehe [TransferFormat.md](docs/TransferFormat.md#6-eingebettete-dateianhänge-und-xrechnung-extension). Anhänge ausschließlich über relative `FilePath`-Angaben (Trennzeichen `/`, bezogen auf das Transferverzeichnis), keine absoluten Pfade, URLs, `..`, Symlinks/Junctions oder Base64-Eingabe. `FileName` optional (Standard: letzter Pfadteil). DlpXRechnung liest und kodiert die Dateien; maximal 64 Anhänge und 16 MiB Dateibytes insgesamt. Nur kontrollierte, lokal bereitgestellte Dateien in einem geschützten Arbeitsverzeichnis verarbeiten; Pfadprüfungen sind keine Sandbox. TransferAttachment fehlt = NONE; ORIGINAL/SANITIZED nur mit Extension. ORIGINAL ist bytegenau und ungefiltert, SANITIZED verwendet eine Positivliste und ist keine Anonymisierung. ORIGINAL darf weitere XML-Anhänge referenzieren; Nutzdaten werden nicht doppelt in die Transferdatei geschrieben. SANITIZED rekonstruiert ausschließlich öffentliche Anhangsreferenzen mit den eingebetteten Dateinamen und setzt TransferAttachment=NONE gegen rekursive Selbsteinbettung. Keine echten personenbezogenen Testdaten. Die Entscheidung zur Weitergabe von Original-, PDF- und Freitextdaten bleibt beim Aufrufer.

Computerhof schreibt zunächst die reguläre XRechnung und führt das bisherige Kontroll-Lesen aus. CiiAttachmentProcessor ergänzt danach die schemaorientierten BG-24-Knoten und bei EXTENSION die exakte BT-24-Kennung, kontrolliert die endgültige XML per SHA-256 und vergleicht den übrigen CII-Baum. Kein Eingriff in die Fremdbibliothek, keine zweite Bibliothek, keine neue CLI-Option. Bei einem Fehler keine Veröffentlichung des temporären Ergebnisses. Ohne Anhänge und Extension keine erneute Serialisierung durch CiiAttachmentProcessor; die Transfer-2.0-Stammdaten werden unabhängig davon durch CiiTransferData ergänzt. Mock prüft den Eingabevertrag, schreibt jedoch weiterhin ausschließlich seine minimale Marker-XML. Neue positive und gezielt negative KoSIT-Tests bleiben verpflichtender Bestandteil der bestehenden CI-Gates; tatsächliche Konformität erst nach bestandener KoSIT-Validierung behaupten.
