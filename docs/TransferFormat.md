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

Die Option ist ausschließlich mit `--mock` erlaubt, höchstens einmal. Andere Werte (einschließlich 1), fehlende oder nichtnumerische Werte führen zu Exitcode 2. Die vorhandenen Dateipfad-, Options- und Logregeln gelten unverändert. Nach Freigabe wird die Eingabe mit `Transfer.Load` (sicherer XML-Reader, Encoding, Wurzel/Version), `ExportSettings.Read` (unterstützte Optionen) sowie `Transfer.Section`, `Required` und `Date` geprüft: genau je ein Abschnitt Head, Seller, Buyer, Payment, Totals, Taxes und Lines, Rechnungsnummer und gültiges Rechnungsdatum, mindestens ein Line-Element und keine anderen Kindelemente in Lines. Keine vollständige Pflichtfeld-, Summen-, Bankdaten- oder fachliche Validierung. Patient/Meta werden fachlich nicht ausgewertet; die Reader-Kardinalitätsprüfung gilt auch dort. Der Eingabevertrag ist 2.0; die separate Mock-Marker-Version bleibt 1.0. Reale CLI-/Eingabe-/Logfehler gehen einer Fehlersimulation vor; bei nicht lesbarer Eingabe gilt z.B. 4 statt eines angeforderten 5. Bei einem simulierten Fehler erfolgt bewusst kein Schreibversuch auf das Ausgabeziel (auch keine Prüfung seiner Schreibbarkeit). Bei Erfolg gelten die reguläre temporäre Dateierzeugung und atomare Ersetzung; reale I/O-Fehler werden wie bisher gemeldet.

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

Verbindlich ist ausschließlich `DelaproInvoiceTransfer version="2.0"` (BTV-Stammdatenanbindung, Spezifikation vom 25.12.2026). Version 1.0 wird mit Exitcode 3 abgelehnt, auch im Mock. Windows-1252/CRLF sowie UTF-8, Zahlen mit Dezimalpunkt und Datum yyyy-MM-dd bleiben möglich. Der sichere Reader verbietet DTD/externe Entitäten, mehr als 32 Mi Zeichen und tiefere Verschachtelung als 32 Ebenen. Nicht wiederholbare Felder und Gruppen dürfen nicht mehrfach vorkommen; leere optionale Skalare gelten als nicht geliefert. Wiederholbar sind Identifier, BankAccount, Line, Attachment und Comment in den jeweils vorgesehenen Gruppen. Beispiele: [Smoke-Fixture](../Tests/sample.transfer.xml) und [geliefertes synthetisches AVX-Beispiel](../Tests/AVX_Transfer_2_0_Beispiel.xml). Letzteres ist ein Reader-/Mapping-Test, keine zugesicherte gültige Rechnung.

| AVX-Abschnitt | Umsetzung |
|---|---|
| ExportSettings | Unveränderte Format-/Profil-/Versionskombinationen; keine automatischen Profilwechsel |
| Head | Rechnungsnummer, Datum, Währung (ISO 4217), Belegart, BT-10 und Lieferdatum; interne Auftragsnummer/Teil als Notiz, tatsächliche Käuferbestellung nur explizit |
| Seller | BT-27 bis BT-43 und BT-162 gemäß nachstehender Tabelle |
| Buyer | Kundennummer (BT-46), Name/Name2, Anschrift, Land, optionale USt-IdNr. (BT-48), explizite elektronische Adresse BT-49/49-1 |
| Payment | Explizite Zahlungsart BT-81/82, wiederholbare BG-17, unveränderte numerische Skonto-/Fälligkeitslogik und PaymentTerms BT-20 |
| Totals/Taxes | Kopfwerte unverändert; Kontrolle der Positionen, Steuerbasis, Steuersatz, Steuerbetrag und Endbetrag; kein künstlicher Rundungsausgleich |
| Lines | Bisherige Positionen, Einheiten, Steuer-, Rabatt- und Betragsregeln bleiben |
| Patient/Meta | Keine Patientendaten oder interne Meta-Felder in CII übernehmen; ausschließlich ausdrücklich freigegebene Belegkommentare (siehe unten). ORIGINAL enthält die unveränderte Quelldatei. |

### Verkäuferstammdaten und elektronische Adressen

| Transferfeld unter Seller | BT / CII-Zuordnung | Kardinalität |
|---|---|---|
| Name | BT-27 / Name | 1 |
| Name2 | BT-28 / SpecifiedLegalOrganization/TradingBusinessName | 0..1 |
| Identifiers/Identifier/ID, SchemeID | BT-29/29-1 / ID ohne Schema, GlobalID mit schemeID | 0..n Kennungsgruppen, je ID Pflicht |
| LegalRegistrationID, LegalRegistrationSchemeID | BT-30/30-1 / SpecifiedLegalOrganization/ID und schemeID | 0..1; Schema nur mit ID |
| VatId, TaxNo | BT-31/32 / SpecifiedTaxRegistration/ID (VA bzw. FC) | je 0..1 |
| LegalInformation | BT-33 / Description | 0..1 |
| ElectronicAddress, ElectronicAddressSchemeID | BT-34/34-1 / URIUniversalCommunication/URIID und schemeID | gemeinsam, XRechnung Pflicht |
| Street, AddressLine2, AddressLine3 | BT-35/36/162 / LineOne/Two/Three | je 0..1 |
| City, Zip, Region, Country | BT-37/38/39/40 / CityName/PostcodeCode/CountrySubDivisionName/CountryID | Land Pflicht, ISO 3166-1 alpha-2 |
| ContactName, ContactPhone, ContactEMail | BT-41/42/43 / DefinedTradeContact | je 0..1, XRechnung Pflicht |

Verkäufer-Steueridentifikation und mindestens BT-29, BT-30 oder BT-31 erforderlich. Buyer/ElectronicAddress und Buyer/ElectronicAddressSchemeID bilden BT-49/49-1. Beide Werte sind gemeinsam anzugeben; für alle XRechnung-Profile (einschließlich ZUGFERD/XRECHNUNG und EXTENSION) Pflicht, unabhängig von ValidationRules. Kontakt-E-Mail ist keine elektronische Rechnungsadresse. Keine Ableitung aus alten E-Mail-Feldern, Verteilerlisten oder anderen Adressen. Lokale Prüfung der EAS-/ICD-Codes, EM-E-Mail, GLN-Prüfziffer und Leitweg-ID-Format; keine vollständige Prüfung aller schemaabhängigen nationalen Kennungen. Offizielle Validatoren bleiben maßgeblich. Keine alten Seller/IBAN, BIC, BankName, EMail, Phone, Fax, Buyer/EMail oder Payment/IBAN, BIC; solche Felder werden als Datenfehler abgelehnt.

### Zahlungsart und Bankkonten

| Transferfeld unter Payment | BT / Bedeutung |
|---|---|
| PaymentMeansCode | BT-81, Pflicht: 10, 30 oder 58 |
| PaymentMeansText | BT-82, optional, einmalig |
| BankAccounts/BankAccount/AccountID | BT-84, Pflicht je Konto: IBAN oder bei 30 andere Kontokennung |
| BankAccounts/BankAccount/AccountName | BT-85, optionaler Kontoname, **nicht** Bankname |
| BankAccounts/BankAccount/BIC | BT-86, optionaler BIC |
| SkontoTage, SkontoLeis, SkontoMat, ZielTage, PaymentTerms | bisherige Bedeutung, keine Ableitung aus BT-81/82 |

10 (Barzahlung): keine Kontogruppe mit Konten; 30 (Überweisung) und 58 (SEPA-Überweisung): mindestens ein Konto. Alle Konten werden in Reihenfolge als eigene Zahlungsgruppen mit zugehörigem BIC und Kontonamen ausgegeben; BT-82 nur einmal. 58 verlangt eine IBAN mit bekanntem Länderformat und gültiger Modulo-97-Prüfziffer; 30 erlaubt eine andere Kontokennung als ProprietaryID. Kein Bankname aus AccountName, keine Käuferkonten, keine implizite SEPA-Vorgabe. Andere Zahlungsarten werden abgelehnt. Numerische Skontobasen bei unterschiedlichen Sätzen sind weiterhin ausdrücklich erforderlich. Lokale Prüfungen ersetzen weder Bankregister noch offizielle Profilvalidierung.

### Ursprungsrechnungsreferenz und Belegkommentare

Head/OriginalInvoiceNo (BT-25) und optional OriginalInvoiceDate (BT-26, yyyy-MM-dd) werden ausschließlich aus ausdrücklicher Referenz übernommen. 384 benötigt eine von der aktuellen Belegnummer verschiedene Ursprungsnummer, 381 darf ohne Referenz ausgegeben werden. Selbstreferenz und Datum ohne Nummer sind Datenfehler. Keine Vorzeichenumkehr als Ersatz für die Storno-Fachlogik.

`Meta/InvoiceComments/Comment` ist optional und wiederholbar. Nichtleere Texte werden als XML-Kommentare in Übergabereihenfolge nach der XML-Deklaration vor dem Wurzelelement erzeugt; anschließend folgen die vorhandene Build-Kennung und die tatsächlich aufgelösten ExportSettings (Format/Profil/Version). Fehlt die Liste oder enthält sie keine nichtleeren Texte, entstehen keine eigenen Kommentare. XML-Kommentar-API, keine Markup-Auswertung. `--` oder abschließendes `-` werden als Datenfehler (3) abgelehnt statt den freigegebenen Text still zu verändern. Andere Meta-Felder und lokale XML-Kommentare werden nicht übertragen. Mock gibt keine Kommentare aus. ORIGINAL bleibt bytegleich; SANITIZED enthält keine Meta- oder Kommentardaten. Fachlicher CII-Baum einschließlich Anhangsinhalten und BT-24 wird nach Einfügen der Kommentare kontrolliert.

### Writer-Grenze und fachliche Abnahme

Computerhof bleibt für den Rechnungs-/Betragskern zuständig. `CiiTransferData` bildet die neuen Parteien, BG-16/17 und BT-25/26 am CII-Übergang vollständig und schemaorientiert ab; dies vermeidet eine Abhängigkeit von Einzelkennungs-/Einzelkonto-APIs und von möglichen Writer-Filterungen je Profil. Der bestehende Generator-Kontrollread läuft weiterhin, die endgültigen CII-Gruppen werden zusätzlich vollständig gegen die vorbereitete Zuordnung geprüft. Keine teilweise erfolgreiche Ausgabe, kein Entfernen zulässiger Daten zur Erzwingung eines Validatorerfolgs. Die sieben Profil-/Versionskombinationen sind mit den gepinnten Writern und offiziellen Validatoren praktisch zu bestätigen; die vollständigen versionsspezifischen Writer-Implementierungen lagen bei der Umstellung nicht vor.

Der gepinnte Computerhof-Writer 18.3.0 prüft BG-6 bei XRechnung bereits vor der XML-Erzeugung (BR-DE-2, BR-DE-5/6/7). Deshalb erhält auch der `InvoiceDescriptor` die ausdrücklich gelieferten `Seller/ContactName`, `ContactPhone` und `ContactEMail` über `SetSellerContact`. `CiiTransferData` bleibt für die endgültige vollständige CII-Zuordnung und Kontrolllesung zuständig. Keine Ableitung aus der elektronischen Rechnungsadresse, keine Legacy-Fallbacks und keine Umgehung der Writer-Prüfung. Bei Nicht-XRechnungsprofilen ohne Kontaktdaten wird keine leere Kontaktgruppe erzeugt.

Weiter offen sind die fachliche Abnahme mit echten Druckbelegen, abweichende Drucknummern, historische Liefertermine, Stornonummern/Vorzeichen, weitere Steuer- und Zahlungsarten, Skontobasen, abweichende Währungen und Sammelrechnungen. BTV liefert die stichtagsbezogenen Stammdaten; der Konverter mischt keine Stichtage und liest keine BTV-Datenbank. Kopfsteuer und Beträge bleiben wie geliefert. Die vorhandenen Felder PaymentTerms, TaxCategory, TaxExemptionReason, VatRate und IsDocumentAllowance behalten ihre Bedeutung.

**Dokumentennachlässe:** Der vorhandene DeLaPro-Rabattcode speichert Menge -1, Einzelpreis als Rabattbetrag und einen negativen Gesamtpreis. Der Konverter verlangt bei markierten Zeilen Menge -1, nichtnegativen Einzelpreis, nichtpositiven Gesamtpreis, einen nichtleeren Positionsbeschreibungstext, den Auftragssteuersatz und die bisherige Mengen-/Preis-Plausibilität. Ein Betrag von 0 wird als Notiz ohne finanziellen Nachlass übernommen. Bei nicht plausiblen Vorzeichen (z. B. umgekehrten Rabatten in Storno-Belegen) oder Beträgen erfolgt Exitcode 3; kein automatisches Umdeuten in einen Zuschlag. Der übermittelte negative LineAmount wird mit umgekehrtem Vorzeichen als positiver BT-92 ausgegeben, Beschreibung als BT-97, Auftragssteuer als BT-95/96. Keine erfundene prozentuale Rabattbasis (BT-93/94). Mehrere Nachlässe bleiben getrennt. BT-106 enthält die übrigen Positionen, BT-107 deren dokumentenbezogene Nachlässe; BT-109 = BT-106 minus BT-107. Die übermittelten Netto-, Steuer- und Bruttobeträge müssen weiterhin exakt stimmen; der Zahlbetrag bleibt gemäß bestehender Logik gleich dem Bruttobetrag. Mindestens eine abrechenbare Position ist notwendig. Die erzeugte XML wird zusätzlich auf Nachlassbeträge, Anzahl, Grund, Steuerzuordnung und (bei mitgeliefertem Freitext) BT-20 kontrolliert. Die Vorzeichen und Sonderfälle sind anhand echter AVX-Exporte und Druckbelege zu bestätigen.

**Beispiel (synthetisch):** 100,00 EUR normale Positionen und zwei Nachlässe von 10,00 und 5,00 EUR: BT-106 = 100,00; BT-107 = 15,00; BT-109 = 85,00; bei 7 % Steuer 5,95 und BT-112/115 = 90,95. Es wird kein Betrag aus dem Freitext berechnet.

Weitere optionale Felder (vorbereitete Schnittstellenfelder ohne neue fachliche Zuordnung):

| Abschnitt | Felder |
|---|---|
| Head | BuyerOrderNo, BuyerOrderDate |
| Payment | SkontoBasisLeis, SkontoBasisMat (Bruttobeträge) |
| Line | UnitCode (UN/ECE-Einheit, sonst C62) |

Es wurden keine neuen Datenbankfelder oder Änderungen an AVX_MAIN.PRG in diesem Projekt vorgenommen. Die weiteren optionalen Felder sind vorbereitete Erweiterungen, keine Behauptung über vorhandene Felder. Für die notwendige Stammdatenanbindung und fachliche Sonderfälle ist eine separate kleine PRG-Änderung anhand der tatsächlichen Daten erforderlich.


## 6. Eingebettete Dateianhänge und XRechnung Extension

Die CLI bleibt unverändert; die Eingabe verwendet `DelaproInvoiceTransfer version="2.0"`. Nur das direkte Format XRECHNUNG unterstützt diese Erweiterung. `Profile=EXTENSION` wird ausdrücklich gewählt, Version `3.0` oder `AUTO`, nicht automatisch durch Anhänge aktiviert. ZUGFERD einschließlich Profil XRECHNUNG bleibt unverändert. Die reguläre BT-24-Kennung lautet `urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0`; die Extension lautet:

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

SANITIZED entfernt Patient, Meta, unbekannte Felder und Attribute, Kommentare und Verarbeitungsanweisungen; interne Head-Felder OrderNo/OrderPart/OrderDate sowie Positionsfelder Private/PriceType/PosNo/Charge werden nicht übernommen. Die Liste der verbleibenden Felder steht verbindlich in `CiiAttachmentProcessor.Sanitize`. Die verschachtelten Gruppen Seller/Identifiers/Identifier und Payment/BankAccounts/BankAccount werden mit ihren explizit erlaubten Kindern vollständig erhalten, ebenso elektronische Adressen und Schemata. Unbekannte Kinder werden entfernt, keine pauschale Unterbaumkopie. Wurzelversion 2.0 bleibt erhalten. Die Kopie setzt TransferAttachment auf NONE, um keine erneute Selbsteinbettung auszulösen. Sie ist eine reduzierte, erneut verarbeitbare Transferdatei, kein vollständiger Originalersatz: Interne Auftragsnotiz und ursprüngliche Anhangspfade fehlen. Die öffentliche Anhangsreferenz (ID, MIME-Code, optionale Beschreibung) bleibt erhalten; FilePath wird auf den öffentlichen eingebetteten Dateinamen reduziert, ohne Nutzdaten zu duplizieren. Namen, Kontaktdaten, Steuer-/Bankdaten des Verkäufers und notwendige Rechnungsidentifikatoren sowie Freitexte und Leistungsbeschreibungen können weiterhin personenbezogen sein. SANITIZED ist **keine Anonymisierung** und untersucht Freitext oder andere Anhänge nicht. DeLaPro muss vor Weitergabe den Zweck, die Empfängerberechtigung und Datenminimierung prüfen. Für interne Reproduktion ist eine separat geschützte Archivierung oft ausreichend.

### Reproduktion aus einer Extension-Rechnung

Bei ORIGINAL die Original-Transferdatei unter einem nicht kollidierenden lokalen Namen extrahieren. Über den eindeutigen `IssuerAssignedID` die übrigen BG-24-Anhänge zuordnen und jeweils unter dem im Original angegebenen relativen `FilePath` bereitstellen (auch wenn `FileName` abweicht). Bei SANITIZED können die Anhangsdateien direkt neben der reduzierten Transferdatei unter ihrem eingebetteten `filename` abgelegt werden. Eine erneute Verarbeitung von ORIGINAL erzeugt erneut den Original-Quellanhang; SANITIZED setzt den Modus auf NONE, um Selbsteinbettung zu vermeiden. Extraktion nur nach erneuter Pfad-/Kollisionsprüfung in ein neues geschütztes Verzeichnis. Keine Extraktionsfunktion Bestandteil der EXE; die Tests rekonstruieren synthetische Dateien und vergleichen SHA-256. Die reduzierte Variante ist kein byteidentischer Rechnungsersatz.

### Ausgabe und Kontrolle

Die CII-Struktur enthält je Anhang `ram:AdditionalReferencedDocument` in `ram:ApplicableHeaderTradeAgreement`, mit `ram:IssuerAssignedID` (BT-122), `ram:TypeCode` = 916, optional `ram:Name` (BT-123) und `ram:AttachmentBinaryObject` (BT-125) mit `mimeCode`/`filename`. Das Postprocessing setzt BT-24 ausschließlich bei expliziter Extension, nach der bestehenden Generator-Kontrolllesung. Endgültige XML nochmals lesen, Anzahl, Metadaten und SHA-256 der dekodierten Bytes prüfen, die beabsichtigten Änderungen zurücknehmen und restlichen CII-Baum vergleichen. Erst danach die Ausgabe atomar veröffentlichen. Fehlerhafte Eingabe/Profilkombination/Pfadsyntax: Exitcode 3; fehlende oder nicht lesbare Anhangsdatei: Exitcode 4; kein Überschreiben des Ziels. Mock prüft auch den Anhangsvertrag, bettet aber nichts ein. Keine zusätzlichen Abhängigkeiten oder CLI-Optionen. Die ursprüngliche lokale Betrags-/Profilprüfung bleibt verpflichtend; die Extension- und Anhangskonformität muss zusätzlich durch die reguläre KoSIT-CI bestätigt werden (BR-CL-24 und BR-DEX-01).
