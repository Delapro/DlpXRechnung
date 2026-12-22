# Prüfstatus des gelieferten Source-Kandidaten

Stand 22.12.2026. **Aktueller Stand: siehe „AVX-Schnittstellenerweiterungen – 22.12.2026“ am Ende dieser Datei.** Die vorangehenden Abschnitte dokumentieren historische Zwischenstände.

Durchgeführt: XML-Parsing von csproj, NuGet.Config und Original-Testfixture; JSON- und YAML-Parsing der Konfigurationen; Python-Syntaxprüfung; Test des plattformübergreifenden XML-Vergleichers mit gleichwertigen und absichtlich unterschiedlichen XML-Dokumenten; bytegenauer Vergleich von Transfer.cs, InvoiceBuilder.cs und sample.transfer.xml mit der vorherigen XML-only-Fassung; Kontrolle des AVD-Aufrufs (zwei Positionsargumente, separate EMBDXREC.BAT).

Nicht durchgeführt: C#-Kompilierung, PowerShell-Ausführung, tatsächliche Actions-Läufe, vollständiger NuGet-Restore, Einzel-EXE-Test, Linux-Laufzeit, Mustang/KoSIT-Validierung. In der Erstellungsumgebung sind weder dotnet noch pwsh verfügbar; GitHub ist nicht direkt per Git erreichbar. Die GitHub-Referenzen wurden anhand der öffentlichen Repository- und Release-Seiten festgelegt. Die erste CI muss alle oben genannten Laufzeittests nachweisen; es wird keine EXE mitgeliefert und keine Freigabe behauptet.

Die GitHub-Workflows wurden syntaktisch als YAML geprüft, nicht auf GitHub ausgeführt. CodeQL ist unabhängig vom Release-Gate. Ein NuGet-Lockfile kann nach dem ersten erfolgreichen Restore erzeugt und eingecheckt werden. Der vollständige Apache-Lizenztext liegt bei; der Build sammelt Fremdlizenzen und NOTICE-Dateien. Der im NOTICE vorgeschlagene Rechteinhaber ist vor Veröffentlichung zu bestätigen.


## GitHub-Stand vom 21.12.2026

Öffentlich sichtbare Actions-Ergebnisse für `main` geprüft (keine vollständigen Job-Logs abrufbar):

| Prüfung | Commit / Lauf | Ergebnis |
|---|---|---|
| CI and release | `4874f97`, Lauf #1 | Fehlgeschlagen |
| CI and release | `3e02b44`, [Lauf #2](https://github.com/Delapro/DlpXRechnung/actions/runs/50783733725) | Fehlgeschlagen; NET48 und NET11 jeweils Exitcode 1, keine Artefakte; Folgejobs nicht ausgeführt |
| CodeQL | `4874f97` und `3e02b44`, Läufe #1/#2 | Erfolgreich abgeschlossen; Sicherheitsbefunde nicht im Detail geprüft |
| Dependabot Updates | Läufe #1/#2 | Erfolgreich abgeschlossen (Actions und NuGet) |

Quelle: [Actions-Übersicht](https://github.com/Delapro/DlpXRechnung/actions) und öffentlich sichtbare Zusammenfassung von CI #2. Ursache der Build-Fehler ohne vollständige Logs nicht verifiziert. Die oben beschriebenen lokalen Prüfungen sind weiterhin historische Angaben; inzwischen haben GitHub-Läufe stattgefunden, erfolgreiche Builds, Laufzeit- und XML-Validierung sind aber noch nicht nachgewiesen.

Nächster Schritt: vollständige Logs beider fehlgeschlagenen Matrixjobs prüfen, ersten konkreten Fehler beheben und CI erneut laufen lassen. Kein Release-Tag vor erfolgreicher CI und fachlicher Abnahme. Die Dokumentationsergänzung verändert keinen Source und keine Workflow-Logik.

## CI-Fehleranalyse vom 21.12.2026 – Windows-Checkout

Der vom Projektverantwortlichen bereitgestellte NET48-Runner-Log zeigt `Filename too long` beim Checkout des festgelegten Computerhof-Commits `e5da05634d3028c0626c4dd6208d81c5c5d36094`. Betroffen sind tief verschachtelte Dateien unter `documentation/`. Der Fetch war erfolgreich; der Checkout meldete einen Fehler, bevor NuGet-Restore, C#-Build oder Tests erreicht wurden.

Korrektur: `build/Prepare-Vendor.ps1` setzt unter Windows nach der Initialisierung des Vendor-Repositorys und vor Fetch/Checkout dessen lokale Git-Einstellung `core.longpaths=true`. Keine globale Git-Konfiguration, keine Registry-Änderung, kein geänderter Upstream-Commit oder Release-Gate. Linux bleibt unverändert.

Prüfstatus: Patch-Anwendbarkeit gegen den gelieferten Source geprüft; Windows-Wirkung und erneuter CI-Lauf noch nicht nachgewiesen. Der NET11-Fehler ist aus diesem Windows-Log nicht erklärbar und muss anhand seines eigenen Logs untersucht werden. Nächster Schritt: Änderung einchecken, CI erneut ausführen und die erste verbleibende Fehlermeldung je Matrixjob auswerten. Kein Release-Tag.

## CI-Fehleranalyse vom 21.12.2026 – NET48-Smoke-Test / UTF-8-Log

Der vom Projektverantwortlichen bereitgestellte Windows-Runner-Log nach dem LongPaths-Fix meldet `Build succeeded`, 0 Warnungen und 0 Fehler (4 Sekunden). Damit sind Vendor-Checkout, Restore und NET48-Kompilierung in diesem Lauf erfolgreich. Der Smoke-Test erreicht die Logprüfung nach der erfolgreichen Erzeugung und ersten inhaltlichen Prüfung der synthetischen Beispielrechnung mit der Einzel-EXE im temporären Verzeichnis. Danach scheitert die kombinierte Assertion in `Tests/smoke_test.py`, Zeile 101. Ein vollständiger NET48-Smoke-Test ist noch nicht nachgewiesen; Vergleich, offizielle Validierung und Release-Freigabe bleiben offen. NET11-Status aus diesem Log nicht ableitbar. Commit/Laufnummer wurden nicht mitgeliefert.

Ursache im gelieferten Source: Der Test erwartet die großgeschriebene Teilzeichenfolge `Prüfung`, `src/Cli.cs` schreibt jedoch `Lokale Plausibilitätsprüfung, keine offizielle Validierung.`. Die Groß-/Kleinschreibung stimmt nicht überein. Das im übermittelten Traceback sichtbare Ersatzzeichen beweist keinen fehlerhaften Zeichensatz der Logdatei; deren tatsächliche Bytes liegen nicht vor.

Korrektur ausschließlich in `Tests/smoke_test.py`: getrennte Prüfung auf fehlenden BOM, striktes UTF-8-Decoding und die tatsächlich ausgegebene Zeichenfolge `Plausibilitätsprüfung`. Die Prüfung auf unerwünschte Rechnungsdaten bleibt erhalten. Keine Änderung an der EXE, dem Logging, der XML-Erzeugung, den Workflows oder den Freigabebedingungen.

Lokal geprüft: Python-Syntax, Patch-Anwendbarkeit sowie isolierte Log-Assertions mit synthetischen UTF-8-Daten (korrekte Ausgabe akzeptiert; BOM, ungültiges UTF-8, falscher Text und unerwünschte Rechnungsdaten abgelehnt). Kein echter erneuter CLI-/Runner-Test in der Erstellungsumgebung. Nächster Schritt: Testkorrektur einchecken und CI erneut ausführen; verbleibende Fehler je Matrixjob separat untersuchen. Kein Release-Tag.


## Erfolgreicher Referenzlauf und PowerShell-Testmigration

Der Projektverantwortliche hat [CI-Lauf 50791306201](https://github.com/Delapro/DlpXRechnung/actions/runs/50791306201) als erfolgreich gemeldet. Gemeldete Artefakte: `net48-dist`, `validation-reports`, `xml-net11.0`, `xml-net48`. Damit liegt nach seiner Rückmeldung ein erfolgreicher NET48-/NET11-Build-, Test- und Validierungslauf der bisherigen Python-Testfassung vor. Die vollständigen Logs und Artefakte waren hier nicht unabhängig abrufbar. Dieser Referenzlauf ist kein Nachweis für den geänderten Test-Harness und keine fachliche Produktivfreigabe.

Auf Wunsch des Projektverantwortlichen werden die beiden Python-Tests vollständig durch native PowerShell-7-Skripte ersetzt (`SmokeTest.ps1`, `CompareResults.ps1`, gemeinsame `TestHelpers.ps1` und zusätzlicher Regressionstest `TestCompareResults.ps1`). Die bisherigen 11 Rechnungsvarianten, CLI-/Negativtests, strikten Zeichensatz-, Datenschutz-, Betrags- und Einzel-EXE-Prüfungen bleiben vorgesehen. Der XML-Vergleich prüft weiterhin Element-/Attributnamen einschließlich Namespace, Reihenfolge und relevante Texte, nicht XML-Präfixe/Einrückung. `Build.ps1` und CI rufen nur PowerShell auf; `setup-python` und die beiden alten `.py`-Dateien entfallen. Kein Pester oder anderes PowerShell-Zusatzmodul nötig.

Eigene Workflows erhalten Job-Zusammenfassungen, dynamische Artefaktbäume, direkte Upload-Links, Validierungszahlen und einen abschließenden CI-Übersichtsjob; die Erklärung steht in `docs/Workflows.md`. Keine Änderungen an C#-Source, Fixture, Validatoren, Versionspins, Release-Gates oder PDF-Verarbeitung. Die AGENTS.md dokumentiert die dauerhaften Vorgaben zu PowerShell und Zusammenfassungen; keine temporären lokalen Git-Pfade darin.

Prüfstatus dieser Änderung: statischer Abgleich der alten/neuen Testfälle, YAML-Parsing, Patch-/ZIP-Prüfung und Kontrolle der unveränderten C#-Dateien. Kein `pwsh` oder `dotnet` in der Erstellungsumgebung, daher keine tatsächliche PowerShell-Ausführung, C#-Kompilierung oder neue GitHub-CI/Validierung nach der Migration. Nächster Schritt: beide Runner erneut ausführen, insbesondere CLI-Test, Comparator-Regressionsfälle, Validierung und Darstellung der Job-Summaries kontrollieren. Kein Release-Tag allein auf Grundlage des alten grünen Laufs.


## Kompakte CI-Job-Zusammenfassungen

Der Projektverantwortliche hat eine gerenderte NET48-Zusammenfassung mit Status `success`, dem Distributionsartefakt (4 Dateien) und `xml-net48` (12 Dateien) gezeigt. Dies belegt die Darstellung dieses Jobs nach der PowerShell-Migration; daraus allein lässt sich kein vollständiger erfolgreicher CI-/Validierungslauf ableiten.

Auf Wunsch: Kopfzeile und Artefakt-Kurzinfos in kompakten HTML-Tabellen, Verzeichnisbäume weiterhin separat und aufklappbar, `net48-dist` zuerst, CI-Dokumentationslinks einheitlich `Workflow-Infos`. Keine Änderungen an Testfällen, Build-/Validierungslogik, Artefakt-Uploads oder Release-Gates. YAML und Diff statisch geprüft; tatsächliche PowerShell-Ausführung und GitHub-Darstellung der neuen Fassung noch zu prüfen. Grundlage ist die zuletzt gelieferte PowerShell-/Summary-Fassung (Remote-Dateien waren nicht abrufbar).

## Lizenzexport, Einzel-EXE-Artefakt und Build-Kennung – 21.12.2026

Der Projektverantwortliche hat die kompaktere CI-Zusammenfassung als passend bestätigt. Neue Vorgabe: CI-Artefakt `net48-dist` nur mit EXE, offizielles Release-ZIP weiterhin mit den drei Lizenzdateien, die beim Release aus der bereits getesteten EXE exportiert werden. `--licenses` zeigt die eingebetteten Texte; `--export-licenses [PATH]` exportiert die drei Originaldateien bytegenau (kein Überschreiben). Die echte Build-Kennung (`net48`/`net11.0`) ist in Hilfe, Version, regulärer Konsole, Fehlern und Logs sichtbar; `--quiet` bleibt unverändert. Build-Metadaten sind nicht mit der CLR-Version zu verwechseln. Keine Änderung der AVX-Datenermittlung, der 11 XML-Varianten, Validator-Pins, NET11-Auslieferung oder PDF-Zuständigkeit.

Die nativen PowerShell-Smoke-Tests prüfen die Build-Kennung, beide Exportvarianten, die vollständige Textausgabe, SHA256-Gleichheit mit den Originaldateien im CI, Kollisionen und fehlerhafte Optionen. Die Release-Verpackung verwendet den Export der schon getesteten EXE; bei fehlenden Dateien oder Fehlercode keine Veröffentlichung. Die projektweite Fremdlizenzprüfung vor endgültiger Distribution bleibt offen. Grundlage ist die zuletzt gelieferte Projektfassung einschließlich Compact-Summary-Fix; Remote-Dateien konnten nicht abgerufen werden. Statische XML-/YAML-/Diff-Prüfung; erneute Kompilierung, PowerShell-Tests, tatsächlicher Lizenzexport und Release-Lauf stehen aus. Kein Release-Tag allein wegen dieser Änderung setzen.


## Experimentelle NET48-Verpackung mit ILRepack

Der Projektverantwortliche meldete eine Download-Sicherheitswarnung in Chrome für ein neues CI-Artefakt. Ursache und Erkennungsname sind nicht geklärt; keine Aussage über einen tatsächlichen Befall oder Fehlalarm. CodeSigning ist für echte Releases vorgesehen, nicht für CI-/Diagnose-Builds; der Signierprozess ist noch nicht implementiert. Auf Wunsch wird ILRepack als alternative reguläre Assembly-Zusammenführung untersucht. Keine Änderung der Standardverpackung und keine Freigabe aufgrund eines Diagnoseergebnisses.

Neu: manueller Windows-Workflow `diagnose-ilrepack.yml`, `build/Test-ILRepack.ps1`, Tool-Pin 2.0.48. Die opt-in MSBuild-Einstellung `DlpUseEmbeddedDependencies=false` deaktiviert die bisherigen DLL-Ressourcen und den Resolver ausschließlich für den alternativen Build. `Build.ps1 -SkipDistribution` ermöglicht den normalen Vergleichsbuild ohne `dist/` zu ändern; `Validate.ps1 -Frameworks net48` prüft die gemergten XMLs, der Standard bleibt beide Zielframeworks. Vorgesehen sind PE-Metadatenkontrolle, identische PowerShell-Smoke-Tests, Lizenzexport, semantischer XML-Vergleich und gepinnte Validatoren. Nur Nachweise als CI-Artefakt, keine experimentelle EXE im Release. Die bestehende CI- und Release-YAML bleibt unverändert. NET11 und Fachlogik bleiben unverändert.

Grundlage: zuletzt gelieferte Lizenzexport-/Build-Kennungsfassung, inklusive früherer Patches. Der Remote-Stand und die Chrome-Warnung wurden nicht unabhängig verifiziert. Statische Patch-/XML-/YAML-Prüfung; PowerShell, .NET, ILRepack und Validatoren konnten in der Erstellungsumgebung nicht ausgeführt werden. Nächster Schritt: normale CI und manuelle Diagnose auf GitHub prüfen, Merge-/Validierungsberichte auswerten, Sicherheits- und Lizenzfragen getrennt klären. Keine Produktivumstellung ohne ausdrückliche Entscheidung.


## Reguläre NET48-Verpackung mit ILRepack – 21.12.2026

Entscheidung des Projektverantwortlichen: ILRepack übernehmen; temporäre Diagnose entfernen. Erfolgreicher Diagnose-Lauf [50813357103](https://github.com/Delapro/DlpXRechnung/actions/runs/50813357103), anhand des hochgeladenen `ilrepack-diagnostics.zip` ausgewertet. Computerhof-Commit `e5da05634d3028c0626c4dd6208d81c5c5d36094`, ILRepack 2.0.48, DlpXRechnung 1.0.2. Baseline 442368 B, Merge 430592 B; alle elf XMLs und Manifest bytegleich. 9 Mustang- und 2 KoSIT-Validierungen gültig (Mustang-Hinweise in acht ZUGFeRD-Fällen, insgesamt 18; keine Ablehnung). Merge-Log ohne gemeldete Warnungen; externe Assembly-Referenzen nur mscorlib, System.Xml, System.Xml.Linq, System.Core, System. Lizenzressourcen und isolierte Smoke-Tests laut Merge-Bericht erfolgreich. Die Chrome-Warnung bleibt ungeklärt; Diagnoseartefakt enthielt keine EXE.

Neuer Source-Kandidat: `Build.ps1` kompiliert NET48 in einem frischen temporären Verzeichnis, `build/Merge-Net48.ps1` verwendet die erfolgreich erprobten ILRepack-Argumente und PE-Prüfungen (zusätzlich Prüfung sämtlicher verbleibender Referenzen gegen die Framework-Referenzassemblies). Keine DLL-Ressourcen oder eigener Resolver mehr. Die regulären Smoke-Tests prüfen die gemergte EXE, danach wird genau diese Datei nach `dist/` übernommen. `diagnose-ilrepack.yml` und `build/Test-ILRepack.ps1` sind entfernt. CI-Summary und Dokumentation angepasst. NET11, Lizenzexport, Rechnungsdatenzuordnung, Testfälle, Validator-Pins, Release-Gates und separate Syncfusion-PDF-Verarbeitung unverändert. CodeSigning bleibt für das wirkliche Release vorgesehen, ist aber noch nicht implementiert.

Der neue reguläre Build ist noch nicht auf GitHub gelaufen. Basis ist die rekonstruierte zuletzt gelieferte Diagnosefassung; aktueller Remote-Commit nicht unabhängig verifiziert. Projekt-XML, YAML und die unveränderte Fachlogik statisch geprüft; keine lokale .NET-/PowerShell-Laufzeit verfügbar. Nächster Schritt: reguläre CI auf beiden Plattformen, PE-Prüfung, isolierte EXE-Tests, XML-Vergleich/Validierung und Ergebnis `net48-dist` prüfen. Bei erneuter Sicherheitswarnung die Ursache separat untersuchen; keine Warnung umgehen. Noch keine Produktivfreigabe.

## Temporärer Vergleich ZIP und Einzeldatei – 21.12.2026

Der Projektverantwortliche meldet weiterhin eine Downloadblockierung nach der regulären ILRepack-Integration. Der Windows-Schutzverlauf zeigt die EXE im ZIP als Trojaner (Quarantäne fehlgeschlagen); genaue Erkennung und Ursache sind weiterhin ungeklärt. Auf Wunsch zusätzlich direkter Upload derselben getesteten NET48-EXE via `archive: false` außerhalb von Tags. Bestehendes `net48-dist`, Release-Job, Source, Build und Pflichtprüfungen unverändert. SHA256 der EXE in der Build-Summary. Nur Diagnose; keine Umgehung von Sicherheitswarnungen oder Produktivfreigabe. Statische YAML-/Diff-Prüfung, tatsächlicher GitHub-Lauf ausstehend. Grundlage: zuletzt gelieferte ILRepack-Integrationsfassung, Remote-Stand nicht unabhängig geprüft.

## Lokaler Repository-Export und ergänzte Prüfnachweise – 21.12.2026

Bezugsstand: lokaler Branch `main`, HEAD `d467fbabe69dfc386426bf0aab7be051745a3073` (Add temporary direct EXE artifact without ZIP container), Export 21.12.2026 um 16:48 Uhr MEZ. Lokale Referenz `origin/main`: ahead/behind 0/0; kein Fetch, daher kein Beleg für den neuesten Remote-Stand. Einzige im exportierten Git-Status genannte lokale Änderung: untracked `Export-RepositorySnapshot.ps1`. Der gelieferte Arbeitsstand ist die technische Grundlage dieser Dokumentationsänderung.

### CI und Sicherheitsbefunde

- Im bisherigen Chat wurden reguläre CI #11 ([50827653753](https://github.com/Delapro/DlpXRechnung/actions/runs/50827653753)) und CodeQL #11 für `d467fba` als erfolgreich beschrieben, mit fünf CI-Artefakten (`net48-dist`, `xml-net48`, `xml-net11.0`, `validation-reports`, `DlpXRechnung.exe`). Der erneute Abruf der GitHub-Seiten scheiterte; der lokale Export enthält keine Job-Logs, Validatorberichte, CodeQL-Befunde oder Artefaktdateien. Diese frühere Auswertung ist nicht erneut unabhängig bestätigt. Für die reguläre CI bleiben konkrete Einzelassertionen, Validierungsergebnisse und die Zuordnung des EXE-Hashes zur Build-Summary zu prüfen. Der bereits dokumentierte Diagnose-Lauf 50813357103 bleibt ein separater historischer Nachweis.
- Der Projektverantwortliche hat zwei Screenshots zur lokal heruntergeladenen `DlpXRechnung.exe` bereitgestellt: VirusTotal zeigt am 21.12.2026 **0/68 Erkennungen**, Dateigröße 420,50 KB; die lokale SHA-256-Ausgabe stimmt mit dem dort angezeigten Hash überein: `c7f90b275a32d3b46b514f29969d7781da8defe95b8bd2f9b8e5a1995bf17543`. [VirusTotal-Bericht](https://www.virustotal.com/gui/file/c7f90b275a32d3b46b514f29969d7781da8defe95b8bd2f9b8e5a1995bf17543). Befund anhand der Screenshots, nicht durch eigenen EXE-Scan oder erneuten Abruf des Berichts. Keine lokalen Pfade oder Benutzernamen übernommen.
- Die zuvor gemeldeten Chrome-/Windows-Defender-Warnungen bleiben historische Sicherheitsbefunde; das positive VirusTotal-Ergebnis bezieht sich ausschließlich auf die Datei mit dem genannten Hash. Die ursprüngliche Erkennung, die Hash-Gleichheit mit dem zuvor blockierten ZIP-Inhalt und der CI-Build-Summary sowie ein erneuter lokaler Defender-Scan sind nicht belegt. Kein Nachweis eines Fehlalarms, keine Aufhebung der Warnungen und keine Produktivfreigabe. Der temporäre direkte EXE-Upload bleibt bis zur gesonderten Entscheidung unverändert.

### Exportwerkzeug

`Export-RepositorySnapshot.ps1` im Repository-Hauptverzeichnis als lokales Entwicklungswerkzeug aufnehmen. Keine Änderung des gelieferten Scripts: Es ist bytegleich mit der zuvor abgestimmten Fassung. Verwendung und Grenzen siehe [Workflows.md](Workflows.md#lokaler-repository-export-für-chat-wechsel). Git-Log mit Betreffzeilen, Status, Diff-Statistiken und Ausschlussliste bleiben bewusst vollständig. Der vollständige Ausgabeort erscheint nur lokal in der Konsole; keine eigens erzeugte absolute Repository-Pfad-Angabe im ZIP.

| Prüfung | Ergebnis |
|---|---|
| Praktischer Export auf dem Rechner des Projektverantwortlichen | Erfolgreich nach vorliegendem ZIP; PowerShell 7.6.11, Git 2.56.1.windows.2 |
| ZIP-Integrität aller Einträge (CRC), eindeutige relative Eintragsnamen | Erfolgreich in der Auswertungsumgebung |
| Manifest gegen ZIP-Nutzdateien und unkomprimierte Größen | 39/39 passend, 222178 Bytes; 4 Metadateneinträge, 0 ausgeschlossene Git-Kandidaten |
| Generierte Metadaten | Kein `Local path:`-Feld, keine Treffer auf geprüfte absolute Windows-Benutzer-/Temp-Pfadmuster; kein umfassender Geheimnisscan |
| Ausschluss-, Fehler- und Konkurrenzfälle; weiterer Lauf unter Windows/Linux | Nicht separat ausgeführt; der vorliegende Export hatte keine ausgeschlossenen Kandidaten |
| Eigene PowerShell-/C#-Ausführung oder neue CI | Nicht ausgeführt; `pwsh` und `dotnet` fehlen, GitHub-Logs nicht abrufbar |

Keine Änderungen an C#-Source, Transferformat, Build, Tests, Validator-Pins oder CI-/Release-Logik. Nächster Schritt: Exportwerkzeug und Dokumentationsänderungen im lokalen Git prüfen/einchecken, reguläre CI für den neuen Commit kontrollieren. Für die getrennte Sicherheitsdiagnose den EXE-Hash mit der NET48-Build-Summary vergleichen und die ursprüngliche Defender-/Chrome-Erkennung dokumentieren, soweit verfügbar. Fachliche DeLaPro-Abnahme, Lizenz-/NOTICE-Prüfung, Lockfile- und Signierpunkte bleiben offen; kein Release-Tag.

## Zeilenenden und lokale Git-Übernahme – 21.12.2026

Der Projektverantwortliche meldet LF/CRLF-Warnungen beim Hinzufügen der Markdown-Dokumentation. `.gitattributes` legt nun LF für automatisch als Text erkannte Dateien fest; die vorhandenen expliziten Regeln für C#, PowerShell und YAML bleiben erhalten. Die Windows-1252-/CRLF-Fixture `Tests/sample.transfer.xml` bleibt ausdrücklich von der Umwandlung ausgenommen (`-text !eol`). Keine globale Änderung von `core.autocrlf`. `AGENTS.md` dokumentiert außerdem die vereinbarte lokale Git-Befehlsfolge einschließlich einleitendem Kommentar `# Repository aktualisieren` und abschließendem Kommentar `# Push erfolgreich?`. Der einleitende Kommentar wurde nach Rückmeldung des Projektverantwortlichen ergänzt, da der abschließende Kommentar beim nächsten Einfügevorgang noch unbestätigt in der PowerShell-Eingabezeile stehen kann. Die Dokumentationsänderung wurde statisch geprüft; ein erneuter interaktiver Copy-and-Paste-Test wurde nicht durchgeführt.

- Basis: lokaler Export mit HEAD `d467fbabe69dfc386426bf0aab7be051745a3073`, ergänzt um das danach gelieferte Export-Integrationspaket. Neuer Remote-Commit und aktueller CI-Stand nicht unabhängig bestätigt.
- In einem temporären Git-Testrepository (Git 2.47.3, `core.autocrlf=true`) geprüft: LF-Checkout repräsentativer Source-, Script-, Projekt- und Dokumentationsdateien; CRLF-Markdown wird beim Add normalisiert; Binärprobe und Originalbytes der Testfixture bleiben unverändert. Kontroll-Renormalisierung der bisherigen Basis erzeugte außer `.gitattributes` und der geänderten `AGENTS.md` keine weiteren Änderungen. Keine Renormalisierung im produktiven Repository erforderlich für die geprüfte Basis.
- Keine Änderung am Konverter, den Testdaten, Build- oder CI-Workflows. Windows-Checkout im tatsächlichen Repository und neue CI nicht ausgeführt. Nächster Schritt: die drei Dateien übernehmen, committen und reguläre CI kontrollieren. Die übrigen offenen fachlichen und Sicherheitsprüfungen bleiben unverändert.

## AVX-Schnittstellenerweiterungen – 22.12.2026

Basis: lokaler Export `main` / `d467fbabe69dfc386426bf0aab7be051745a3073` vom 21.12.2026 einschließlich der danach gelieferten Integrationspakete für Repository-Export, LF und Git-Kommentar-Konvention. Die späteren tatsächlichen Commit-Hashes und gegebenenfalls weitere lokale Änderungen sind nicht verifiziert. Die am 22.12.2026 erneut abrufbaren öffentlichen Workflow-Historien [CI](https://github.com/Delapro/DlpXRechnung/actions/workflows/ci.yml) und [CodeQL](https://github.com/Delapro/DlpXRechnung/actions/workflows/codeql.yml) zeigen jeweils Lauf #11 für `d467fba` am 21.12.2026 als erfolgreich. Das ist der jüngste hier sichtbare Lauf, nicht zwingend der jüngste tatsächlich existierende. Vollständige aktuelle Logs, Artefakte und neuerer Remote-Source fehlen. Der historische ILRepack-Nachweis bleibt unverändert. Keine neue Sicherheitsbewertung.

Aktualisierte AVX-Referenz: zuletzt am 22.12.2026 gelieferte AVX_MAIN-Fassung; Vergleich mit der Vorgängerfassung und dem zuvor gelieferten DeLaPro-Source einschließlich Rabattberechnung. AVX liefert PaymentTerms aus AVD_KondVer, TaxCategory, TaxExemptionReason, den Auftragssteuersatz je Position und ein logisch serialisiertes IsDocumentAllowance. APD_GetRabatt speichert Menge -1, Rabatt-Einzelpreis und negativen Gesamtpreis; keine Neuberechnung anhand des im Beschreibungstext stehenden Prozentsatzes. Die aktuelle Implementierung von AVD_KondVer selbst und ein neuerer vollständiger AVD_MAIN-Source liegen nicht vor. Der proprietäre Source und reale Rechnungsdaten werden nicht ins öffentliche Repository übernommen.

Neuer Source-Kandidat: PaymentTerms als BT-20-Freitext ergänzend zur unveränderten Skontologik; markierte Rabattzeilen mit plausibler Menge -1, nichtnegativem Einzelpreis und nichtpositivem GPreis werden als einzelne BG-20-Nachlässe ausgegeben (Nullbetrag als Notiz), die Kopfsummen bleiben maßgeblich. Fehlerhafte/mehrdeutige Kennzeichen, Vorzeichen, Gründe, Steuer- oder Betragswerte führen zu einem Datenfehler. Keine Ableitung der Rabattbasis oder des Prozentsatzes aus Beschreibungstexten. Die bestehenden Kategorien S/Z/E bleiben; weitere Steuerkategorien und umgekehrte Rabattvorzeichen bleiben fachlich offen. Bibliotheks-API AddTradeAllowance und CII-2.3-Writer anhand des veröffentlichten Computerhof-Tags [v18.3.0](https://github.com/Computerhof/ZUGFeRD-csharp-maintained/releases/tag/v18.3.0) (e5da056) eingesehen; vollständiger gepinnter Checkout und 2.0-Writer nicht verfügbar. Keine Abhängigkeitsänderung. Kontroll-Lesen zusätzlich für Dokumentennachlässe und mitgelieferte Zahlungsbedingungen. CLI, Transferformat-Version 1.0, ursprüngliche Windows-1252-/CRLF-Fixture, Build-/Workflow-YAML und Release-Gates unverändert.

Testkatalog: bisherige 11 positive XML-Varianten bleiben bestehen; 10 neue synthetische Varianten (21 insgesamt pro Zielframework). BT-20 mit Skonto, ohne Skonto und leer; XML-Sonderzeichen und Zeilenumbruch; Einzel-/Mehrfachnachlass in EN16931, XRechnung, ZUGFeRD 2.0 und Extended; Steuerkategorien E und Z mit Nachlässen; Nullnachlass. Zusätzliche Negativfälle einschließlich ungültigem Nachlasskennzeichen, positivem Rabattbetrag, fehlendem Grund, falscher Steuer, widersprüchlichem Einzel-/Gesamtpreis bzw. Kopfwert, reservierter Skontozeile im BT-20-Freitext und E ohne Befreiungsgrund; Exitcode 3 und Erhaltung des bestehenden Ziels vorgesehen. Alle neuen positiven XMLs werden über das vorhandene Manifest an den plattformübergreifenden Vergleich und die offiziellen Validatoren weitergegeben. Erwartete Werte im Testcode sind synthetisch, keine nachgewiesenen Ausgabedateien.

Prüfstatus: statischer Source-/API-Abgleich, Kontrolle der Testvarianten und synthetischen Summen, LF-/UTF-8-Prüfung, Git-Diff-/Patch-Anwendbarkeitsprüfung und ZIP-Integritätskontrolle. Kein lokaler C#-Compiler, dotnet oder pwsh verfügbar; keine C#-Kompilierung, PowerShell-Parser-/Laufzeitprüfung, Erzeugung der neuen Rechnungs-XMLs oder Mustang-/KoSIT-Validierung durchgeführt. Nächster Schritt: reguläre CI für den neuen Commit ausführen, alle 21 Rechnungsvarianten je Plattform und die Negativtests bestätigen, danach tatsächlich von AVX erzeugte Transfer-XML und gedruckte Rechnung vergleichen. Verkäufer-Platzhalter und die fehlende nachgewiesene AVD-Anbindung bleiben gesonderte Integrationspunkte. Kein Release-Tag oder Produktivfreigabe.
