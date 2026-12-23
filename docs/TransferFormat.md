# Transferformat und DeLaPro-Integration

## 3. Integration in DeLaPro

Bezugsstand: AVX_MAIN.PRG aus dem Dezember-Branch und die am 22.12.2026 gelieferte aktualisierte Fassung. Der am 22.12.2026 gelieferte DeLaPro-Source enthält den synchronen EXE-Aufruf in AVD_ERechnungExport mittels SwapRunEXE sowie die Prüfung der Ergebnisdatei auf Existenz und Größe. Die numerische Exitcode-Auswertung und die Mock-/Anhangsanbindung sind in diesem Bezugsstand noch nicht implementiert; kein Laufzeitnachweis. Der verbindliche CLI-Aufruf für die vorgesehene Anbindung lautet:

```bat
DlpXRechnung.exe "Beleg.transfer.xml" "Beleg.xml"
```

Für ZUGFeRD erzeugt DeLaPro separat das Rechnungs-PDF und ruft anschließend wie bisher die Originalskripte aus der bestehenden DeLaPro-Installation auf:

```bat
EMBDXREC.BAT "Beleg.pdf" "Beleg.xml" EN16931 "Beleg.pdf.ZUGFERD.OK"
```

Profilparameter: EN16931, EXTENDED oder XRECHNUNG entsprechend der aufgelösten AVX-Einstellung. EMBDXREC.PS1 übernimmt mit Syncfusion die PDF/A-3b-Konvertierung, XML-Einbettung, Metadaten, PDF-Austausch und OK-Marker. XRechnung als reines XML benötigt keinen PDF-Einbettungsschritt. Die bestehenden Dateien `EMBDXREC.BAT` und `EMBDXREC.PS1` bleiben unverändert. Sie sind nicht Bestandteil dieses Repositorys. Die Fehlerprüfung in AVD (XML-Dateiexistenz und Größe, OK-Marker für ZUGFeRD) bleibt bestehen.

Grenze der vorhandenen Skripte: EMBDXREC.PS1 setzt fest `ZugferdVersion::FacturX`, Dateiname `factur-x.xml` bzw. `xrechnung.xml` und den übergebenen Konformitätslevel. Die Standardversion wird nicht übergeben. Die EXE erlaubt weiterhin die XML-Writer-Versionen 2.0 und 2.3; daraus folgt keine garantierte Konformität der jeweiligen fertigen Hybrid-PDF. Insbesondere 2.0 und die Zuordnung von XRECHNUNG-Profil/Metadaten müssen mit der konkreten Syncfusion-Version und passenden Validatoren geprüft werden. Keine Änderung der Skripte in diesem Projekt.

### Mock-Modus für DelaproAutomate (ausschließlich Integrationstests)

Dieselbe EXE/DLL enthält den produktiven Konverter und den optionalen Mock. Nur die Kombination aus explizitem `--mock` und der exakt auf `1` gesetzten Prozessumgebungsvariable `DLPXRECHNUNG_ALLOW_MOCK` erlaubt den Mock. Ohne Freigabe: Exitcode 2, keine Änderung der Ziel-XML. Die Variable allein aktiviert keinen Mock. Nicht dauerhaft im Benutzer-/Systemprofil setzen, nicht in produktiven Aufrufen oder mit realen Rechnungsdaten verwenden. Die Freigabe ist ein Schutz vor versehentlicher Nutzung, keine Authentifizierung oder Sicherheitsgrenze gegenüber einem absichtlich handelnden Aufrufer.

```powershell
# Ausschließlich im isolierten Testarbeitsverzeichnis ausführen
$oldMock = [Environment]::GetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', 'Process')
try {
    $env:DLPXRECHNUNG_ALLOW_MOCK = '1'
    & .\DlpXRechnung.exe 'Beleg.transfer.xml' 'Beleg.xml' --mock
    $mockResult = $LASTEXITCODE
    & .\DlpXRechnung.exe 'Beleg.transfer.xml' 'Beleg.xml' --mock --mock-exitcode 5
    $errorResult = $LASTEXITCODE
} finally {
    [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', $oldMock, 'Process')
}
# Ergebnisse: $mockResult und $errorResult prüfen
```

NET11: dieselben Optionen mit `dotnet DlpXRechnung.dll`. DelaproAutomate soll die Freigabe nach Möglichkeit direkt in der Umgebung des Test-Kindprozesses setzen (bzw. in der Test-DeLaPro-Instanz, wenn diese die EXE startet). `--mock` wird nur durch den ausdrücklich aktivierten Testpfad des Aufrufers angehängt. Eine Freigabe darf nicht in eine produktive Konfiguration übernommen werden.

| `--mock-exitcode N` | Bedeutung |
|---|---|
| 0 (Standard, auch explizit zulässig) | Erfolg, minimale Mock-XML erzeugen |
| 2 | Simulierter Kommandozeilenfehler |
| 3 | Simulierter Daten-/XML-/ExportSettings-Fehler |
| 4 | Simulierter Datei-/I/O-Fehler |
| 5 | Simulierter Generatorfehler |

Die Option ist ausschließlich mit `--mock` erlaubt, höchstens einmal. Andere Werte (einschließlich 1), fehlende oder nichtnumerische Werte führen zu Exitcode 2. Die vorhandenen Dateipfad-, Options- und Logregeln gelten unverändert. Nach Freigabe wird die Eingabe mit `Transfer.Load` (sicherer XML-Reader, Encoding, Wurzel/Version), `ExportSettings.Read` (unterstützte Optionen) sowie `Transfer.Section`, `Required` und `Date` geprüft: genau je ein Abschnitt Head, Seller, Buyer, Payment, Totals, Taxes und Lines, Rechnungsnummer und gültiges Rechnungsdatum, mindestens ein Line-Element und keine anderen Kindelemente in Lines. Keine vollständige Pflichtfeld-, Summen-, Bankdaten- oder fachliche Validierung. Patient/Meta werden nicht ausgewertet. Reale CLI-/Eingabe-/Logfehler gehen einer Fehlersimulation vor; bei nicht lesbarer Eingabe gilt z.B. 4 statt eines angeforderten 5. Bei einem simulierten Fehler erfolgt bewusst kein Schreibversuch auf das Ausgabeziel (auch keine Prüfung seiner Schreibbarkeit). Bei Erfolg gelten die reguläre temporäre Dateierzeugung und atomare Ersetzung; reale I/O-Fehler werden wie bisher gemeldet.

Erfolgsausgabe (UTF-8 ohne BOM, XML-Deklaration, keine Rechnungsdaten):

```xml
<?xml version="1.0" encoding="utf-8"?>
<DlpXRechnungMock version="1.0" mock="true" />
```

Diese XML ist **keine E-Rechnung**, darf nicht versendet, in produktive PDFs eingebettet oder in produktive Archive übernommen werden. Bei jedem simulierten Fehler bleibt eine vorhandene Ziel-XML bytegleich erhalten; eine fehlende wird nicht erzeugt. Deshalb zuerst den Exitcode prüfen und niemals allein aus Existenz oder Größe einer alten Datei Erfolg ableiten. Für Fehlerpfadtests ein separates Testziel verwenden und je nach Testfall vor dem Aufruf entfernen oder bewusst als Sentinel anlegen. Bei Mock-Erfolg zusätzlich das Wurzelelement prüfen. Die Warnung `MOCK:` erscheint auf stderr auch mit `--quiet`; reguläre Erfolgsausgabe auf stdout bleibt bei `--quiet` unterdrückt. `--debug`/`--log-file` verwenden das bestehende UTF-8-Log mit Mock-Kennung, simuliertem Exitcode bzw. Erfolg, ohne Rechnungsdaten. Ohne Logoption kein Logfile. Der produktive Aufruf ohne `--mock` bleibt unverändert.

Mock-XMLs sind ausschließlich temporäre Testdateien; sie gehen nicht in das Rechnungsmanifest, den plattformübergreifenden CII-Vergleich oder die offiziellen Validatoren ein. Die echten Rechnungsvarianten und sämtliche CI-/Release-Gates bleiben Pflicht. Weitergehende Validierung (Mustang, KoSIT, veraPDF) bleibt Aufgabe der bestehenden CI bzw. nachgelagerter Module und DelaproAutomate. Kein `--validate`-Modus und keine PDF-Verarbeitung in der EXE.

## 4. Unterstützte ExportSettings

| Format | Profil | Version | Regelwerk |
|---|---|---|---|
| ZUGFERD | AUTO (= EN16931), EN16931, EXTENDED | AUTO (= 2.3), 2.0, 2.3 | AUTO (= EN16931), EN16931 |
| ZUGFERD | XRECHNUNG | AUTO (= 2.3), 2.3 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |
| XRECHNUNG | AUTO (= XRECHNUNG), XRECHNUNG | AUTO (= 3.0), 3.0 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |
| XRECHNUNG | EXTENSION | AUTO (= 3.0), 3.0 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |

Die Versionen bezeichnen die Writer-/Standardfamilie, nicht eine Garantie für jede Unterversion. Computerhof kennt Version1, Version20, Version23. ZUGFeRD 1.0 wird bewusst nicht angeboten (kein EN16931-Format). 2.1, 2.2, 2.3.x, 2.4+, XRechnung 3.0.2 als explizites Bundle usw. werden nicht stillschweigend umgedeutet. Der Fork bietet kein eigenständiges Peppol-Profil; das DeLaPro-Regelwerk PEPPOL wird deshalb mit verständlichem Fehler abgelehnt. Keine UBL- oder Peppol-Netzwerkübermittlung. XRechnung ist CII, nicht UBL. Auch die Auswahl EN16931 oder XRECHNUNG bezeichnet hier lokale Plausibilitätskontrolle und profilbezogene Writer-Ausgabe, **keine vollständige offizielle Schematron-Validierung**. EN16931 als Regelwerk reduziert nicht die Pflichtfelder des XRechnungsprofils. Die von DeLaPro freie Versionseingabe bleibt unverändert.

## 5. AVX-Datenzuordnung und fachliche Grenzen

Die Transfer-XML `DelaproInvoiceTransfer version="1.0"` wird einschließlich der Windows-1252-Deklaration gelesen; Zahlen mit Punkt und vier Nachkommastellen, Datumswerte yyyy-MM-dd. DTD/externe Entitäten sind deaktiviert. Kein neues Transferformat für normale Rechnungen.

| AVX-Abschnitt | Umsetzung |
|---|---|
| ExportSettings | Format, Profil, Version, Regelwerk wie oben |
| Head | Rechnungsnummer, Rechnungsdatum, Währung, Belegart aus UNTDID 1001, BT-10, Lieferdatum; interne Auftragsnummer/Teil als Notiz (nicht als erfundene Käuferbestellung) |
| Seller | Name/Name2, Anschrift, Land, Steueridentifikation, Kontakt, E-Mail, Zahlungskonto |
| Buyer | Kundennummer, Name/Name2, Anschrift, Land, E-Mail; optionale USt-IdNr. |
| Payment | Zahlungsziel, Skontofrist und Skontosätze; optionaler Konditionenvereinbarungstext (PaymentTerms, BT-20); Verkäufer-IBAN für SEPA-Überweisung; Kunden-Bankdaten werden nicht als Zahlungsempfängerkonto missbraucht |
| Totals/Taxes | Kopfwerte unverändert; Kontrolle der Positionen, Steuerbasis, Steuersatz, Steuerbetrag und Endbetrag; kein künstlicher Rundungsausgleich |
| Lines | fortlaufende LineNo, BEL/BEB-Artikelnummer, Text, Menge, Einzel- und Gesamtpreis, Auftragssteuersatz; Einheit C62 als Annahme für Stück/Anzahl; optionale UnitCode; Charge nur Extended/2.3; reine Textzeilen als Notiz; optionales IsDocumentAllowance für BG-20 |
| Patient/Meta | Nicht als Rechnungsdaten übernommen (Datenminimierung); freier Positionstext bleibt jedoch unverändert und kann personenbezogene Daten enthalten. Expliziter ORIGINAL-Anhang enthält auch diese Abschnitte. |

**Vor Freigabe zwingend mit realen Rechnungen prüfen:**

* `AVX_MAIN.PRG` enthält Verkäufer-Platzhalter (Name, Straße, IBAN DE50, Kontakte). Diese müssen durch die tatsächlichen Laborstammdaten ersetzt werden. Die EXE weist Platzhalter/ungültige IBAN zurück. Kein Ersatz durch fiktive Daten. Die Zuordnung Rechnungsdatum=Auftrag->Datum und Lieferdatum=LieferTerm ist bereits in AVX enthalten und dort fachlich zu bestätigen.
* Kopfsteuer wird gemäß der vorhandenen AVD-Rechnungsberechnung aus Auftrag->MwSt übernommen. Bei abweichenden Positionssteuersätzen erscheint ein Hinweis. Echte gemischt besteuerte Rechnungen werden nicht automatisch abgebildet. Beträge müssen mit dem gedruckten Beleg übereinstimmen. Positionseinheiten, Vorzeichen bei Storno, Preise und Textzeilen fachlich prüfen. Kein selbständiges Neuberechnen oder Erfinden von Rabatten.
* Unterschiedliches Leistungs-/Materialskonto lässt sich aus `PriceType` nicht ableiten (DeLaPro-Preisart, keine Materialklassifikation). Die gleich hohen Sätze werden als Skonto auf den Rechnungsbetrag ausgegeben; bei unterschiedlichen Sätzen sind die optionalen Bruttobasen erforderlich. Ob das mit den konkreten AVD-Skontobasen übereinstimmt, muss geprüft werden.
* Bei XRechnung werden E-Mail-Adressen als elektronische Adressen (EM) und Verkäuferkontakt, BT-10 und Geschäftsprozesskennung verlangt. AVX übernimmt die Leitweg-ID-Pflichtprüfung; diese Information selbst ist in der Transfer-XML nicht enthalten. Mehrere E-Mail-Adressen sind nicht automatisch als eine elektronische Adresse verwendbar.
* Für Belegarten 381/384 wird eine echte Ursprungsrechnungsreferenz verlangt; DeLaPro liefert sie bisher nicht. Dies ist eine konservative Entscheidung des Konverters (auch bei 381); bei einer unabhängigen Gutschrift wäre die fachliche Regel separat festzulegen. Vorzeichen werden nicht pauschal umgedreht. Die bestehende Schnittstelle erlaubt keine eindeutige Abbildung von Storno/Gutschrift in jedem Fall.
* Für 0% Umsatzsteuer kann nicht automatisch zwischen Nullsteuersatz, Steuerbefreiung, Reverse Charge usw. unterschieden werden. Explizites Z oder E ist erforderlich. Andere Steuerkategorien noch nicht implementiert.
* SEPA-Überweisung (Zahlungsart 58) ist die Annahme, weil keine SEPA-Gläubiger-ID oder Mandatsreferenz geliefert wird. Lastschrift, Vorauszahlungen, Zahlungsabzüge, Sammelrechnung über mehrere Teilaufträge und sonstige Sonderfälle müssen bei Bedarf im AVX-Vertrag ausdrücklich ergänzt werden. Keine ungeprüfte Produktivfreigabe.

### Erweiterungen der AVX-Ausgabe vom 22.12.2026

Die folgenden Felder bleiben optional für ältere Transferdateien. Formatversion 1.0, Zeichensatz und Aufrufsyntax ändern sich nicht.

| Feld | Verarbeitung |
|---|---|
| `Payment/PaymentTerms` | Konditionenvereinbarungstext aus AVD_KondVer für BT-20. Fehlend oder leer: bisheriges Verhalten. Freitext vor den vorhandenen Skontozeilen, getrennt durch LF; XML-Sonderzeichen durch den Writer maskieren. Bei XRechnung bleiben mit `#` beginnende Zeilen der strukturierten Skontologik vorbehalten. Solche Zeilen im Freitext werden mit Exitcode 3 abgelehnt; keine doppelten maschinenlesbaren Skontoangaben. Fälligkeit, Skontosätze und Bruttobasen bleiben unverändert. |
| `Taxes/TaxCategory`, `Taxes/TaxExemptionReason` | AVX liefert beide Felder nun tatsächlich. Bestehende Unterstützung S/Z/E bleibt, E erfordert einen Befreiungsgrund. Andere Steuerkategorien werden weiterhin abgelehnt. |
| `Line/VatRate` | AVX liefert nun den Auftragssteuersatz. Die bisherige Kopfsteuerlogik bleibt unverändert. |
| `Line/IsDocumentAllowance` | AVX serialisiert true/false (Rabattpositionen). Fehlend oder false: bisherige Positionsverarbeitung. true: separater Dokumentennachlass BG-20 statt Rechnungsposition. Andere Werte sind Datenfehler. |

**Dokumentennachlässe:** Der vorhandene DeLaPro-Rabattcode speichert Menge -1, Einzelpreis als Rabattbetrag und einen negativen Gesamtpreis. Der Konverter verlangt bei markierten Zeilen Menge -1, nichtnegativen Einzelpreis, nichtpositiven Gesamtpreis, einen nichtleeren Positionsbeschreibungstext, den Auftragssteuersatz und die bisherige Mengen-/Preis-Plausibilität. Ein Betrag von 0 wird als Notiz ohne finanziellen Nachlass übernommen. Bei nicht plausiblen Vorzeichen (z. B. umgekehrten Rabatten in Storno-Belegen) oder Beträgen erfolgt Exitcode 3; kein automatisches Umdeuten in einen Zuschlag. Der übermittelte negative LineAmount wird mit umgekehrtem Vorzeichen als positiver BT-92 ausgegeben, Beschreibung als BT-97, Auftragssteuer als BT-95/96. Keine erfundene prozentuale Rabattbasis (BT-93/94). Mehrere Nachlässe bleiben getrennt. BT-106 enthält die übrigen Positionen, BT-107 deren dokumentenbezogene Nachlässe; BT-109 = BT-106 minus BT-107. Die übermittelten Netto-, Steuer- und Bruttobeträge müssen weiterhin exakt stimmen; der Zahlbetrag bleibt gemäß bestehender Logik gleich dem Bruttobetrag. Mindestens eine abrechenbare Position ist notwendig. Die erzeugte XML wird zusätzlich auf Nachlassbeträge, Anzahl, Grund, Steuerzuordnung und (bei mitgeliefertem Freitext) BT-20 kontrolliert. Die Vorzeichen und Sonderfälle sind anhand echter AVX-Exporte und Druckbelege zu bestätigen.

**Beispiel (synthetisch):** 100,00 EUR normale Positionen und zwei Nachlässe von 10,00 und 5,00 EUR: BT-106 = 100,00; BT-107 = 15,00; BT-109 = 85,00; bei 7 % Steuer 5,95 und BT-112/115 = 90,95. Es wird kein Betrag aus dem Freitext berechnet.

Weitere optionale, rückwärtskompatible Felder (der gelieferte AVX-Source liefert diese noch nicht):

| Abschnitt | Felder |
|---|---|
| Head | OriginalInvoiceNo, OriginalInvoiceDate, BuyerOrderNo, BuyerOrderDate |
| Buyer | VatId |
| Payment | SkontoBasisLeis, SkontoBasisMat (Bruttobeträge) |
| Line | UnitCode (UN/ECE-Einheit, sonst C62) |

Es wurden keine neuen Datenbankfelder oder Änderungen an AVX_MAIN.PRG in diesem Projekt vorgenommen. Die weiteren optionalen Felder sind vorbereitete Erweiterungen, keine Behauptung über vorhandene Felder. Für die notwendige Stammdatenanbindung und fachliche Sonderfälle ist eine separate kleine PRG-Änderung anhand der tatsächlichen Daten erforderlich.


## 6. Eingebettete Dateianhänge und XRechnung Extension

Die bisherige CLI und `DelaproInvoiceTransfer version="1.0"` bleiben erhalten. Nur das direkte Format XRECHNUNG unterstützt diese Erweiterung. `Profile=EXTENSION` wird ausdrücklich gewählt, Version `3.0` oder `AUTO`, nicht automatisch durch Anhänge aktiviert. ZUGFERD einschließlich Profil XRECHNUNG bleibt unverändert. Die reguläre BT-24-Kennung lautet `urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0`; die Extension lautet:

```text
urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0#conformant#urn:xeinkauf.de:kosit:extension:xrechnung_3.0
```

### Optionale Transferfelder

Die folgenden zwei XML-Fragmente gehören innerhalb der vorhandenen Wurzel auf Abschnittsebene; `ExportSettings` wird ergänzt, nicht dupliziert. Alle bisherigen Rechnungsabschnitte bleiben erforderlich. Beispiel mit einem CSV-Anhang (synthetische Daten):

```xml
<ExportSettings>
  <Format>XRECHNUNG</Format>
  <Profile>EXTENSION</Profile>
  <Version>3.0</Version>
  <ValidationRules>XRECHNUNG</ValidationRules>
  <TransferAttachment>SANITIZED</TransferAttachment>
</ExportSettings>
<Attachments>
  <Attachment>
    <IssuerAssignedID>DOC-1</IssuerAssignedID>
    <Name>Zusätzliche Übersicht</Name>
    <MimeCode>text/csv</MimeCode>
    <FilePath>Anlagen/uebersicht.csv</FilePath>
    <FileName>uebersicht.csv</FileName>
  </Attachment>
</Attachments>
```

`Attachments` ist optional; darin null bis mehrere `Attachment`-Elemente. `IssuerAssignedID`, `MimeCode`, `FilePath` sind Pflicht, `Name` und `FileName` optional. Ohne `FileName` gilt der letzte Teil von `FilePath` als eingebetteter Dateiname. `FilePath` ist relativ zum Verzeichnis der Transfer-XML, nicht zum Arbeitsverzeichnis des Prozesses. Als Verzeichnistrenner ausschließlich `/` verwenden (auch unter Windows). Keine absoluten Pfade, UNC-/Netzlaufwerke unter Windows, URLs, `.`/`..`, leeren Pfadsegmente, Steuerzeichen, Windows-Gerätenamen, Alternate Data Streams oder Symlinks/Junctions. Referenzen, Dateinamen und Quellpfade müssen innerhalb der Rechnung eindeutig sein (ohne Beachtung der Groß-/Kleinschreibung). Keine Kollision mit Ein-/Ausgabe- oder Logdatei. `DLP-TRANSFER-XML` ist reserviert. Unbekannte Felder (einschließlich `ContentBase64`) und Mehrfachfelder werden abgelehnt.

DeLaPro stellt die gewünschten Dateien vor dem Aufruf in einem geschützten lokalen Transferverzeichnis bereit; DlpXRechnung liest sie und kodiert die Bytefolge erst für BG-24 als Base64. Keine Base64-Nutzdaten in der Transfer-XML. Maximal 64 Anhänge und insgesamt 16 MiB Dateibytes inklusive einer eventuell eingebetteten Transferdatei; zusätzlich bleibt die XML-Reader-Grenze von 32 Mi Zeichen wirksam. Leere Dateien werden abgelehnt. Die MIME-Codes müssen exakt der Liste entsprechen; bei XML wird die Wohlgeformtheit ohne DTD/externe Entitäten geprüft, andere Dateitypen werden nicht inhaltlich interpretiert oder auf Schadsoftware geprüft. Der Aufrufer verantwortet den tatsächlichen Dateityp und sichere Inhalte. Nur aus einem vertrauenswürdigen, zugriffsgeschützten Arbeitsverzeichnis verarbeiten, keine fremden oder gleichzeitig veränderten Dateien. Die Pfadprüfung ist keine Betriebssystem-Sandbox: Hardlinks, Mounts und konkurrierende Pfadänderungen können nicht plattformübergreifend sicher ausgeschlossen werden. Keine frei beschreibbaren oder gemeinsam mit nicht vertrauenswürdigen Prozessen genutzten Transferverzeichnisse verwenden.

| Datei | MIME-Code | Profil |
|---|---|---|
| PDF | application/pdf | XRECHNUNG und EXTENSION |
| PNG | image/png | beide |
| JPEG | image/jpeg | beide |
| CSV | text/csv | beide |
| XLSX | application/vnd.openxmlformats-officedocument.spreadsheetml.sheet | beide |
| ODS | application/vnd.oasis.opendocument.spreadsheet | beide |
| XML | application/xml | nur EXTENSION |

AVX_MAIN und AVD_MAIN sind für diese neuen Transferfelder noch anzupassen; dieses Paket ändert ausschließlich DlpXRechnung. Die originale Druck-PDF kann als normaler PDF-Anhang (z. B. Referenz `DLP-INVOICE-PDF`) übergeben werden. DlpXRechnung erstellt/konvertiert/prüft keine PDF; ihre Bytes bleiben unverändert. DeLaPro muss die PDF vor der Erzeugung der Transferdatei bereitstellen. Bei regulärer XRechnung sind PDF-Anhänge möglich, ohne Extension zu wählen. Anhangsinhalte sind ergänzend, nicht Ersatz für die strukturierten Rechnungsdaten. Empfangsfähigkeit und Zustimmung des Empfängers zur Extension vorab klären.

### Optionaler Quelltransfer

| `ExportSettings/TransferAttachment` | Bedeutung |
|---|---|
| NONE (Standard bei fehlendem Feld) | Kein automatischer Quellanhang |
| ORIGINAL | Exakte Bytes der eingelesenen Transferdatei einschließlich Encoding, Zeilenenden, Patient, Meta und sämtlicher weiterer Inhalte; nur EXTENSION, Warnung auf stderr und optionalem Log |
| SANITIZED | Neu erzeugte UTF-8-Kopie aus expliziter Positivliste; nur EXTENSION |

Beide aktiven Modi verwenden Referenz `DLP-TRANSFER-XML`, Dateiname `source.transfer.xml`, MIME `application/xml`. ORIGINAL ist für bewusst freigegebene, kontrollierte Fälle; kann personenbezogene Gesundheitsdaten und interne Metadaten enthalten und interne relative Dateipfade enthalten. Weitere XML-Anhänge sind zulässig; die Transferdatei enthält nur Referenzen und nicht nochmals die Dateibytes. ORIGINAL ist keine datenschutzgerechte Standardeinstellung. Die Eingabe während der Konvertierung nicht ändern.

SANITIZED entfernt Patient, Meta, unbekannte Felder und Attribute, Kommentare und Verarbeitungsanweisungen; interne Head-Felder OrderNo/OrderPart/OrderDate sowie nicht für diese XRechnung benötigte Payment-IBAN/BIC und Positionsfelder Private/PriceType/PosNo/Charge werden nicht übernommen. Die Liste der verbleibenden Felder steht verbindlich in `CiiAttachmentProcessor.Sanitize`. Die Kopie setzt TransferAttachment auf NONE, um keine erneute Selbsteinbettung auszulösen. Sie ist eine reduzierte, erneut verarbeitbare Transferdatei, kein vollständiger Originalersatz: Interne Auftragsnotiz und ursprüngliche Anhangspfade fehlen. Die öffentliche Anhangsreferenz (ID, MIME-Code, optionale Beschreibung) bleibt erhalten; FilePath wird auf den öffentlichen eingebetteten Dateinamen reduziert, ohne Nutzdaten zu duplizieren. Namen, Kontaktdaten, Steuer-/Bankdaten des Verkäufers und notwendige Rechnungsidentifikatoren sowie Freitexte und Leistungsbeschreibungen können weiterhin personenbezogen sein. SANITIZED ist **keine Anonymisierung** und untersucht Freitext oder andere Anhänge nicht. DeLaPro muss vor Weitergabe den Zweck, die Empfängerberechtigung und Datenminimierung prüfen. Für interne Reproduktion ist eine separat geschützte Archivierung oft ausreichend.

### Reproduktion aus einer Extension-Rechnung

Bei ORIGINAL die Original-Transferdatei unter einem nicht kollidierenden lokalen Namen extrahieren. Über den eindeutigen `IssuerAssignedID` die übrigen BG-24-Anhänge zuordnen und jeweils unter dem im Original angegebenen relativen `FilePath` bereitstellen (auch wenn `FileName` abweicht). Bei SANITIZED können die Anhangsdateien direkt neben der reduzierten Transferdatei unter ihrem eingebetteten `filename` abgelegt werden. Eine erneute Verarbeitung von ORIGINAL erzeugt erneut den Original-Quellanhang; SANITIZED setzt den Modus auf NONE, um Selbsteinbettung zu vermeiden. Extraktion nur nach erneuter Pfad-/Kollisionsprüfung in ein neues geschütztes Verzeichnis. Keine Extraktionsfunktion Bestandteil der EXE; die Tests rekonstruieren synthetische Dateien und vergleichen SHA-256. Die reduzierte Variante ist kein byteidentischer Rechnungsersatz.

### Ausgabe und Kontrolle

Die CII-Struktur enthält je Anhang `ram:AdditionalReferencedDocument` in `ram:ApplicableHeaderTradeAgreement`, mit `ram:IssuerAssignedID` (BT-122), `ram:TypeCode` = 916, optional `ram:Name` (BT-123) und `ram:AttachmentBinaryObject` (BT-125) mit `mimeCode`/`filename`. Das Postprocessing setzt BT-24 ausschließlich bei expliziter Extension, nach der bestehenden Generator-Kontrolllesung. Endgültige XML nochmals lesen, Anzahl, Metadaten und SHA-256 der dekodierten Bytes prüfen, die beabsichtigten Änderungen zurücknehmen und restlichen CII-Baum vergleichen. Erst danach die Ausgabe atomar veröffentlichen. Fehlerhafte Eingabe/Profilkombination/Pfadsyntax: Exitcode 3; fehlende oder nicht lesbare Anhangsdatei: Exitcode 4; kein Überschreiben des Ziels. Mock prüft auch den Anhangsvertrag, bettet aber nichts ein. Keine zusätzlichen Abhängigkeiten oder CLI-Optionen. Die ursprüngliche lokale Betrags-/Profilprüfung bleibt verpflichtend; die Extension- und Anhangskonformität muss zusätzlich durch die reguläre KoSIT-CI bestätigt werden (BR-CL-24 und BR-DEX-01).
