# ⚙️ GitHub Actions – Workflow-Übersicht

Stand der Konfiguration: 21.12.2026, Vorbereitung der PowerShell-Testmigration und Job-Zusammenfassungen auf Grundlage der zuletzt gelieferten Projektdateien. Diese Seite erklärt die Aufgaben und Abhängigkeiten, nicht den jeweils aktuellen Erfolg eines Laufs. Aktuelle Ergebnisse: [GitHub Actions](https://github.com/Delapro/DlpXRechnung/actions) und [Prüfstatus](Pruefstatus.md).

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
| [🧪 Diagnose – ILRepack NET48](https://github.com/Delapro/DlpXRechnung/actions/workflows/diagnose-ilrepack.yml) | [diagnose-ilrepack.yml](../.github/workflows/diagnose-ilrepack.yml) | 🧪 Diagnose | Nein; nur manuell |

## 🔒 CI and release – Pflichtprüfungen

**Auslöser:** Push auf Branches, Push von Tags `v*`, Pull Requests, manuell über `Run workflow`, zusätzlich montags 05:20 UTC (`20 5 * * 1`). Geplant ausgeführte Läufe verwenden den Default-Branch.

| Job-ID | Anzeigename | Runner | Aufgabe | Ergebnis/Artefakt |
|---|---|---|---|---|
| `build` (NET48) | `net48 (windows-2022)` | Windows Server 2022 | Computerhof beziehen; NET48 kompilieren; CLI/XML-Tests einschließlich Einzel-EXE-Test, Build-Kennung und Lizenzexport | `xml-net48`, `net48-dist` |
| `build` (NET11) | `net11.0 (ubuntu-24.04)` | Ubuntu 24.04 | NET11 kompilieren und tatsächlich ausführen; dieselben fachlichen Tests unter Linux | `xml-net11.0` |
| `validate` | `Compare and validate on Windows` | Windows Server 2022 | XML beider Plattformen semantisch vergleichen; mit PS-E-Rechnung, Mustang und KoSIT prüfen | `validation-reports` |

`build` ist ein Matrixjob: **beide** Varianten müssen erfolgreich sein. `validate` hängt von der gesamten Matrix ab. Ein Fehlschlag verhindert die nachgelagerte Release-Veröffentlichung.

Relevante Skripte und Konfigurationen: [Build.ps1](../Build.ps1), [Prepare-Vendor.ps1](../build/Prepare-Vendor.ps1), [Computerhof.version](../build/Computerhof.version), [SmokeTest.ps1](../Tests/SmokeTest.ps1), [CompareResults.ps1](../Tests/CompareResults.ps1), [TestCompareResults.ps1](../Tests/TestCompareResults.ps1), [Validate.ps1](../Tests/Validate.ps1), [Validators.json](../build/Validators.json).

Die offiziellen XML-Validatoren laufen ausschließlich unter Windows, prüfen aber auch die unter Linux erzeugten Dateien. Die EXE selbst benötigt keine Validatoren, Java oder PowerShell. PDF-Verarbeitung und PDF/A-Prüfung gehören nicht zu diesem Repository.

## Artefakte

Die Artefakte eines CI-Laufs sind unter dessen **Summary**-Seite erreichbar. Für DeLaPro braucht man für einen praktischen Test nur `net48-dist`. Ein Release ist davon getrennt und wird weiterhin erst bei einem gültigen Tag erstellt.

| Artefakt | Inhalt | Bedeutung |
|---|---|---|
| 📦 `net48-dist` | Nur `DlpXRechnung.exe`; vollständige Lizenztexte in der EXE eingebettet | Produktive Anwendung für DeLaPro (getesteter CI-Build, noch keine fachliche Produktivfreigabe). Lizenzanzeige mit `--licenses`, Dateiexport mit `--export-licenses [PATH]`. |
| 📋 `validation-reports` | `summary.json` sowie Mustang-/KoSIT-Prüfberichte beider Plattformen | Nachweis der Validierung der Testrechnungen; bei Fehlern ggf. unvollständig |
| 🐧 `xml-net11.0` | Unter Linux erzeugte Testrechnungen (derzeit 11 XMLs) und `manifest.json` | Nachweis der plattformunabhängigen Funktion, Vergleichs- und Validierungseingabe |
| 🪟 `xml-net48` | Unter Windows erzeugte Testrechnungen (derzeit 11 XMLs) und `manifest.json` | Nachweis der Funktion unter NET48, Vergleichs- und Validierungseingabe |
| 🧪 `ilrepack-diagnostics` | Vergleichs-XMLs beider NET48-Verpackungen, Merge-Protokoll, Metadaten/Hashes und Validatorberichte | Technischer Verpackungsvergleich; keine EXE, kein Release |
| 🔄 `compatibility-reports` | Berichte des Zeitplan-Jobs mit aktuellen Validatoren | Zusätzlicher Kompatibilitätsnachweis, kein Release-Gate |

Die SHA256-Angabe neben einem GitHub-Artefakt betrifft den Upload, nicht die fachliche Gleichheit der XMLs. Unterschiedliche ZIP-Größen oder Prüfsummen sind möglich, auch wenn der XML-Vergleich erfolgreich ist.

## 🧭 Lesbare Job- und Workflow-Zusammenfassungen

Eigene Workflows schreiben am Job-Ende Markdown nach `GITHUB_STEP_SUMMARY`. In der Summary des CI-Laufs erscheinen:

- 🔒 Build-Jobs: Status, tatsächliche XML-/Distributionsdateien, Größen, Upload-Link und aufklappbare Verzeichnisbäume.
- 🔒 Validierung und 🔄 Kompatibilität: tatsächliche Berichtsstruktur, Upload-Link, Anzahl gültiger Rechnungen und Einzelergebnisse aus `summary.json`. Fehlende Berichte werden als fehlend angezeigt, nicht als Erfolg.
- 📦 Release: Veröffentlichungsstatus, Link zum Release bei Erfolg und Liste der tatsächlich vorhandenen Release-Dateien.
- 🧭 `summary` (`Workflow overview`): Ubuntu 24.04, nach `build`, `validate`, `compatibility`, `release` (auch wenn diese fehlschlagen oder übersprungen werden), Statusübersicht, Link zu den Artefakten und dieser Erklärung. Nur Anzeige, keine Artefakte, nur Leserechte, kein Release-Gate.
- 🛡️ CodeQL: eigene Sicherheits-Zusammenfassung mit Link zu Befunden; kein Laufzeitnachweis.

Die CI-Job-Zusammenfassungen verwenden eine kompakte Kopfzeile mit Titel, Status, Zweck und dem Link **📚 Workflow-Infos**. Pro Artefakt stehen Name, Beschreibung und Upload-Link nebeneinander; darunter bleibt der aufklappbare Verzeichnisbaum in voller Breite. Beim NET48-Job erscheint `net48-dist` zuerst, danach `xml-net48`. GitHub bestimmt die endgültige Darstellung und den Umbruch; die Formatierung verwendet HTML-Tabellen ohne eigenes CSS. Der Link führt zur Artefakt-Erklärung des jeweiligen Commits.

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
    W[Windows NET48: Build und Tests] --> V[Windows: XML-Vergleich und Validierung]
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


## 🧪 Diagnose – ILRepack NET48

Eigenständiger, nur manuell startbarer Workflow (`workflow_dispatch`), Runner Windows Server 2022, SDK 11, Java 21, `contents: read`. Er nutzt die bestehenden Pins, Smoke-Tests und die offizielle XML-Validierung. Kein `needs`-Verweis aus CI/Release, keine Schreibrechte, keine Signierung und kein automatisches Release. Der normale Build bleibt bei der bisherigen Verpackung.

1. Normale NET48-EXE bauen, ohne `dist/` zu überschreiben; sämtliche Smoke-Tests ausführen.
2. NET48 erneut mit regulären Projekt-/DLL-Referenzen kompilieren (`DlpUseEmbeddedDependencies=false`). Nur diese Variante hat weder eingebettete DLLs noch den eigenen Assembly-Resolver.
3. Das Build-Werkzeug [dotnet-ilrepack](https://www.nuget.org/packages/dotnet-ilrepack/2.0.48) aus NuGet in einem temporären Verzeichnis installieren (Pin: `build/ILRepack.version`). Version 2.0.48 ist ein .NET-10-Tool; der SDK-11-Aufruf erlaubt Runtime-Rollforward. Keine Client-Abhängigkeit, kein Tool-Code wird bewusst in die Anwendung gemergt.
4. Copy-local-DLLs mit der Anwendung zusammenführen, NET48-Referenzassemblies zur Auflösung verwenden. Unerwartete Satelliten/DLL-Verzeichnisse oder nicht verwaltete DLLs stoppen den Versuch; keine generelle Konfliktunterdrückung.
5. PE-Metadaten prüfen: keine externen Referenzen auf gemergte Assemblies, kein alter Resolver, alle drei Lizenzressourcen erhalten. Dieselben CLI-/Lizenz-/XML-Tests mit isolierter Einzel-EXE ausführen, anschließend XMLs semantisch mit der normalen NET48-Variante vergleichen.
6. Die gemergten 11 XML-Varianten unter Windows mit `Validate.ps1 -Frameworks net48` und den bisherigen gepinnten Validatoren prüfen. `ilrepack-diagnostics` enthält ausschließlich Nachweise und Testdaten, die Summary zeigt Status, Größen/Hashes, aufklappbaren Inhaltsbaum und Validierung. Die experimentelle EXE bleibt nur lokal bzw. im temporären Runner-Dateisystem; sie wird nicht veröffentlicht.

Lokaler Vergleich (PowerShell 7 auf Windows, .NET SDK 11, NET48-Referenzassemblies bzw. NuGet-Fallback):

```powershell
pwsh -File ./build/Test-ILRepack.ps1 -ResultsRoot TestResults/ILRepack
pwsh -File ./Tests/Validate.ps1 -ResultsRoot TestResults/ILRepack/evidence/merged -ReportRoot TestResults/ILRepack/evidence/validation -Frameworks net48
```

Für die zweite Zeile sind Java und die bisherigen Validator-Voraussetzungen nötig. Einen neuen Ergebnisordner pro Lauf wählen; vorhandene Ordner werden nicht gelöscht. Die experimentelle EXE liegt bei erfolgreichem Funktionsvergleich unter `TestResults/ILRepack/candidate/`. Sie ist kein freigegebener Build. Die Diagnose ist nach einer bewussten Entscheidung über die NET48-Verpackung zu entfernen oder in die reguläre CI zu überführen; erst dann Release- und Lizenzprüfung aktualisieren. Ein grüner Vergleich beweist weder das Ausbleiben von Malware-Erkennungen noch die Sicherheit der Software. Sicherheitswarnungen unabhängig prüfen, nicht umgehen.
