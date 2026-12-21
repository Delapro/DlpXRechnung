# ⚙️ GitHub Actions – Workflow-Übersicht

Stand der Konfiguration: 21.12.2026, `main`, Commit `3e02b44` (öffentliche Workflow-Dateien und Actions-Übersicht geprüft). Diese Seite erklärt die Aufgaben und Abhängigkeiten, nicht den jeweils aktuellen Erfolg eines Laufs. Aktuelle Ergebnisse: [GitHub Actions](https://github.com/Delapro/DlpXRechnung/actions) und [Prüfstatus](Pruefstatus.md).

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
| Runner-Diagnose (reservierte Kategorie) | — | 🧪 Diagnose | Nein; derzeit kein separater Workflow vorhanden |

## 🔒 CI and release – Pflichtprüfungen

**Auslöser:** Push auf Branches, Push von Tags `v*`, Pull Requests, manuell über `Run workflow`, zusätzlich montags 05:20 UTC (`20 5 * * 1`). Geplant ausgeführte Läufe verwenden den Default-Branch.

| Job-ID | Anzeigename | Runner | Aufgabe | Ergebnis/Artefakt |
|---|---|---|---|---|
| `build` (NET48) | `net48 (windows-2022)` | Windows Server 2022 | Computerhof beziehen; NET48 kompilieren; CLI/XML-Tests einschließlich Einzel-EXE-Test | `xml-net48`, `net48-dist` |
| `build` (NET11) | `net11.0 (ubuntu-24.04)` | Ubuntu 24.04 | NET11 kompilieren und tatsächlich ausführen; dieselben fachlichen Tests unter Linux | `xml-net11.0` |
| `validate` | `Compare and validate on Windows` | Windows Server 2022 | XML beider Plattformen semantisch vergleichen; mit PS-E-Rechnung, Mustang und KoSIT prüfen | `validation-reports` |

`build` ist ein Matrixjob: **beide** Varianten müssen erfolgreich sein. `validate` hängt von der gesamten Matrix ab. Ein Fehlschlag verhindert die nachgelagerte Release-Veröffentlichung.

Relevante Skripte und Konfigurationen: [Build.ps1](../Build.ps1), [Prepare-Vendor.ps1](../build/Prepare-Vendor.ps1), [Computerhof.version](../build/Computerhof.version), [smoke_test.py](../Tests/smoke_test.py), [compare_results.py](../Tests/compare_results.py), [Validate.ps1](../Tests/Validate.ps1), [Validators.json](../build/Validators.json).

Die offiziellen XML-Validatoren laufen ausschließlich unter Windows, prüfen aber auch die unter Linux erzeugten Dateien. Die EXE selbst benötigt keine Validatoren, Java, Python oder PowerShell. PDF-Verarbeitung und PDF/A-Prüfung gehören nicht zu diesem Repository.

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

Der Release-Job übernimmt exakt die bereits getestete NET48-EXE, ohne Neukompilierung. Er erstellt `DlpXRechnung.exe`, `DlpXRechnung-net48.zip` inklusive Lizenzhinweise, `SHA256SUMS.txt` und `ValidationReports.zip`. NET11 wird vorläufig nicht veröffentlicht. Nur dieser Job benötigt `contents: write`.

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

Bei jeder Erstellung, Umbenennung oder Änderung eines Workflows diese Übersicht im selben Commit mitpflegen. Je Workflow bzw. relevantem Job: Anzeigename und Datei, Kategorie, Auslöser, Plattform, Zweck, Abhängigkeiten, Artefakte, Berechtigungen sowie tatsächliche Release-Relevanz festhalten. Diagnosetests als solche benennen und ihre Lebensdauer angeben. Emoji-Präfixe können bei neuen Workflows auch als Anzeigenamen verwendet werden; bestehende Check-Namen erst nach Prüfung von Branchschutz/Required Checks ändern. Job-IDs, Abhängigkeiten und Trigger nicht allein für eine kosmetische Umbenennung ändern.
