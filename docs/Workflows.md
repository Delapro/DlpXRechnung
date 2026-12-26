# ⚙️ GitHub Actions – Workflow-Übersicht

Stand der Konfiguration: 21.12.2026, Testkatalog ergänzt am 22.12.2026; ILRepack als reguläre NET48-Verpackung; kompakte Job-Zusammenfassungen. Diese Seite erklärt die Aufgaben und Abhängigkeiten, nicht den jeweils aktuellen Erfolg eines Laufs. Aktuelle Ergebnisse: [GitHub Actions](https://github.com/Delapro/DlpXRechnung/actions) und [Prüfstatus](Pruefstatus.md).

## 🧭 Schnellübersicht

| Symbol | Kategorie | Bedeutung |
|---|---|---|
| 🔒 | Release-Pflicht | Erfolgreicher Job ist technisch Voraussetzung für das Release. |
| 📦 | Veröffentlichung | Erstellt ein Release aus bereits geprüften Artefakten. |
| 🛡️ | Sicherheit | Sicherheitsanalyse; derzeit kein technisch verknüpftes Release-Gate. |
| 🔄 | Kompatibilität | Prüft neuere Abhängigkeiten/Regelwerke zusätzlich, ohne Release. |
| 🧰 | Wartung | Pflegt Abhängigkeiten, keine fachliche Abnahme. |
| 🧪 | Diagnose | Optionaler oder temporärer Test, etwa der Runner-Umgebung; kein Release-Gate, sofern nicht ausdrücklich anders festgelegt. |

Die Symbole sind eine Klassifikation in der Dokumentation, keine Statusanzeige. Ein Release-Pflichtjob kann fehlschlagen; ein Diagnosejob kann erfolgreich sein, ohne die Anwendung zu prüfen.

| Workflow in GitHub | Datei | Kategorie | Für Release erforderlich? |
|---|---|---|---|
| [CI and release](https://github.com/Delapro/DlpXRechnung/actions/workflows/ci.yml) | [ci.yml](../.github/workflows/ci.yml) | 🔒 Build/Test/Validierung · 📦 Release · 🔄 Kompatibilität | **Ja**, Jobs `build` (beide Plattformen) und `validate` |
| [CodeQL](https://github.com/Delapro/DlpXRechnung/actions/workflows/codeql.yml) | [codeql.yml](../.github/workflows/codeql.yml) | 🛡️ Sicherheit | Nein, derzeit unabhängig |
| Dependabot Updates | [dependabot.yml](../.github/dependabot.yml) | 🧰 Wartung | Nein; von GitHub verwaltete Läufe, keine eigene Workflow-YAML |

## 🔒 CI and release – Pflichtprüfungen

**Auslöser:** Push auf Branches, Push von Tags `v*`, Pull Requests, manuell über `Run workflow`, zusätzlich montags 05:20 UTC (`20 5 * * 1`). Geplant ausgeführte Läufe verwenden den Default-Branch.

| Job-ID | Anzeigename | Runner | Aufgabe | Ergebnis/Artefakt |
|---|---|---|---|---|
| `build` (NET48) | `net48 (windows-2022)` | Windows Server 2022 | Computerhof beziehen; NET48 kompilieren; ILRepack und PE-Prüfung; CLI/XML-Tests der gemergten EXE einschließlich Einzel-EXE-Test, Build-Kennung und Lizenzexport | `xml-net48`, `net48-dist`; temporär zusätzlich `DlpXRechnung.exe` ohne ZIP (kein Tag) |
| `build` (NET11) | `net11.0 (ubuntu-24.04)` | Ubuntu 24.04 | NET11 kompilieren und tatsächlich ausführen; dieselben fachlichen Tests unter Linux | `xml-net11.0` |
| `validate` | `Compare and validate on Windows` | Windows Server 2022 | XML beider Plattformen semantisch vergleichen; mit PS-E-Rechnung, Mustang und KoSIT prüfen | `validation-reports` |

`build` ist ein Matrixjob: **beide** Varianten müssen erfolgreich sein. `validate` hängt von der gesamten Matrix ab. Ein Fehlschlag verhindert die nachgelagerte Release-Veröffentlichung.

Relevante Skripte und Konfigurationen: [Build.ps1](../Build.ps1), [Prepare-Vendor.ps1](../build/Prepare-Vendor.ps1), [Computerhof.version](../build/Computerhof.version), [Merge-Net48.ps1](../build/Merge-Net48.ps1), [ILRepack.version](../build/ILRepack.version), [SmokeTest.ps1](../Tests/SmokeTest.ps1), [CompareResults.ps1](../Tests/CompareResults.ps1), [TestCompareResults.ps1](../Tests/TestCompareResults.ps1), [Validate.ps1](../Tests/Validate.ps1), [Validators.json](../build/Validators.json).

Die offiziellen XML-Validatoren laufen ausschließlich unter Windows, prüfen aber auch die unter Linux erzeugten Dateien. Die EXE selbst benötigt keine Validatoren, Java oder PowerShell. PDF-Verarbeitung und PDF/A-Prüfung gehören nicht zu diesem Repository.

Die Mock-CLI-Fälle werden im vorhandenen `SmokeTest.ps1` auf beiden Zielframeworks geprüft (Freigabe, Syntax, Exitcodes, Eingabeprüfung, UTF-8, Logging, Zielerhaltung und normaler Aufruf trotz gesetzter Freigabe). Mock-Dateien bleiben im temporären Testarbeitsverzeichnis und werden nicht in `manifest.json` aufgenommen. Die bisherigen 26 positiven Rechnungsvarianten werden auf 2.0 migriert; elf weitere positive Varianten sowie die zwei bestehenden absichtlich ungültigen KoSIT-Eingaben bilden den Katalog. Alle 39 XMLs gehen in den plattformübergreifenden Vergleich und die jeweils vorgesehenen Validatoren ein. Die Mock-Freigabe wird ausschließlich während des Testblocks gesetzt und anschließend wiederhergestellt. Keine Workflow- oder Release-Gate-Änderung.

Die neuen Smoke-Tests prüfen die sechs regulären MIME-Codes, XML nur in Extension, explizite Profilkennung, mehrere Anhänge, SHA-256 gegen die synthetischen Fixtures, bytegenaues ORIGINAL (Windows-1252/CRLF), SANITIZED mit Positivliste und bereinigten Anhangspfaden, Wiederherstellung und erneute Konvertierung von ORIGINAL und SANITIZED aus separat extrahierten Anhängen sowie Fehlerfälle mit unverändertem bzw. fehlendem Ziel. KoSIT-Negativfälle sind im Manifest ausschließlich über `expectedRule` (BR-CL-24, BR-DEX-01) markiert. `Validate.ps1` verlangt für alle positiven Fälle weiterhin `IsValid=true`, für die beiden Negativfälle eine echte KoSIT-Ablehnung im XRechnung-Szenario mit der konkreten Fehlerregel. Exceptions, fehlende Ergebnisse und sonstige Ablehnungen zählen nicht als bestandener Test. Zusammenfassung unterscheidet `IsValid`, `ExpectedValid` und `Passed`; Job-Summary zählt den tatsächlichen Erwartungsvergleich. Keine Änderung der Workflow-YAML, Validator-Pins oder Release-Abhängigkeiten.

## Artefakte

Die Artefakte eines CI-Laufs sind unter dessen **Summary**-Seite erreichbar. Für DeLaPro braucht man für einen praktischen Test nur `net48-dist`. Ein Release ist davon getrennt und wird weiterhin erst bei einem gültigen Tag erstellt.

| Artefakt | Inhalt | Bedeutung |
|---|---|---|
| 📦 `net48-dist` | Nur die mit ILRepack zusammengeführte `DlpXRechnung.exe`; vollständige Lizenztexte in der EXE eingebettet | Produktive Anwendung für DeLaPro (getesteter CI-Build, noch keine fachliche Produktivfreigabe). Lizenzanzeige mit `--licenses`, Dateiexport mit `--export-licenses [PATH]`. |
| 🧪 `DlpXRechnung.exe` | Optionaler temporärer Direktupload ohne ZIP (`archive: false`), nur NET48 außerhalb von Tags; exakt dieselbe Datei wie in `net48-dist` | Vergleich der Verpackungsform; kein Release-Artefakt und kein zusätzliches Release-Gate. SHA256 der EXE in der Build-Summary. Sicherheitswarnungen nicht umgehen. |
| 📋 `validation-reports` | `summary.json` sowie Mustang-/KoSIT-Prüfberichte beider Plattformen | Nachweis der Validierung der Testrechnungen; bei Fehlern ggf. unvollständig |
| 🐧 `xml-net11.0` | Unter Linux erzeugte Testrechnungen (im neuen Testkatalog 37 positive und 2 absichtlich ungültige XMLs) und `manifest.json` | Nachweis der plattformunabhängigen Funktion, Vergleichs- und Validierungseingabe |
| 🪟 `xml-net48` | Unter Windows erzeugte Testrechnungen (im neuen Testkatalog 37 positive und 2 absichtlich ungültige XMLs) und `manifest.json` | Nachweis der Funktion unter NET48, Vergleichs- und Validierungseingabe |
| 🔄 `compatibility-reports` | Berichte des Zeitplan-Jobs mit aktuellen Validatoren | Zusätzlicher Kompatibilitätsnachweis, kein Release-Gate |

Die SHA256-Angabe neben einem GitHub-Artefakt betrifft den Upload, nicht die fachliche Gleichheit der XMLs. Unterschiedliche ZIP-Größen oder Prüfsummen sind möglich, auch wenn der XML-Vergleich erfolgreich ist.

## 🧭 Lesbare Job- und Workflow-Zusammenfassungen

Eigene Workflows schreiben am Job-Ende Markdown nach `GITHUB_STEP_SUMMARY`. In der Summary des CI-Laufs erscheinen:

- 🔒 Build-Jobs: Status, tatsächliche XML-/Distributionsdateien, Größen, Upload-Link und aufklappbare Verzeichnisbäume.
- 🔒 Validierung und 🔄 Kompatibilität: tatsächliche Berichtsstruktur, Upload-Link, Anzahl gültiger Rechnungen und Einzelergebnisse aus `summary.json`. Fehlende Berichte werden als fehlend angezeigt, nicht als Erfolg.
- 📦 Release: Veröffentlichungsstatus, Link zum Release bei Erfolg und Liste der tatsächlich vorhandenen Release-Dateien.
- 🧭 `summary` (`Workflow overview`): Ubuntu 24.04, nach `build`, `validate`, `compatibility`, `release` (auch wenn diese fehlschlagen oder übersprungen werden), Statusübersicht, Link zu den Artefakten und dieser Erklärung. Nur Anzeige, keine Artefakte, nur Leserechte, kein Release-Gate.
- 🛡️ CodeQL: eigene Sicherheits-Zusammenfassung mit Link zu Befunden; kein Laufzeitnachweis.

**Eindeutige Zuordnung:** Jede eigene Job-Summary nennt den vollständigen GitHub-Ereignis-Commit (`GITHUB_SHA`), Repository, Workflow-Run-ID, Versuch (`GITHUB_RUN_ATTEMPT`), Ereignis und Link zum Lauf. Bei Jobs mit Checkout ermittelt `build/Get-RunIdentity.ps1` zusätzlich den tatsächlichen DlpXRechnung-HEAD per `git rev-parse --verify HEAD`; fehlt er, wird das ausdrücklich angezeigt. Bei Pull Requests kann der ausgecheckte Commit ein von GitHub erzeugter Merge-Commit sein. Release und Workflow-Übersicht haben keinen eigenen Checkout und zeigen nur die Ereignis-SHA, nicht einen angeblich geprüften HEAD. CodeQL ist ein eigener Lauf mit eigener Run-ID; für die Zuordnung zur CI müssen Repository und vollständiger Checkout-Commit übereinstimmen, nicht die Run-IDs. Ein erfolgreicher Status allein ist kein Nachweis für den aktuellen Branch-HEAD.

`validation-reports/summary.json` bzw. `compatibility-reports/summary.json` enthält zusätzlich `RunIdentity` (einschließlich Workflow-Commit) und `ComputerhofPin` aus dem Projekt. Diese Angaben bezeichnen den Validierungslauf bzw. den Konfigurations-Pin; sie sind keine separate Bestätigung der tatsächlich eingebauten Bibliotheksbytes. Teilweise wiederholte Workflow-Läufe können Artefakte früherer Versuche desselben Laufs verwenden. Die Identität ermöglicht die Zuordnung zum GitHub-Lauf, ist aber keine kryptografische Signatur oder Attestation; bei Bedarf die originalen Actions-Seiten und Artefakte prüfen. Alte kopierte oder nicht zuordenbare Summaries nur als gemeldete Ergebnisse dokumentieren, nicht als Freigabenachweis für einen bestimmten Commit.

Die CI-Job-Zusammenfassungen verwenden eine kompakte Kopfzeile mit Titel, Status, Zweck und dem Link **📚 Workflow-Infos**. Pro Artefakt stehen Name, Beschreibung und Upload-Link nebeneinander; darunter bleibt der aufklappbare Verzeichnisbaum in voller Breite. Beim NET48-Job erscheint `net48-dist` zuerst, während der temporären Diagnose gegebenenfalls `DlpXRechnung.exe` direkt danach, anschließend `xml-net48`. GitHub bestimmt die endgültige Darstellung und den Umbruch; die Formatierung verwendet HTML-Tabellen ohne eigenes CSS. Der Link führt zur Artefakt-Erklärung des jeweiligen Commits.

Die Bäume werden von [Write-JobSummary.ps1](../build/Write-JobSummary.ps1) aus den realen Dateien im jeweiligen Upload-Verzeichnis erzeugt, nicht aus einer fest eingetragenen Dateiliste. Der HTML-Block `details`/`summary` lässt sich auf GitHub ausklappen. Nur Namen, Größen und Prüfergebnisse, keine Rechnungsinhalte werden in die Zusammenfassung geschrieben. Bei fehlgeschlagenem Upload wird kein Download-Link vorgetäuscht. Die Dateiliste bezieht sich auf den lokalen Upload-Pfad; sie ist kein separater ZIP-Integritätsnachweis.

Die Anzeige-Schritte verwenden `always()` und sind bewusst nicht blockierend (`continue-on-error` ausschließlich für die Anzeige); die eigentlichen Prüfungen, Uploads und Veröffentlichung behalten ihre bisherige Fehlerbehandlung. Bei Runner-Ausfall oder Abbruch kann auch eine Zusammenfassung fehlen. Der von GitHub verwaltete Dependabot-Workflow lässt sich auf diese Weise nicht konfigurieren.

### Lokale Vorschau ohne GitHub

```powershell
pwsh -File ./build/Write-JobSummary.ps1 -Title 'NET48 lokal' -Status success -ArtifactNames net48-dist -ArtifactPaths ./dist -SummaryPath ./TestResults/summary.md
```

`-Status` bezeichnet den tatsächlichen Status des betrachteten lokalen Laufs; bei GitHub wird dieser automatisch aus dem Job übernommen. Für die Vorschau muss `TestResults/` existieren; es werden keine Rechnungen neu erzeugt.

## 📦 Release – Veröffentlichung

Job-ID `release`, Anzeigename `Publish tested NET48 executable`. Nur bei einem Push eines `v*`-Tags; die Versionsprüfung verlangt `vMAJOR.MINOR.PATCH`. Der Job benötigt erfolgreiche `build`- und `validate`-Jobs desselben Laufs. Ein normaler Push, Pull Request, manueller Lauf oder wöchentlicher Check veröffentlicht nichts.

```mermaid
flowchart TD
    W[Windows NET48: Build, ILRepack und Tests] --> V[Windows: XML-Vergleich und Validierung]
    L[Linux NET11: Build und Tests] --> V
    W --> R[Release bei gültigem Versions-Tag]
    L --> R
    V --> R
    W -. Nur Zeitplan .-> C[Kompatibilität mit aktuellen Validatoren]
    L -. Nur Zeitplan .-> C
```

Der Release-Job übernimmt exakt die bereits getestete NET48-EXE, ohne Neukompilierung. Er führt `DlpXRechnung.exe --export-licenses release` aus und prüft auf erfolgreichen Exitcode und vollständige, nicht leere Lizenzdateien. Fehler blockieren das Release. Die beiden Build-Jobs prüfen zuvor die Lizenzanzeige und den bytegenauen Export gegen die originalen Build-Dateien. Der Release-Job erstellt `DlpXRechnung.exe`, `DlpXRechnung-net48.zip` inklusive Lizenzhinweise, `SHA256SUMS.txt` und `ValidationReports.zip`. NET11 wird vorläufig nicht veröffentlicht. Nur dieser Job benötigt `contents: write`.

**Vor einem Release-Tag:** erfolgreiche CI für den vorgesehenen Commit, offene Sicherheitsbefunde beurteilen, Lizenzhinweise und fachliche Abnahme gemäß [AGENTS.md](../AGENTS.md) prüfen. Die automatischen Gates ersetzen keine fachliche Freigabe. CodeQL ist aktuell nicht in `needs` des Release-Jobs eingebunden; ein grüner CodeQL-Lauf allein genügt keinesfalls.

## 🔄 Wöchentlicher Kompatibilitätstest

Job-ID `compatibility`, Anzeigename `Compatibility with latest validators (no release)` innerhalb von `ci.yml` (kein eigener Workflow). Läuft nur bei `schedule`, nach erfolgreicher Build-Matrix, mit Windows und Java 21. Er nutzt dieselben Test-XMLs und `Validate.ps1 -LatestValidators`; die reguläre Validierung mit gepinnten Validatoren findet ebenfalls statt. Die PS-E-Rechnung- und Computerhof-Commits bleiben festgelegt. Artefakt: `compatibility-reports`.

Ein Fehlschlag ist ein Signal für mögliche Änderungen der aktuellen Regelwerke, keine automatische Änderung der unterstützten Standards oder Release-Versionen. Er blockiert nicht den unabhängigen Release-Job eines späteren Tag-Laufs. Befunde untersuchen und Pins nur bewusst aktualisieren.

## 🛡️ CodeQL – Sicherheitsanalyse

Eigenständiger Workflow auf Ubuntu 24.04, Job-ID `analyze`. Auslöser: Push auf `main`, Pull Requests gegen `main`, manueller Start. C#-Sourceanalyse mit `build-mode: none`; daher kein Nachweis eines erfolgreichen NET48-/NET11-Builds oder der Lauffähigkeit der EXE. Ergebnisse unter [Security and quality](https://github.com/Delapro/DlpXRechnung/security) bzw. im jeweiligen Lauf prüfen. Berechtigungen: `contents: read`, `security-events: write`.

## 🧰 Dependabot – Abhängigkeitswartung

GitHub verwaltet die wöchentlichen Update-Läufe anhand von `.github/dependabot.yml`: GitHub Actions im Repository-Stamm, NuGet in `/src`. Ein erfolgreicher Dependabot-Lauf bedeutet nicht, dass die Anwendung erfolgreich kompiliert oder validiert wurde. Update-PRs prüfen und reguläre CI ausführen. Die separat per Git gepinnten Computerhof- und PS-E-Rechnung-Commits sowie Validator-Versionen werden dadurch nicht automatisch aktualisiert.

## 🧪 Runner-Diagnose und temporäre Tests

Derzeit ist kein eigener Diagnoseworkflow vorhanden. Falls später z. B. SDK-Installation, PowerShell, Java, Runner-Images, Netzverbindungen oder Downloadberechtigungen separat geprüft werden sollen, dafür einen klar benannten Diagnoseworkflow vorsehen, vorzugsweise nur mit `workflow_dispatch`, minimalen Leserechten und ohne Veröffentlichung. Solche Tests nicht als Release-Pflicht ausgeben und keine produktiven Gates ersetzen oder abschwächen. Temporäre Workflows nach Erledigung entfernen oder ausdrücklich als dauerhaft nützlich dokumentieren.

## 🚦 Ergebnisse richtig lesen

| Beobachtung | Bedeutung / nächster Schritt |
|---|---|
| 🔴 `build` fehlgeschlagen | Den ersten konkreten Fehler im betroffenen Matrixjob prüfen; Folgejobs können übersprungen werden. |
| 🔴 `validate` fehlgeschlagen | XML-Vergleich bzw. Mustang-/KoSIT-Bericht prüfen. Nicht durch Lockerung fachlicher Tests umgehen. |
| ⏭️ `release` übersprungen | Bei einem normalen Branch-Push erwartbar; bei Tag-Push Voraussetzungen prüfen. |
| ⏭️ `compatibility` übersprungen | Außerhalb eines Zeitplan-Laufs erwartbar. |
| 🟢 CodeQL oder Dependabot erfolgreich | Nur der betreffende Sicherheits- bzw. Wartungslauf war erfolgreich, keine Produktivfreigabe. |
| 🔴 Release fehlgeschlagen | Verpackung, Berechtigungen, Tag und Veröffentlichung prüfen. Nicht ungeprüft ein anderes Binary hochladen. |

Für einen Fehlerbericht: Link zum Lauf, Commit, Job und ersten aussagekräftigen Fehler mit relevanten Logzeilen festhalten (keine Zugangsdaten oder echten Rechnungsdaten). Dauerhafte Ergebnisse in [Pruefstatus.md](Pruefstatus.md) dokumentieren.

## 📝 Pflege bei neuen Workflows

Bei jeder Erstellung, Umbenennung oder Änderung eines Workflows diese Übersicht im selben Commit mitpflegen. Bei eigenen Workflows zusätzlich lesbare Job-Zusammenfassungen und Links zur Artefakt-Erklärung pflegen. Je Workflow bzw. relevantem Job: Anzeigename und Datei, Kategorie, Auslöser, Plattform, Zweck, Abhängigkeiten, Artefakte, Berechtigungen sowie tatsächliche Release-Relevanz festhalten. Diagnosetests als solche benennen und ihre Lebensdauer angeben. Emoji-Präfixe können bei neuen Workflows auch als Anzeigenamen verwendet werden; bestehende Check-Namen erst nach Prüfung von Branchschutz/Required Checks ändern. Job-IDs, Abhängigkeiten und Trigger nicht allein für eine kosmetische Umbenennung ändern.


## 🔒 NET48-Verpackung mit ILRepack

Der manuelle Diagnoseworkflow wurde nach erfolgreichem Vergleich und ausdrücklicher Freigabe der Verpackungsmethode entfernt. Historischer Lauf: [50813357103](https://github.com/Delapro/DlpXRechnung/actions/runs/50813357103); dessen Nachweise siehe [Prüfstatus](Pruefstatus.md).

Der reguläre Windows-Build kompiliert DlpXRechnung und Computerhof mit normalen Referenzen in einem frischen temporären Verzeichnis. `build/Merge-Net48.ps1` installiert [dotnet-ilrepack 2.0.48](https://www.nuget.org/packages/dotnet-ilrepack/2.0.48) (Pin in `build/ILRepack.version`) als temporäres Entwicklungswerkzeug, führt die Copy-local-Assemblies mit den NET48-Referenzassemblies zusammen und prüft das PE auf verbleibende nicht zum Framework gehörende Assembly-Referenzen, den entfernten Resolver und die drei Lizenzressourcen. Unerwartete Satelliten/DLL-Verzeichnisse oder nicht verwaltete DLLs führen zu einem Fehler. Keine Konfliktunterdrückung, kein Rückfall auf die alte Verpackung. Anschließend führt `Build.ps1` die unveränderten PowerShell-Smoke-Tests ausschließlich gegen die gemergte EXE aus; erst nach Erfolg erfolgt die Übernahme nach `dist/`. `-SkipTests` ist ausschließlich für lokale Diagnose zulässig, nicht für CI/Release. Temporäre Build- und Tooldateien werden entfernt.

Die NET48-EXE im `net48-dist`-Artefakt ist genau das getestete Ergebnis. Die vorhandenen XML-Vergleiche, Validatoren, Release-Gates und NET11-Builds bleiben unverändert. Kein ILRepack-Tool auf dem Client. CodeSigning nur im tatsächlichen Release; der Signierprozess ist noch nicht implementiert. Die Sicherheitswarnung in Chrome ist davon unabhängig zu klären.

### Temporäre Diagnose des Downloadformats

`actions/upload-artifact` v7 unterstützt `archive: false` für einzelne Dateien (der Dateiname ist zugleich der Artefaktname). Die unveränderte, getestete EXE wird zusätzlich direkt hochgeladen, ohne den regulären ZIP-Upload, Release-Download oder die fachlichen Prüfungen zu ändern. Ein Fehlschlag des optionalen Uploads wird in der Summary angezeigt. Nach Abschluss der Untersuchung den zusätzlichen Upload und seine Summary-Einträge wieder entfernen. Siehe [GitHub-Changelog vom 26.02.2026](https://blog.github.com/changelog/2026-02-26-github-actions-now-supports-uploading-and-downloading-non-zipped-artifacts/). Eine abweichende Malware-Erkennung beim Download ist kein Freigabenachweis.

## Lokaler Repository-Export für Chat-Wechsel

[Export-RepositorySnapshot.ps1](../Export-RepositorySnapshot.ps1) ist ein manuell ausgeführtes Entwicklungswerkzeug, kein GitHub-Actions-Workflow und kein Bestandteil der Client-Auslieferung oder Release-Pflichtprüfungen. Voraussetzungen: Git und PowerShell 7.4 oder neuer; kein .NET-Build und kein Netzwerkabruf durch das Script erforderlich.

Im Repository-Hauptverzeichnis ausführen:

```powershell
pwsh -File ./Export-RepositorySnapshot.ps1
```

Optional: `-RepositoryRoot` (Standard: Script-Verzeichnis), `-OutputDirectory` (Standard: Downloads unter `$HOME`, außerhalb des Repositorys) und `-MaxFileMiB` (Standard: 25 MiB pro Nutzdatei, zulässig 1–200 MiB). Das ZIP heißt `DlpXRechnung-ProjectContext-<HEAD12>[-dirty]-<Zeitstempel>.zip`. HEAD12 sind die ersten zwölf Zeichen des zu Exportbeginn erfassten Commits. `-dirty` kennzeichnet staged, unstaged, untracked oder Konflikt-Einträge im Git-Status; ignorierte Dateien zählen nicht. Der volle HEAD bleibt in den Metadaten, der Name wird aus demselben Stand wie die abschließende Konsistenzprüfung gebildet. Die Konsole zeigt den vollständigen lokalen Ausgabepfad und SHA-256 des ZIPs; diese Pfadangabe wird nicht eigens ins Archiv geschrieben.

| ZIP-Inhalt | Bedeutung |
|---|---|
| `DlpXRechnung/` | Aktuelle Arbeitsdateien aus Git: tracked und nicht ignorierte untracked Dateien, einschließlich lokaler Änderungen |
| `_context/README.txt` | Exportbeschreibung, Werkzeugversionen, Anzahl und Größe der Nutzdateien |
| `_context/DlpXRechnung/git-info.txt` | Lokaler HEAD, Branch, vollständiger Git-Status, getrennte Diff-Statistiken und bis zu 50 Commits (Hash, Autor-Datum, Betreff) |
| `_context/DlpXRechnung/included-files.json` | Relative Pfade und Größen übernommener Dateien |
| `_context/DlpXRechnung/excluded-files.json` | Relative Pfade, Ausschlussgründe und ggf. Größen übersprungener Git-Kandidaten |

Keine `.git`-Historie, kein Indexinhalt, keine ignorierten untracked Dateien; zusätzliche Ausschlussmuster unter anderem für `bin/`, `obj/`, Caches, potenzielle Geheimnisdateien und große Dateien. Fehlende Arbeitsdateien und Symlinks/Junctions werden nicht durch andere Inhalte ersetzt. Kein Fetch, Pull, Commit oder Push; Git-Informationen zum Upstream stammen aus lokalen Referenzen. Die Arbeitsdateien werden nicht geändert.

**Datenschutz und Konsistenz:** Es wird kein separates Feld mit dem absoluten Repository-Pfad erzeugt. Datei- und Commit-Inhalte, relative Dateinamen, Branch-Namen sowie Status und Ausschlussliste bleiben bewusst aussagekräftig und sind nicht anonymisiert. Ausschlussmuster sind kein Geheimnis- oder Personendatenscan; vor dem Upload sämtliche Inhalte einschließlich Metadaten auf vertrauliche Daten prüfen. Während des Exports nicht am Repository arbeiten: HEAD-/Status-Vergleich erkennt nicht jede Inhaltsänderung bereits modifizierter Dateien. Das ZIP ist eine Übergabe des Arbeitsstands, kein atomarer Snapshot, Git-Klon oder Backup und enthält keine automatisch abgerufenen CI-Logs.

### Transfer-2.0-Testkatalog

Beide Smoke-Jobs prüfen den neuen Vertrag, sieben Profil-/Versionskombinationen mit vollständigen BTV-Daten, Zahlungsarten 10/30/58, Mehrfachkennungen/-konten und Schemas, Belegkommentare, 381/384-Referenzen, Ablehnung von 1.0 und Fehlerfällen, ORIGINAL/SANITIZED samt Wiederverarbeitung. Das gelieferte AVX-Beispiel ist ein zusätzlicher Mapping-Test außerhalb des Validator-Manifests. Die Validatorpipeline, Workflow-Pins und Release-Gates bleiben unverändert.
