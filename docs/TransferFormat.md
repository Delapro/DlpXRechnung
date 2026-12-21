# Transferformat und DeLaPro-Integration

## 3. Integration in DeLaPro

Bezugsstand: AVX_MAIN.PRG aus dem Dezember-Branch, einschließlich der bereits erstellten E-Rechnungs-Integration in AVD_MAIN.PRG. **Keine weitere PRG-Änderung für diesen Konverter nötig.** Der vorhandene Aufruf lautet:

```bat
DlpXRechnung.exe "Beleg.transfer.xml" "Beleg.xml"
```

Für ZUGFeRD erzeugt DeLaPro separat das Rechnungs-PDF und ruft anschließend wie bisher die Originalskripte aus der bestehenden DeLaPro-Installation auf:

```bat
EMBDXREC.BAT "Beleg.pdf" "Beleg.xml" EN16931 "Beleg.pdf.ZUGFERD.OK"
```

Profilparameter: EN16931, EXTENDED oder XRECHNUNG entsprechend der aufgelösten AVX-Einstellung. EMBDXREC.PS1 übernimmt mit Syncfusion die PDF/A-3b-Konvertierung, XML-Einbettung, Metadaten, PDF-Austausch und OK-Marker. XRechnung als reines XML benötigt keinen PDF-Einbettungsschritt. Die bestehenden Dateien `EMBDXREC.BAT` und `EMBDXREC.PS1` bleiben unverändert. Sie sind nicht Bestandteil dieses Repositorys. Die Fehlerprüfung in AVD (XML-Dateiexistenz und Größe, OK-Marker für ZUGFeRD) bleibt bestehen.

Grenze der vorhandenen Skripte: EMBDXREC.PS1 setzt fest `ZugferdVersion::FacturX`, Dateiname `factur-x.xml` bzw. `xrechnung.xml` und den übergebenen Konformitätslevel. Die Standardversion wird nicht übergeben. Die EXE erlaubt weiterhin die XML-Writer-Versionen 2.0 und 2.3; daraus folgt keine garantierte Konformität der jeweiligen fertigen Hybrid-PDF. Insbesondere 2.0 und die Zuordnung von XRECHNUNG-Profil/Metadaten müssen mit der konkreten Syncfusion-Version und passenden Validatoren geprüft werden. Keine Änderung der Skripte in diesem Projekt.

## 4. Unterstützte ExportSettings

| Format | Profil | Version | Regelwerk |
|---|---|---|---|
| ZUGFERD | AUTO (= EN16931), EN16931, EXTENDED | AUTO (= 2.3), 2.0, 2.3 | AUTO (= EN16931), EN16931 |
| ZUGFERD | XRECHNUNG | AUTO (= 2.3), 2.3 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |
| XRECHNUNG | AUTO (= XRECHNUNG), XRECHNUNG | AUTO (= 3.0), 3.0 | AUTO (= XRECHNUNG), XRECHNUNG, EN16931 |

Die Versionen bezeichnen die Writer-/Standardfamilie, nicht eine Garantie für jede Unterversion. Computerhof kennt Version1, Version20, Version23. ZUGFeRD 1.0 wird bewusst nicht angeboten (kein EN16931-Format). 2.1, 2.2, 2.3.x, 2.4+, XRechnung 3.0.2 als explizites Bundle usw. werden nicht stillschweigend umgedeutet. Der Fork bietet kein eigenständiges Peppol-Profil; das DeLaPro-Regelwerk PEPPOL wird deshalb mit verständlichem Fehler abgelehnt. Keine UBL- oder Peppol-Netzwerkübermittlung. XRechnung ist CII, nicht UBL. Auch die Auswahl EN16931 oder XRECHNUNG bezeichnet hier lokale Plausibilitätskontrolle und profilbezogene Writer-Ausgabe, **keine vollständige offizielle Schematron-Validierung**. EN16931 als Regelwerk reduziert nicht die Pflichtfelder des XRechnungsprofils. Die von DeLaPro freie Versionseingabe bleibt unverändert.

## 5. AVX-Datenzuordnung und fachliche Grenzen

Die Transfer-XML `DelaproInvoiceTransfer version="1.0"` wird einschließlich der Windows-1252-Deklaration gelesen; Zahlen mit Punkt und vier Nachkommastellen, Datumswerte yyyy-MM-dd. DTD/externe Entitäten sind deaktiviert. Kein neues Transferformat für normale Rechnungen.

| AVX-Abschnitt | Umsetzung |
|---|---|
| ExportSettings | Format, Profil, Version, Regelwerk wie oben |
| Head | Rechnungsnummer, Rechnungsdatum, Währung, Belegart aus UNTDID 1001, BT-10, Lieferdatum; interne Auftragsnummer/Teil als Notiz (nicht als erfundene Käuferbestellung) |
| Seller | Name/Name2, Anschrift, Land, Steueridentifikation, Kontakt, E-Mail, Zahlungskonto |
| Buyer | Kundennummer, Name/Name2, Anschrift, Land, E-Mail; optionale USt-IdNr. |
| Payment | Zahlungsziel, Skontofrist und Skontosätze; Verkäufer-IBAN für SEPA-Überweisung; Kunden-Bankdaten werden nicht als Zahlungsempfängerkonto missbraucht |
| Totals/Taxes | Kopfwerte unverändert; Kontrolle der Positionen, Steuerbasis, Steuersatz, Steuerbetrag und Endbetrag; kein künstlicher Rundungsausgleich |
| Lines | fortlaufende LineNo, BEL/BEB-Artikelnummer, Text, Menge, Einzel- und Gesamtpreis, Auftragssteuersatz; Einheit C62 als Annahme für Stück/Anzahl; optionale UnitCode; Charge nur Extended/2.3; reine Textzeilen als Notiz |
| Patient/Meta | Nicht als Rechnungsdaten übernommen (Datenminimierung); freier Positionstext bleibt jedoch unverändert und kann personenbezogene Daten enthalten |

**Vor Freigabe zwingend mit realen Rechnungen prüfen:**

* `AVX_MAIN.PRG` enthält Verkäufer-Platzhalter (Name, Straße, IBAN DE50, Kontakte). Diese müssen durch die tatsächlichen Laborstammdaten ersetzt werden. Die EXE weist Platzhalter/ungültige IBAN zurück. Kein Ersatz durch fiktive Daten. Die Zuordnung Rechnungsdatum=Auftrag->Datum und Lieferdatum=LieferTerm ist bereits in AVX enthalten und dort fachlich zu bestätigen.
* Kopfsteuer wird gemäß der vorhandenen AVD-Rechnungsberechnung aus Auftrag->MwSt übernommen. Bei abweichenden Positionssteuersätzen erscheint ein Hinweis. Echte gemischt besteuerte Rechnungen werden nicht automatisch abgebildet. Beträge müssen mit dem gedruckten Beleg übereinstimmen. Positionseinheiten, Vorzeichen bei Storno, Preise und Textzeilen fachlich prüfen. Kein selbständiges Neuberechnen oder Erfinden von Rabatten.
* Unterschiedliches Leistungs-/Materialskonto lässt sich aus `PriceType` nicht ableiten (DeLaPro-Preisart, keine Materialklassifikation). Die gleich hohen Sätze werden als Skonto auf den Rechnungsbetrag ausgegeben; bei unterschiedlichen Sätzen sind die optionalen Bruttobasen erforderlich. Ob das mit den konkreten AVD-Skontobasen übereinstimmt, muss geprüft werden.
* Bei XRechnung werden E-Mail-Adressen als elektronische Adressen (EM) und Verkäuferkontakt, BT-10 und Geschäftsprozesskennung verlangt. AVX übernimmt die Leitweg-ID-Pflichtprüfung; diese Information selbst ist in der Transfer-XML nicht enthalten. Mehrere E-Mail-Adressen sind nicht automatisch als eine elektronische Adresse verwendbar.
* Für Belegarten 381/384 wird eine echte Ursprungsrechnungsreferenz verlangt; DeLaPro liefert sie bisher nicht. Dies ist eine konservative Entscheidung des Konverters (auch bei 381); bei einer unabhängigen Gutschrift wäre die fachliche Regel separat festzulegen. Vorzeichen werden nicht pauschal umgedreht. Die bestehende Schnittstelle erlaubt keine eindeutige Abbildung von Storno/Gutschrift in jedem Fall.
* Für 0% Umsatzsteuer kann nicht automatisch zwischen Nullsteuersatz, Steuerbefreiung, Reverse Charge usw. unterschieden werden. Explizites Z oder E ist erforderlich. Andere Steuerkategorien noch nicht implementiert.
* SEPA-Überweisung (Zahlungsart 58) ist die Annahme, weil keine SEPA-Gläubiger-ID oder Mandatsreferenz geliefert wird. Lastschrift, Vorauszahlungen, Zahlungsabzüge, Sammelrechnung über mehrere Teilaufträge und sonstige Sonderfälle müssen bei Bedarf im AVX-Vertrag ausdrücklich ergänzt werden. Keine ungeprüfte Produktivfreigabe.

Optionale, rückwärtskompatible Felder (der aktuelle AVX liefert diese **noch nicht**):

| Abschnitt | Felder |
|---|---|
| Head | OriginalInvoiceNo, OriginalInvoiceDate, BuyerOrderNo, BuyerOrderDate |
| Buyer | VatId |
| Payment | SkontoBasisLeis, SkontoBasisMat (Bruttobeträge) |
| Taxes | TaxCategory (S/Z/E), TaxExemptionReason (bei E erforderlich) |
| Line | UnitCode (UN/ECE-Einheit, sonst C62) |

Es wurden keine neuen Datenbankfelder oder Änderungen an AVX_MAIN.PRG in diesem Projekt vorgenommen. Die optionalen Felder sind eine vorgeschlagene Erweiterung, keine Behauptung über vorhandene Felder. Für die notwendige Stammdatenanbindung und fachliche Sonderfälle ist eine separate kleine PRG-Änderung anhand der tatsächlichen Daten erforderlich.

