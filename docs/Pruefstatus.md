# Prüfstatus des gelieferten Source-Kandidaten

Stand 21.12.2026.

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
