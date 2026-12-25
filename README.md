# DlpXRechnung

[![CI](https://github.com/Delapro/DlpXRechnung/actions/workflows/ci.yml/badge.svg)](https://github.com/Delapro/DlpXRechnung/actions/workflows/ci.yml)

CLI-Konverter für ZUGFeRD-/Factur-X- und XRechnungs-XML (CII) aus dem dokumentierten DeLaPro-Transferformat 2.0. Apache-2.0. **Keine PDF-Verarbeitung.**

Stand 1.0.2: CI-Kandidat. Der bisherige CI-Referenzlauf 50791306201 wurde vom Projektverantwortlichen als erfolgreich bestätigt; den aktuellen Stand der Abnahme siehe [Prüfstatus](docs/Pruefstatus.md). Keine fachliche Produktivfreigabe allein aus einem grünen CI-Lauf ableiten.

## 🧭 Projektorientierung

| Dokument | Zweck |
|---|---|
| [AGENTS.md](AGENTS.md) | Verbindliche Projekt- und Entwicklungsvorgaben |
| [💬 Fortsetzungsprompt](docs/Fortsetzungsprompt.md) | Kopiervorlage für einen neuen Chat (nur für Menschen) |
| [⚙️ Workflow-Übersicht](docs/Workflows.md) | Release-Pflichtprüfungen, Sicherheit, Wartung und Diagnose |
| [Prüfstatus](docs/Pruefstatus.md) | Aktueller Stand der technischen Abnahme |
| [Transferformat](docs/TransferFormat.md) | Technischer Vertrag für die Eingabe-XML |

Für einen Chat-Wechsel kann der aktuelle lokale Arbeitsstand einschließlich nicht eingecheckter Änderungen mit `pwsh -File ./Export-RepositorySnapshot.ps1` exportiert werden (PowerShell 7.4+ und Git). Der ZIP-Dateiname enthält die ersten zwölf Zeichen des Git-HEADs und bei lokalen Änderungen den Zusatz `-dirty`. Das ZIP vor Weitergabe auf vertrauliche Inhalte prüfen. Details: [Lokaler Repository-Export](docs/Workflows.md#lokaler-repository-export-für-chat-wechsel).

## Verwendung

```bat
DlpXRechnung.exe
DlpXRechnung.exe --help
DlpXRechnung.exe "Beleg.transfer.xml" "Beleg.xml"
DlpXRechnung.exe "Beleg.transfer.xml" "Beleg.xml" --debug
DlpXRechnung.exe --version
DlpXRechnung.exe --licenses
DlpXRechnung.exe --export-licenses
DlpXRechnung.exe --export-licenses "Lizenztexte"
```

Linux (mit .NET 11): `dotnet DlpXRechnung.dll /tmp/beleg.transfer.xml /tmp/beleg.xml`.

| Option | Bedeutung |
|---|---|
| `--help`, `-h` | Hilfe, auch ohne Argumente, Exitcode 0 |
| `--version` | Programmversion, tatsächlich gebautes Zielframework und Computerhof-Version |
| `--licenses` | Vollständige eingebettete Lizenztexte und Fremdhinweise auf stdout |
| `--export-licenses [PATH]` | LICENSE, NOTICE und THIRD-PARTY-NOTICES.txt bytegenau exportieren (Standard: aktuelles Arbeitsverzeichnis) |
| `--debug` | Technische Start-/Erfolgsmeldungen in DlpXRechnung.log (UTF-8) |
| `--verbose` | Zusätzliche Konsolenausgabe |
| `--quiet` | Keine Erfolgsausgabe, nicht mit debug/verbose kombinieren |
| `--log-file PATH` | Explizite UTF-8-Logdatei, auch ohne debug |
| `--mock` | Integrationstest ohne CII-Erzeugung, nur mit Prozessfreigabe `DLPXRECHNUNG_ALLOW_MOCK=1` |
| `--mock-exitcode N` | Nur mit `--mock`: 0, 2, 3, 4 oder 5 simulieren |
| `--` | Ende der Optionen |

Die erste Zeile der Hilfe, Versionsausgabe, Lizenzbefehle und normalen Konvertierung identifiziert den Build, z. B. `DlpXRechnung 1.0.2 [net48] (Computerhof v19.0.0)` bzw. `DlpXRechnung 1.0.2 [net11.0] (Computerhof v19.0.0)`. Das Zielframework stammt aus den beim Build erzeugten Assembly-Metadaten, nicht aus der installierten CLR-Version. Fehler und alle optionalen Logeinträge enthalten dieselbe Kennung. `--quiet` unterdrückt weiterhin die reguläre stdout-Ausgabe. Die Debug-Startmeldung nennt zusätzlich die CLR-Version.

Die drei Lizenzdateien liegen vollständig in der Anwendung als Ressourcen vor. `--licenses` zeigt ihre Texte ohne Schreibzugriff an. `--export-licenses` erstellt bei Bedarf das Zielverzeichnis und schreibt exakt die beim Build eingebetteten Dateien (keine Umkodierung). Es werden keine vorhandenen Dateien überschrieben; bei einer Kollision oder einem I/O-Fehler gilt Exitcode 4. Beide Befehle funktionieren auch ohne Transfer-XML und ohne separate Lizenzdateien; sie sind eigenständige CLI-Modi. Das offizielle Release-ZIP enthält die Lizenzdateien weiterhin separat.

Ohne Debug oder expliziten Logpfad wird keine Logdatei erstellt. Fehler gehen an stderr; Logeinträge enthalten Status, aber keine Rechnungsdaten. stdout/stderr und Log sind UTF-8. `PrnDrv.LOG` bleibt unberührt. Eingabe-XML wird gemäß Encoding-Deklaration gelesen (UTF-8 und Windows-1252); Ausgabe UTF-8. Veraltete Slash-Schalter einschließlich `/?` werden nicht unterstützt. Beide Positionsparameter bleiben kompatibel mit dem bisherigen DeLaPro-Aufruf. Dateiersetzung erfolgt über eine temporäre Datei im Zielverzeichnis; eine vorhandene Zieldatei bleibt bei Generatorfehlern erhalten. Keine DTD oder externen Entitäten.

Exitcodes: 0 OK, 2 Kommandozeile, 3 Rechnungsdaten/Optionen/XML, 4 Datei-/I/O-Fehler, 5 sonstiger Generatorfehler.

## Mock-Modus für DelaproAutomate

Nur in einer isolierten Testumgebung: `DlpXRechnung.exe "Beleg.transfer.xml" "Beleg.xml" --mock` oder zusätzlich `--mock-exitcode 5`. Voraussetzung ist `DLPXRECHNUNG_ALLOW_MOCK=1` in der Prozessumgebung. Die Variable allein aktiviert keinen Mock. Ohne Freigabe wird der Aufruf mit Exitcode 2 abgelehnt. Die Eingabe wird grundlegend geprüft, aber keine fachliche Rechnung erzeugt. Bei Erfolg entsteht ausschließlich eine UTF-8-Test-XML mit Wurzel `DlpXRechnungMock`; bei simuliertem Fehler bleibt das Ziel unverändert. Warnung auf stderr auch bei `--quiet`, optionales Log wie bisher. Keine produktive Verwendung, keine Einbettung oder Weitergabe der Mock-XML als Rechnung. Details, unterstützte Exitcodes, Prüfumfang und Prozessfreigabe siehe [Mock-Schnittstelle](docs/TransferFormat.md#mock-modus-für-delaproautomate-ausschließlich-integrationstests). Normale Aufrufe und Release-Prüfungen bleiben unverändert.

## Formate

| Format | Profil | Version |
|---|---|---|
| ZUGFERD | AUTO (= EN16931), EN16931, EXTENDED | AUTO (= 2.3), 2.0, 2.3 |
| ZUGFERD | XRECHNUNG | AUTO (= 2.3), 2.3 |
| XRECHNUNG | AUTO (= XRECHNUNG), XRECHNUNG | AUTO (= 3.0), 3.0 |
| XRECHNUNG | EXTENSION | AUTO (= 3.0), 3.0 |

Regelwerk AUTO/EN16931/XRECHNUNG: lokale Plausibilitätsprüfung, keine offizielle Laufzeitvalidierung. PEPPOL und nicht implementierte Versionsangaben werden abgelehnt. Keine Zusage für einzelne Patch-Releases. Details, optionale Felder und Grenzen siehe [Transferformat](docs/TransferFormat.md). Ein synthetisches Beispiel ist [sample.transfer.xml](Tests/sample.transfer.xml) (Windows-1252).

## Dateianhänge und XRechnung Extension

Direkte XRechnung unterstützt optional mehrere BG-24-Dateianhänge (PDF, PNG, JPEG, CSV, XLSX, ODS); ausschließlich bei ausdrücklich gewähltem Profil `EXTENSION` zusätzlich XML. Die Transfer-XML liefert `Attachments/Attachment` mit relativem `FilePath` zum Verzeichnis der Transferdatei, Referenz, MIME-Code sowie optionalem Dateinamen und Beschreibung. Keine absoluten Pfade, URLs oder Base64-Eingabe. DlpXRechnung liest und kodiert die bereitgestellten Dateien; die Quelldatei enthält nur Referenzen. `ExportSettings/TransferAttachment` ist optional: NONE (Standard), ORIGINAL (bytegenau, ungefiltert) oder SANITIZED (reduzierte Kopie, keine Anonymisierung); aktive Modi nur mit Extension. Die bereits von DeLaPro erzeugte PDF kann als Anhang mitgeführt werden, ohne PDF-Verarbeitung in der EXE. Höchstens 64 Anhänge und 16 MiB Dateibytes einschließlich Quelltransfer. Kein automatischer Profilwechsel; bestehende CLI unverändert. Empfängerfähigkeit und Datenschutz vor Weitergabe prüfen. Vollständiger Vertrag und Beispiel: [Transferformat](docs/TransferFormat.md#6-eingebettete-dateianhänge-und-xrechnung-extension). KoSIT-Konformität der Erweiterung ist durch CI zu bestätigen.

## Build

Entwicklungsrechner: Git, .NET SDK 11, PowerShell 7 (`pwsh`, 7.0 oder neuer; keine Python-Installation, keine zusätzlichen PowerShell-Module); für NET48 zusätzlich Windows und .NET Framework 4.8 Developer Pack. Netzwerkzugriff auf GitHub und NuGet.org. Kein GitHub-Packages-Token erforderlich.

```powershell
pwsh -File ./Build.ps1 -Framework net48
pwsh -File ./Build.ps1 -Framework net11.0
```

Der erste Aufruf läuft unter Windows, der zweite unter Linux oder Windows. `-SkipTests` ist nur für lokale Diagnose vorgesehen. Für NET48 wird ausschließlich `dist/DlpXRechnung.exe` mit eingebetteten Lizenzhinweisen erzeugt (alte, vom Build erzeugte separate Lizenzdateien unter `dist/` werden entfernt); für NET11 der normale framework-dependent Build unter `src/bin/Release/net11.0`. Auf dem NET48-Client muss .NET Framework 4.8 oder 4.8.1 bereits vorhanden sein. Für NET48 führt das beim Build temporär installierte, gepinnte ILRepack (`build/ILRepack.version`, derzeit 2.0.48) die normal kompilierten Copy-local-Assemblies zusammen. Die PE-Metadaten werden auf verbliebene externe Nicht-Framework-Referenzen, den alten Resolver und die drei Lizenzressourcen geprüft. Ausschließlich die gemergte EXE wird in einem leeren temporären Verzeichnis ohne zusätzliche Dateien getestet und nach Erfolg nach `dist/` übernommen (außer bei ausdrücklich lokal gewähltem `-SkipTests`). Kein eigener DLL-Loader, kein ILRepack auf dem Client. Die NET11-Ausgabe verwendet weiterhin normale DLL-Referenzen. NET11 wird nicht als Client-Release verteilt.

Computerhof 19.0.0 ist der neue Upgrade-Kandidat und wird anhand des vollständigen Commit-Hashes in `build/Computerhof.version` bezogen. Der Build prüft zusätzlich die Übereinstimmung des offiziellen Release-Tags `v19.0.0` mit dem Pin. Die Kompatibilität mit NET48/NET11, ILRepack, den bisherigen Profilen und dem vollständigen Testkatalog ist vor Freigabe nachzuweisen (siehe `docs/Pruefstatus.md`). Nur das XML-Projekt wird gebaut, mit NET48/NET8 als Upstream-Zielen; NET11 konsumiert die NET8-Assembly. Der Build ändert die Upstream-Projektdatei lokal (keine C#-Änderung), deaktiviert die Paketerstellung und sammelt verfügbare Lizenz-/NOTICE-Dateien in `build/GeneratedNotices.txt`. Diese beim Build erzeugte Datei ist für die Kompilierung erforderlich; kein stiller Rückfall auf die unvollständige Quellvorlage. Verwende `Build.ps1` zur Vorbereitung. Kein Fremdsource im Git-Repository. `src/ComputerhofGenerator.cs` bildet die Generatorgrenze für einen späteren Balsoft-Adapter; der fachliche Mapper bleibt vorerst Computerhof-spezifisch.

Die CLI-Tests können ohne erneuten Build ausgeführt werden:

```powershell
pwsh -File ./Tests/SmokeTest.ps1 -Framework net48 -Binary ./dist/DlpXRechnung.exe -Results ./TestResults/net48 -Version 1.0.2
pwsh -File ./Tests/SmokeTest.ps1 -Framework net11.0 -Binary ./src/bin/Release/net11.0/DlpXRechnung.dll -Results ./TestResults/net11.0 -Version 1.0.2
pwsh -File ./Tests/TestCompareResults.ps1
pwsh -File ./Tests/CompareResults.ps1 -Left ./TestResults/net48 -Right ./TestResults/net11.0
```

Die Versionsangabe muss zur getesteten EXE/DLL passen. Für einen exakten Vergleich der generierten Fremdlizenztexte kann `-ExpectedNotices ./build/GeneratedNotices.txt` angegeben werden; `Build.ps1` setzt diesen Parameter immer. Bei einem isolierten Artefakttest ohne diese Build-Datei werden die Exportdateien und ihre Konsolenausgabe geprüft, aber der exakte Vergleich der generierten Fremdhinweise mit der Build-Datei ist dann nicht möglich. Der XML-Vergleich benötigt beide Ergebnisverzeichnisse; sie können auch aus zwei verschiedenen Systemen stammen. Die offiziellen Validatoren laufen weiterhin nur unter Windows.

## CI / Release

Die [Workflow-Übersicht](docs/Workflows.md) beschreibt die Jobs, Auslöser, Abhängigkeiten und Release-Relevanz im Detail.

`.github/workflows/ci.yml`:

1. Windows Server 2022: NET48, ILRepack, PE-Metadatenprüfung, Einzel-EXE-CLI- und XML-Tests.
2. Ubuntu 24.04: NET11, CLI- und XML-Laufzeittests (absolute Linux-Pfade, CP1252, UTF-8).
3. Windows: Vergleich der erzeugten XMLs aus beiden Jobs; Validierung mit PS-E-Rechnung (Java 21, Mustang und KoSIT). Die Prüfungen müssen erfolgreich sein.
4. Release nur für Push eines Tags `vMAJOR.MINOR.PATCH`, erst nach Build und Validierung. Die getestete NET48-EXE wird nicht neu gebaut. Das CI-Artefakt `net48-dist` enthält nur die EXE. Der Release-Job ruft diese EXE mit `--export-licenses release` auf und bricht bei Fehlern ab. Das Release enthält EXE, ZIP mit den aus dieser EXE exportierten Lizenzhinweisen, SHA256SUMS und Validierungsberichte.
5. Wöchentlich zusätzlicher Test mit aktuellen Validator-Releases, ohne Veröffentlichung. Die normale CI verwendet feste Validator-Tags und den PS-E-Rechnung-Commit aus `build/Validators.json`.

6. Job-Zusammenfassungen und abschließende Workflow-Übersicht mit Status, Links, ausklappbaren Artefaktbäumen und Validierungsergebnissen. Sie sind reine Anzeige und keine zusätzliche Release-Prüfung. Siehe [Artefakt-Erklärung](docs/Workflows.md#artefakte).

Die CI-/Release-Actions sind auf vollständige Commit-SHAs der offiziellen Releases festgelegt; Dependabot überwacht diese. CodeQL verwendet den offiziellen v4-Tag. SDK-, Java- und PowerShell-Patchstände werden laufend aktualisiert; für bitgenaue Reproduzierbarkeit wären auch diese festzulegen. NuGet-Transitivreferenzen und tatsächliche Lizenztexte vor Veröffentlichung prüfen; ein verifizierter NuGet-Lockfile ist erst nach dem ersten echten Restore möglich. CodeQL ist als separater Source-Scan vorbereitet. Keine Secrets notwendig; ausschließlich der Release-Job hat `contents: write`.

## Erstes Repository

Leeres Repository `Delapro/DlpXRechnung` erstellen (ohne automatisch erzeugtes README/Lizenz). Inhalt dieses Verzeichnisses inklusive `.github`, `.gitignore` und `.gitattributes` einchecken. Keine echten Rechnungs-, Patienten- oder Kundenstammdaten hinzufügen. Dann z.B.:

```bash
git init -b main
git add .
git commit -m "Initial DlpXRechnung project"
git remote add origin https://github.com/Delapro/DlpXRechnung.git
git push -u origin main
```

Erst nach erfolgreicher CI und fachlicher Abnahme `git tag v1.0.2` und `git push origin v1.0.2`. Ein fehlgeschlagener Test blockiert das Release. In GitHub unter Settings > Actions ggf. Actions erlauben; für `main` Branchschutz und erforderliche CI-Checks aktivieren. Vor Freigabe prüfen, ob der Copyright-Name in NOTICE zur tatsächlichen Rechteinhaberschaft passt.

## Abnahme und Grenzen

Ausschließlich Transferformat 2.0: BTV-Verkäuferstammdaten, Kennungen und Schemas, getrennte elektronische Adressen und Kontakt-E-Mail, explizite Zahlungsart 10/30/58 mit allen Verkäuferkonten, Ursprungsrechnungsreferenz und optionale Belegkommentare. Version 1.0 wird abgelehnt. Die Programmversion bleibt 1.0.2; CLI, Mock-Marker und Profilversionen ändern sich nicht. Siehe [Transferformat](docs/TransferFormat.md) und [synthetisches AVX-Beispiel](Tests/AVX_Transfer_2_0_Beispiel.xml). Vorhandene Steuerkategorien S/Z/E, Skontologik und Dokumentennachlässe bleiben unverändert. Stornofachlogik, weitere Steuerkategorien, abweichende Skontobasen, Lastschrift und Mehrfach-Teilaufträge bleiben Integrationsgrenzen. Die neue Zuordnung ist durch die CI und tatsächliche AVX-Exporte noch zu bestätigen. Die separate PDF-Einbettung per Syncfusion/EMBDXREC bleibt unverändert. Die feste Factur-X-Metadatenversion im bisherigen PS1 muss separat für ältere ZUGFeRD-XML-Versionen geprüft werden. Keine Produktivfreigabe allein aus einem grünen Smoke-Test ableiten.

[LICENSE](LICENSE) · [NOTICE](NOTICE) · [THIRD-PARTY-NOTICES](THIRD-PARTY-NOTICES.txt) · [CHANGELOG](CHANGELOG.md)
