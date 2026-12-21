# Prüfstatus des gelieferten Source-Kandidaten

Stand 21.12.2026.

Durchgeführt: XML-Parsing von csproj, NuGet.Config und Original-Testfixture; JSON- und YAML-Parsing der Konfigurationen; Python-Syntaxprüfung; Test des plattformübergreifenden XML-Vergleichers mit gleichwertigen und absichtlich unterschiedlichen XML-Dokumenten; bytegenauer Vergleich von Transfer.cs, InvoiceBuilder.cs und sample.transfer.xml mit der vorherigen XML-only-Fassung; Kontrolle des AVD-Aufrufs (zwei Positionsargumente, separate EMBDXREC.BAT).

Nicht durchgeführt: C#-Kompilierung, PowerShell-Ausführung, tatsächliche Actions-Läufe, vollständiger NuGet-Restore, Einzel-EXE-Test, Linux-Laufzeit, Mustang/KoSIT-Validierung. In der Erstellungsumgebung sind weder dotnet noch pwsh verfügbar; GitHub ist nicht direkt per Git erreichbar. Die GitHub-Referenzen wurden anhand der öffentlichen Repository- und Release-Seiten festgelegt. Die erste CI muss alle oben genannten Laufzeittests nachweisen; es wird keine EXE mitgeliefert und keine Freigabe behauptet.

Die GitHub-Workflows wurden syntaktisch als YAML geprüft, nicht auf GitHub ausgeführt. CodeQL ist unabhängig vom Release-Gate. Ein NuGet-Lockfile kann nach dem ersten erfolgreichen Restore erzeugt und eingecheckt werden. Der vollständige Apache-Lizenztext liegt bei; der Build sammelt Fremdlizenzen und NOTICE-Dateien. Der im NOTICE vorgeschlagene Rechteinhaber ist vor Veröffentlichung zu bestätigen.
