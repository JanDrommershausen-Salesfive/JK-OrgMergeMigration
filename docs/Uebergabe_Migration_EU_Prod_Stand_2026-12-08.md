# Übergabe: Datenmigration US-Org → JK EU Prod (Stand 2026-12-08)

Dieses Dokument fasst für die Übergabe zusammen, was migriert wurde, in welcher Reihenfolge, mit wie vielen Läufen, mit welchem Ergebnis, welche Entscheidungen je Objekt getroffen wurden und was noch offen ist. Es ersetzt nicht die Detaildokumente, sondern verweist auf sie:

- [Migration_ToDo_EU_Prod.md](Migration_ToDo_EU_Prod.md): Reihenfolge, Status je Objekt, Nachläufe (Kurzfassung)
- [Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md](Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md): alle Befunde, Läufe und Abgleiche im Detail (chronologisch)
- [technical-documentation/](technical-documentation/): Auswertungen der Automatisierung in der EU Prod (Product2, Order, Case/Task/Event/Asset)
- Kundenupdates (Text für den Kunden, englisch): [Migration_Statusbericht_2026-12-07.md](Migration_Statusbericht_2026-12-07.md), [_Teil2](Migration_Statusbericht_2026-12-07_Teil2.md), [_Asset](Migration_Statusbericht_2026-12-07_Asset.md)

Hinweis: Die ToDo-Tabelle enthält im Abschnitt "Nachläufe und querschnittliche Punkte" einige ältere, noch unabgehakte Einträge, die inzwischen erledigt sind (z. B. Trace-Felder für Task und Event, zweiter Opportunity-Lauf, EU-Standard-Pricebook-Trace-ID). Maßgeblich ist dieses Dokument und das Ergebnisdokument.

---

## 1. Rahmen und Werkzeuge

- **Quelle:** `us-prod`. **Ziel:** `JK EU Prod` (Org-ID `00D7Q00000Ch276UAB`). Probeläufe liefen vorher auf `cdev5` und `FullCopy` (Sandbox).
- **Werkzeug:** SFDMU, ein Ordner je Objekt unter `sfdmu/` (`010_Account` … `150_Event`), immer nur ein Objekt je Lauf. Start über `sfdmu/run.sh <Ordner>` (Simulation ist Standard, `--live` schreibt, `--export <datei>` nimmt eine generierte Config, z. B. mit Filter) oder über Migration Studio. Nie `sf sfdmu run` direkt (umgeht die Org-Prüfungen).
- **Produktiv-Schutz:** `migration.project.json` (nicht im Git) enthält `allowedProductionTargetOrgIds`. Ohne Eintrag ist die EU Prod in Studio nicht wählbar. Der Org Cleaner löscht in Produktion nie.
- **Lauf-User:** `salesfive.devops@jk-group.net`. Seine Standardwährung wurde auf **USD** gestellt (war EUR), weil die US-Daten USD sind. **Muss am Ende wieder auf EUR** (nach dem Delta-Lauf).
- **Zuordnung Quelle zu Ziel:** Jedes migrierte Objekt trägt in der EU ein eindeutiges Trace-Feld mit der US-Id (`AccountCrossOrgTraceID__c`, `ContactCrossOrgTraceID__c`, `LeadCrossOrgTraceID__c`, `ProductCrossOrgTraceID__c`, `OrderCrossOrgTraceID__c`, `OrderItemCrossOrgTraceID__c`, `AssetCrossOrgTraceID__c`, `CaseCrossOrgTraceID__c`, `ActivityCrossOrgTraceID__c` für Task und Event, `OpportunityProductCrossOrgTraceID__c` für OLI usw.). SFDMU macht ein **Upsert über das Trace-Feld** in 3 Durchgängen (Insert, danach zwei Update-Durchgänge für Lookups). Dadurch sind Wiederholungsläufe sicher: Bereits geladene Datensätze werden aktualisiert, nicht doppelt angelegt.
- **User-Zuordnung:** US-User werden über `old_US_SF_ID__c` auf dem EU-User gemappt. US-User ohne EU-Gegenstück (55 von 120) und inaktive User gehen auf den **Fallback-User "US Data Migration"** (EU `005Ty00000fi8bnIAA`, US-Id `005Dn000008FyWSIA0`). In den Configs steht dafür ein Transform (`RecordsTransform`) mit einer Liste der betroffenen US-User-Ids (je Objekt unterschiedlich lang; bei Case und Task 23 bis 29 Ids).
- **Polymorphe Felder** (`OwnerId` mit User oder Queue, `WhoId`, `WhatId`) stehen **nicht** in den SFDMU-Querys (sie brechen SFDMU). Sie werden in **Nachläufen per Bulk-Upsert** gesetzt: `scripts/lead_owner_csv.py` (Owner, mit `--sobject` und `--trace-field` für Lead, Quote, Order, Case, Task, Event) und `scripts/activity_link_csv.py` (WhoId/WhatId für Task und Event). Beide Skripte lesen nur und erzeugen eine CSV; geschrieben wird mit `sf data upsert bulk --sobject <Objekt> --file <csv> --external-id <Trace-Feld> --target-org "JK EU Prod"`.

---

## 2. Reihenfolge und Ergebnis je Objekt

Zahlen: Quelle (Stand beim Lauf), in der EU mit Trace-ID (Stand 2026-12-08). "Läufe" zählt Studio- oder `run.sh`-Läufe (jeweils mit 3 Durchgängen), ohne Nachläufe per Bulk.

| # | Objekt | Quelle | EU mit Trace | Läufe | Status |
|---|---|---|---|---|---|
| 1 | Account | 19.017 | 19.017 | von Elnazar angelegt | ✅ |
| 2 | Contact | 11.260 | 11.260 | von Elnazar angelegt | ✅ |
| 3 | Lead | 4.471 | 3.397 | 1 | 🟡 1.073 konvertierte Leads fehlen |
| 4 | Pricebook2 | 24 | 24 (+ Standard) | 1 | ✅ |
| 5 | Product2 | 6.284 | 4.070 zugeordnet + 81 neu | kein 030-Lauf, Spezialschritte | 🟡 2.133 offen |
| 6 | PricebookEntry | 27.453 | 24.854 | 2 | 🟡 2.599 Einträge ohne Produkt |
| 7 | Opportunity | 8.282 | 8.282 | 1 + 1 (SyncedQuoteId, 2 Durchgänge) | ✅ (221 ohne SyncedQuoteId) |
| 8 | OpportunityLineItem | 3.137 | 3.137 | 3 | ✅ |
| 9 | Quote | 1.513 | 1.513 | 3 | 🟡 Owner 1.294 zurückgestellt |
| 10 | QuoteLineItem | 3.450 | 3.450 | 1 | ✅ |
| 11 | Order | 148.057 | 148.176 (148.057 + 119 neu) | 1, danach 3 Order-Läufe für Summenfelder | ✅ (Owner: 1.470 zurückgestellt) |
| 12 | OrderItem 2020 bis 2026 | 550.648 | 458.141 | siehe 2.12 | ✅ (92.600 ohne Produkt) |
| 13 | Asset | 45.331 | 45.331 | 2 | 🟡 10.617 ohne Produkt |
| 14 | Case | 42.040 | 42.036 | siehe 2.14 | 🟡 Picklists, Queue, 4 neue |
| 15 | Task | 49.238 | 49.234 | 1 + Pilot | ✅ (3 ausgelassen) |
| 16 | Event | 49 | 49 | 1 | ✅ |
| 17 | ContentVersion | 1.117 | – | – | ➖ nicht im Arbeitsauftrag |

### 2.1 Account und Contact
Von Elnazar angelegt (vor dem 2026-12-06). Offen: Der Owner der 1.157 Accounts, deren US-Owner kein EU-Gegenstück hat, wurde nie geprüft (die Account-Config hat keinen Fallback-Transform; Order, Quote und Asset ebenfalls nicht).

### 2.2 Lead (015_Lead), 2026-12-06
- **Lauf:** 1 live (und 1 Simulation). 3.397 von 4.470 angelegt, **1.073 scheiterten**: konvertierte Leads kann Salesforce nicht ohne konvertierten Account anlegen.
- **Entscheidungen:** `OwnerId` und `User`-Block nicht im SFDMU-Lauf (polymorph), Owner per Nachlauf (3.397 von 3.397: 2.439 passender User, 958 Fallback). Industry-Wert "Others" gibt es in der EU nicht: bei 63 Leads auf leer gesetzt (Finding in den Ergebnissen). Währung der Leads von EUR auf USD korrigiert (3.397). `Salutation` Dr. (5) und Mrs. (2) gibt es im Ziel nicht, die Werte wurden angelegt. `LeadSource` bei Opportunity wurde bewusst nicht gemappt (kein ValueMapping, Werte kommen unverändert an; siehe Ergebnisdokument).
- **Offen:** 1.073 konvertierte Leads (weglassen mit `WHERE IsConverted = false` oder gesondert anlegen), Dubletten gegenüber den 10.359 Leads im Ziel (nicht geprüft), Industry-Mapping dauerhaft als Transform (sonst schreibt ein weiterer Lauf "Others" wieder).

### 2.3 Pricebook2 (040), 2026-12-06
- 1 Lauf: 24 nicht-Standard-Pricebooks, 0 Fehler. Das EU-Standard-Pricebook (`01s7Q00000JZzeHQAT`) bekam die Trace-ID des US-Standard-Pricebooks (`01sDn000005iM1XIAU`), wie in FullCopy.
- **Entscheidung:** Standard auf Standard mappen, Währung USD.

### 2.4 Product2 (030): bewusst **nicht gelaufen**
- Der 030-Lauf würde SAP-Stammdaten überschreiben (Validierungen `B2B_Active`/`B2B_ProductName`, nur System Administrator oder SAP-Integration darf Aktiv/Name ändern). **030 nie laufen lassen.**
- **Stattdessen:** 4.070 US-Produkte wurden über Produktcode und USD auf bestehende EU-USD-Produkte gemappt, nur die Trace-ID wurde geschrieben (Pilot 200, Rest 3.870 in einem Bulk-Job, Snapshot-Vergleich unauffällig, kein anderes Feld geändert). 81 USD-Produkte, die Opportunity- und Quote-Positionen brauchen, wurden neu angelegt (Test mit 3, dann 78, 81 von 81, 0 Fehler).
- **Nebenwirkung:** Beim Anlegen neuer Produkte erzeugt die EU-Automatisierung SAP-Pricebook-Einträge mit Preis 1. Auf Wunsch des Projektverantwortlichen bleiben sie dort stehen (Klärung mit dem Kunden). Siehe `technical-documentation/Product2/`.
- **Offen:** **2.133 US-Produkte** sind nicht zugeordnet (6.284 minus 4.070 minus 81). Sie wirken auf rund 92.600 OrderItems, 10.617 Assets (397 Produkte) und 2.599 Preiseinträge. **Liste der fehlenden Produkte:** `docs/Produkte_ohne_EU_Counterpart.xlsx` (Blätter Assets, OrderItems_je_Jahr, Alle_Produkte_dedupliziert: 1.556 Produkte, davon 1.216 mit Code, den es in der EU gar nicht gibt, 331 nur als EUR-Variante, 4 mit USD-Variante ohne Trace-ID). Entscheidung: neu anlegen, auf EUR-Variante mappen oder Zeilen weglassen.

### 2.5 PricebookEntry (050), 2026-12-07
- **2 Läufe.** Lauf 1: 19.542 angelegt, 7.911 Fehler (2.599 Produkt fehlt, 2.799 existierende SAP-Standard-Einträge, 2.513 Sperrkonflikte). Lauf 2 (nur nicht-Standard): 1.675 nachgeladen, 1.007 Produkt fehlt.
- **Entscheidungen:** Bestehende EU-Standard-Einträge bekommen **nur die Trace-ID** (2.799, Preise nicht überschrieben, 2.730 weichen von den US-Preisen ab); 050 schreibt keine Standard-Einträge mehr. Die vorbefüllten Standard-Einträge der 81 neuen Produkte wurden aktualisiert (81 von 81).
- **Offen:** 2.599 Einträge ohne Produkt (1.592 Produkte), nach der Produktentscheidung erneut laufen lassen. Neue Produkte später: der automatisch erzeugte Standard-Eintrag braucht vor 050 die Trace-ID des US-Eintrags und den Preis (bisher 1) manuell.

### 2.6 Opportunity (060), 2026-12-07
- **Lauf 1** (Studio): 8.282 von 8.282, 0 Fehler. `OwnerId` ist in der Query (anders als bei Quote), Owner stimmen. Beträge, Datum, Namen, Owner geprüft.
- **Lauf 2** (nach den Quotes, für `SyncedQuoteId`, 2 Durchgänge): Durchgang 1: 695 von 926 erfolgreich, 231 scheiterten (199 Quotes mit inaktiven Produkten, 32 auf dem inaktiven NASH-Pricebook). Das NASH-Pricebook wurde dafür kurz aktiviert, danach wieder deaktiviert (CSV `Pricebooks_temporaer_aktivieren_EU_Prod.csv`). Durchgang 2: 10 von 231, 221 scheiterten an inaktiven Produkten.
- **Entscheidung:** Die Aktivierung von Produkten darf der Lauf-User nicht anfragen (Validierung `B2B_Active`, nur SAP). Die **221 Opportunities bleiben bewusst ohne `SyncedQuoteId`**. Quotes und Positionen sind vollständig migriert.

### 2.7 OpportunityLineItem (070), 2026-12-07
- **3 Läufe:** 2.632 von 3.137, dann 500 von 505, dann 5 von 5. Fehler: inaktive Pricebook-Einträge. Alle 3.137 Positionen sind migriert, Opportunity-Beträge stimmen.
- **Entscheidung:** Betroffene Preiseinträge werden **vorübergehend aktiviert** (Liste in der CSV, alle Läufe abwarten, dann wieder deaktivieren). Die 692 SAP-Standard-Einträge dürfen **nicht** aktiviert werden (nur drei wurden für OLI gebraucht).

### 2.8 Quote (080), 2026-12-07
- **3 Läufe:** 1.507 von 1.513 (6 scheiterten an ungültigen State-Werten), dann 3 von 6, dann 3 von 3. Alle 1.513 migriert, Summen stimmen.
- **Entscheidungen:** 126 Quotes mit ungültigen Länder- und Bundesland-Werten (JOM-125) wurden **in der Migration korrigiert, die US-Org blieb unverändert** (Transform; Liste `Quotes_Adressfehler_126.csv`). Mexiko/Chihuahua muss mit dem Integrationswert `CHI` geschrieben werden (Test mit Wegwerf-Accounts in FullCopy, "CH" und "CHH" scheitern). Ersteller-Fallback per Transform. `OwnerId` nicht in der Query (polymorph, brach den Lauf).
- **Owner:** 219 Quotes gehören dem Fallback-User. Für die übrigen **1.294** ist der Owner-Nachlauf **zurückgestellt**: Das Ändern des Quote-Owners braucht die Org-Einstellung `enableQuotesWithoutOppEnabled` ("Enable Quotes Without Parent Opportunities", Setup, Quote Settings). Diese wurde einmal am 2026-12-07 mit Freigabe für 38 Sekunden eingeschaltet und wieder ausgeschaltet (Vorbild FullCopy, Audit Trail). **Der Kunde (Ralf) möchte vor jeder Änderung dieser Einstellung gefragt werden.** Die Entscheidung, ob Quote-Owner fachlich gebraucht werden, liegt beim Projekt. Alle 10 Ziel-Owner haben inzwischen Lesezugriff auf Quote. Die Quotes hängen alle an einer Opportunity. Vorbereitete CSV: `python3 scripts/lead_owner_csv.py <out.csv> --sobject Quote --trace-field QuoteCrossOrgTraceID__c`.

### 2.9 QuoteLineItem (090), 2026-12-07
- 1 Lauf, 3.450 von 3.450, 0 Fehler. Felder und Quote-Summen stimmen. Preiseinträge wurden vorübergehend aktiviert.

### 2.10 Order (100), 2026-12-07 und Folgeläufe
- **1 Lauf:** 148.057 von 148.057, 0 Fehler, alle Felder verglichen. **Status bleibt `Draft`: Orders nie aktivieren** (der Statuswechsel löst den SAP-Versand aus).
- **Owner-Nachlauf** (Bulk-Upsert, 146.587 von 148.057): Der erste Durchgang scheiterte zu 73 % an `UNABLE_TO_LOCK_ROW` (DLRS-Rollups). **Die Wiederholung nach `AccountId` sortiert** brachte den Durchbruch (146.397 nach einem Durchgang, die letzten 190 einzeln). Ergebnis 146.587 von 146.587, 0 Abweichungen. **1.470 Orders (Sharon Futhey 1.381, Phillip Lemons 89) bleiben beim Lauf-User**, bis die beiden Lesezugriff auf Order haben.
- **Summenfelder:** Das Laden der OrderItems überschreibt vier Felder der Order mit 0 (`Sales_Order_Amount__c`, `Effective_Total_Cost__c`, `Order_Level_Discount__c`, `Total_of_Discountable_Item__c`, verursacht durch DLRS-Rollups auf OrderItem). Ein **Order-Update stellt die Quellwerte wieder her** (Annahme im Pilot mit 200 Orders bestätigt). Läufe: 2025 und 2026 (44.959 Orders, davon 119 neu angelegt) und 2020 bis 2024 (103.201 Orders), jeweils 0 Fehler, 0 Abweichungen bei den Summenfeldern. `TotalAmount` weicht bei 3.372 (2025/2026) und 13.175 (2020 bis 2024) Orders ab, erwartet durch fehlende Positionen (Produkte).
- **Merke:** Nach jedem späteren Nachladen von OrderItems muss `100_Order` für die betroffenen Jahre erneut laufen (per `--export` mit `EffectiveDate`-Filter).

### 2.11 OrderItem (111 bis 117), nach Jahr geteilt
Blöcke je Jahr, weil die DLRS-Rollups bei großen Läufen Sperrkonflikte (`UNABLE_TO_LOCK_ROW`) erzeugen. Je Block mehrere Läufe, bis "Successful" nicht mehr steigt; die Läufe laden nur das Fehlende nach. Reihenfolge: **2026, 2025, dann 2024, 2023, 2022, 2021, 2020** (die ersten beiden zuerst auf Wunsch).

| Jahr | Läufe | Quelle | EU | Fehlen | Grund der fehlenden |
|---|---|---|---|---|---|
| 2026 | 3 + 5 für negative Mengen (inkl. Abgleichlauf) | 77.183 + 1.195 negativ | 74.550 | etwa 3.830 | Produkt fehlt, 12 Order fehlt |
| 2025 | 3 + 2 für negative Mengen | 90.507 + 1.596 | 84.186 | 7.931 | Produkt fehlt |
| 2024 | 3 | 88.045 | 77.848 | 10.197 | Produkt fehlt |
| 2023 | 3 | 87.274 | 72.644 | 14.630 | Produkt fehlt |
| 2022 | 3 | 78.335 | 64.647 | 13.688 | Produkt fehlt |
| 2021 | 2 | 61.880 | 52.333 | 9.547 | Produkt fehlt |
| 2020 | 2 | 64.737 | 31.933 | 32.804 | Produkt fehlt (450 Produkte) |

- **Abgleich:** Alle Blöcke feldweise gegen die Quelle verglichen (Menge, Preis, Termine, Beschreibung, Total Cost, SAP-Felder, Item, Invoice, Produktname, CreatedDate, `Product_Invoiced__c`): **0 Abweichungen**. Die Fehler in den Update-Durchgängen (200 bis 1.000 je Job) hinterließen keine Lücken.
- **Entscheidungen:** Preiseinträge für OrderItem müssen **nicht** aktiv sein (disproved: 692 SAP-Einträge brauchen keine Aktivierung). Negative Mengen waren zuerst ausgelassen (`Quantity >= 0` in den Configs), weil "Enable Negative Quantities" (Setup, Order Settings, `enableNegativeQuantity`) aus war. Der Kunde hat es eingeschaltet. 2026 und 2025 wurden per `--export` mit `Quantity < 0` geladen, in den Configs 111 bis 115 ist der Filter entfernt, 116 und 117 sind unverändert.
- **Besonderheit 2026:** Bei 53 Positionen (28 Orders) scheiterte SFDMUs REST-Insert dauerhaft mit "Missing value for required field(s): Order", obwohl die Order existiert. Ein **direkter Einzel-Insert** mit derselben Nutzlast ging durch. Die 53 wurden so angelegt (zwei davon ohne Audit-Felder, deshalb `CreatedDate` 2026-12-07 statt 2026-11-12; nicht nachträglich änderbar). Ursache im SFDMU-Insert nicht geklärt.
- **Offen:** rund 92.600 Positionen ohne Produkt in der EU (Produktentscheidung), 12 Positionen 2026 ohne EU-Order (Delta). Nach dem Nachladen: `100_Order` erneut.

### 2.12 Asset (120), 2026-12-07
- **2 Läufe:** Lauf 1: 45.331 von 45.331, 0 Fehler. Lauf 2: Insert nichts mehr, der Update-Durchgang scheiterte komplett an `Too many future calls: 51`: Der `SC_AssetTrigger` sendet bei **jedem Update** eine `CHANGEDATA`-Nachricht an das produktive SAP (ausgenommen Profil "SAP Integration" und AutomatedProcess). Geprüft (AsyncApexJob): der Migrationsuser hat nichts gesendet. **120_Asset nie wieder laufen lassen.**
- **Entscheidungen:** Die Validierung `Asset_Name_max_40_Chars` ist nicht umgehbar: 9.888 Namen länger als 40 Zeichen wurden auf 40 gekürzt, der volle Name steht in der Description ("Originalname: …"). Der Insert-Trigger ersetzt bei etwa 975 Assets die Adresse durch die Account-Lieferadresse.
- **Offen:** **10.617 Assets ohne Produkt** (397 Produkte fehlen in der EU; Liste: `docs/Assets Produkte ohne EU Counterpart.csv` und Blatt "Assets" in `docs/Produkte_ohne_EU_Counterpart.xlsx`). Nur per Update durch einen User mit SAP-Integration-Profil oder Löschen und Neuanlegen möglich, abhängig von der Produktentscheidung. Kein Update mit dem Migrationsuser (SAP-Versand).

### 2.13 Case (130)
Chronologie und Entscheidungen (Projektverantwortlicher): Record Type **Support_General**, Cases mit Asset/Account-Abweichung **ohne `AssetId`** laden, restricted Picklists **zuerst leer**, später nachladen, **offene Cases zuletzt**.
- **Lauf 1** (Studio, mit alter Config ohne `IsClosed`-Filter): Studio meldete 42.025 eingefügt, "0 Fehler". Tatsächlich scheiterten **6.531 Inserts** (Asset gehört nicht zum Account 3.108, restricted Picklists 3.423). **Die Studio-Kennzahl ist nicht verlässlich, immer die Fehler im Bulk-Job lesen** (`sf data bulk results --job-id …`). Dabei kamen 653 offene Cases schon in die EU.
- **Config danach:** `AssetId` wird für 3.467 Cases (Liste `Cases_ohne_Asset_wegen_Account_Abweichung.csv`) per Transform geleert; restricted Werte (SL_T, Service_Case_Escalation, Service_Case_Type, SunLync_Software_Build/Version, Service_Resolution) werden geleert; `Sunlync_Case_Reason__c` hängende geschützte Leerzeichen per ValueMapping bereinigt; Ersteller-Fallback (23 User); `IsClosed = true` im Filter.
- **Record Type:** SFDMU **setzt den Record Type nicht** (4 Varianten getestet: DeveloperName, feste Id, ValueMapping auf `RecordTypeId` mit Namen, Quell-Id, Ziel-Id). Der Default des Lauf-Users (Support_BeNeLux) lässt sich nicht ändern. Deshalb: Insert als BeNeLux, danach **Bulk-Update (nur Trace-ID und `RecordTypeId`) auf Support_General** (41.637 + 196 + 200 Pilot + 3 = alle 42.036). Der BeNeLux-Flow `SC_Benelux_Case_Trigger` kürzt beim Insert den Betreff auf 40 Zeichen und setzt `Language__c` ("English") und `Global_Visibility__c`; **Betreffs wurden aus der Quelle wiederhergestellt** (7.798 + 25 + 3). Voraussetzung: "Support General" muss im Permission Set für den Lauf-User verfügbar sein (ist freigegeben).
- **Pilot 200 geschlossene Cases** (live, nach Freigabe): 200 von 200, 0 Mails, 0 Milestones. **Lauf 2** (Studio, Filter auf geschlossene): alle fehlenden angelegt. **3 Cases** scheiterten an `Error_Code__c` (abhängiges Picklist, nur bei `Service_Case_Reason__c` = "Error Code"); der Fehlercode wurde bei diesen 3 geleert (Werte `E104/#420`, `E170` stehen in den Ergebnissen).
- **Offene Cases:** 651 aus Lauf 1 schon in der EU geprüft (keine Milestones, Entitlements oder Mails, Priorität unverändert), 196 fehlende in Pilot (20) und Rest (176) geladen.
- **Owner-Nachlauf:** 42.036 von 42.036 (20.547 passender User, 8.691 Fallback wegen fehlendem User, 12.798 Fallback wegen US-Queue). **8 US-Queues** (Technician, SunLync Level 1 bis 3, Advanced Service Queue, Enhancement Request, Implementation, Support Level 1) wurden auf die **gleichnamigen EU-Queues** umgestellt (2.971 Cases). **Nie gesetzt werden die EU-Queues Support DE & RoW und Support BeNeLux.**
- **Endstand:** EU 42.036 von 42.040, alle Support_General, 0 Entitlements, Betreffs stimmen.
- **Offen:** Queues **Customer Support** (9.826 Cases, 2 offen) und **Support Level 2** (1 Case) haben keine EU-Entsprechung, die Cases liegen beim Fallback-User (Entscheidung: `Case_Queues_ohne_EU_Gegenstueck.csv`). Restricted Picklists nachladen (Entscheidungsliste `Case_Picklist_Mapping_Entscheidung_EU_Prod.csv` ist **nicht ausgefüllt**). 3.467 Cases ohne Asset. 610 fehlende Parents (meist `Customer_Support_Agent__c`, bleiben leer). 4 neue US-Cases (Delta).

### 2.14 Task und Event (140, 150), 2026-12-07
- **Voraussetzung:** Das Trace-Feld `ActivityCrossOrgTraceID__c` auf Task und Event hat der Kunde bzw. Projektverantwortliche deployt (zuvor ⛔ blockiert).
- **Event:** 1 Lauf live, 49 von 49, 0 Abweichungen.
- **Task:** Simulation zeigte 2.329 Tasks mit unauflösbarem Ersteller (Fallback-Liste hatte nur 6 User): erweitert auf 29 User. Pilot 200 (live, 0 Abweichungen). Gesamtlauf in Studio: Insert 49.037 verarbeitet, 3 fehlgeschlagen; 49.234 von 49.238 in der EU. **Entscheidung: Die 3 wiederkehrenden Tasks werden ausgelassen** (einzige `IsRecurrence = true`, Duplikat-Fehler auf dem Trace-Feld beim Insert, vermutlich weil Salesforce die Folgeaufgaben mit dem Trace-Wert anlegt).
- **Nachläufe:** Owner 49.234 von 49.234 (Task) und 49 von 49 (Event). **WhoId/WhatId** per `scripts/activity_link_csv.py`: Pilot 200 (an den 99 betroffenen Cases änderte sich kein Feld), dann 47.638 Tasks und 6 Events; Durchgang 1 mit 3.200 Sperrkonflikten, Durchgang 2 holte sie nach, **0 Abweichungen**. Nicht abbildbar (bleiben ohne Bezug): 598 Tasks an ListEmail, 3 an Campaign, 30 mit fehlendem Ziel (u. a. konvertierte Leads).
- **Offen:** 1 neuer Task (Delta).

---

## 3. Rückbau und Aufräumen

- **Pricebook NASH-2024:** kurz aktiviert (für `SyncedQuoteId`), am 2026-12-07 wieder deaktiviert.
- **142 temporär aktivierte Preiseinträge** (CSV `Preiseintraege_temporaer_aktivieren_EU_Prod.csv`, 1.290 Einträge geführt): **am 2026-12-08 alle deaktiviert** (142 von 142, nachgeprüft), `Deaktiviert_am` gepflegt. Falls später Opportunity- oder Quote-Positionen für neue Produkte nachgeladen werden, müssen die dafür nötigen Einträge wieder aktiviert werden. Ein erneuter 050-Lauf setzt `IsActive` zurück.
- **Noch offen:** Standardwährung des Lauf-Users wieder auf EUR (nach dem Delta-Lauf).

---

## 4. Offene Punkte (priorisiert)

**Entscheidungen**
1. **Produkte:** 2.133 nicht zugeordnete US-Produkte: neu anlegen, auf EUR-Variante mappen oder Zeilen weglassen. Wirkt auf rund 92.600 OrderItems, 10.617 Assets (397 Produkte), 2.599 Preiseinträge. Danach: 050 erneut, OrderItems je Jahr erneut, `100_Order` erneut, Asset nur über SAP-Integration-User oder Neuanlage.
2. **Case, restricted Picklists:** `Case_Picklist_Mapping_Entscheidung_EU_Prod.csv` ausfüllen (48 Zeilen), danach die leer gelassenen Werte nachladen (löst Flows und Trigger erneut aus).
3. **Case, Queues:** Customer Support (9.826 Cases) und Support Level 2 (1): wohin?
4. **Quote-Owner:** fachlich gebraucht? Wenn ja: Kunde (Ralf) schaltet `enableQuotesWithoutOppEnabled` kurz ein, wir führen den Nachlauf aus, er schaltet wieder aus.
5. **Lead:** 1.073 konvertierte Leads (weglassen oder gesondert), Dubletten gegenüber vorhandenen EU-Daten (Leads 10.359, Opportunities 259 im Ziel).
6. **SAP-Pricebook-Einträge mit Preis 1** (81 automatisch erzeugt): behalten, löschen oder mit echtem Preis füllen (Klärung mit dem Kunden).
7. **Account, Order, Quote, Asset:** Owner fehlender US-User prüfen (kein Fallback-Transform in diesen Configs; Account-Owner nie geprüft).

**Berechtigungen**
8. Sharon Futhey und Phillip Lemons brauchen Lesezugriff auf Order, dann Owner für 1.470 Orders nachziehen (CSV neu erzeugen: `scripts/lead_owner_csv.py --sobject Order`).

**Delta und Abschluss**
9. **Delta-Lauf** für alles, was in der US-Org seit den Läufen neu entstanden ist (die US-Org wird weiter bearbeitet): Case (4 neu, einzelne Status geändert), Task (1), Order (119 bereits angelegt, 16 EU-Orders mit Trace-Id, deren `EffectiveDate` sich in der Quelle geändert hat), 12 OrderItems ohne Order, Lead, Opportunity usw. Ablauf je Objekt: Simulation, dann die Standard-Configs (Upsert, nur Neues und Geändertes wird gesetzt).
10. **Standardwährung des Lauf-Users auf EUR** zurückstellen (nach dem Delta-Lauf).
11. **Schlussabstimmung** über alle Objekte (Anzahl, Stichproben), Aufräumen von Testdaten, Push des Branches `feature/eu-prod-migration` (alle Commits sind lokal, nichts ist gepusht; die untracked Dateien `docs/JK_Field_Guide_Lead_Mapping_v6.xlsx` und `docs/Assets Produkte ohne EU Counterpart.csv` sind nicht von der Migration und gehören nicht in den Commit).
12. ContentVersion (160, 1.117 Dateien) ist nicht im Arbeitsauftrag.

---

## 5. Lehren und Stolpersteine

- **Studio-Kennzahl "0 Fehler" ist unzuverlässig.** Nach jedem Lauf die Fehler im Bulk-Job lesen und gegen die Quelle zählen (Case: 6.531 stille Fehler, Task: 3 stille Fehler).
- **Die sf CLI liefert max. 50.000 Zeilen je Abfrage.** Bei großen Objekten nach `Id` seitenweise abfragen (30.000 bis 40.000 je Seite), sonst werden Abgleiche und Owner-CSVs unvollständig.
- **DLRS-Rollups verursachen `UNABLE_TO_LOCK_ROW`** bei Order, OrderItem, Task und Case. Hilfen: mehrere Läufe, nach dem Parent sortierte Bulk-CSVs (bei Order entscheidend), Blöcke nach Jahr, nie zwei Läufe parallel.
- **Asset nie wiederholen** (SAP-Versand bei jedem Update). **Orders nie aktivieren.** **030_Product2 nie laufen lassen.**
- **SFDMU setzt `RecordTypeId` nicht** und meldet bei einzelnen Insert-Gruppen irreführende Fehler (Order, Case); Einzel-Insert hilft zur Diagnose.
- **Abhängige Picklists** (z. B. `Error_Code__c`) und **Record-Type-abhängige Werte** prüfen, nicht nur "Wert existiert".
- **Geschützte Leerzeichen (NBSP)** in US-Werten machen Picklist-Werte ungültig.
- **Jede Änderung an Org-Einstellungen in der EU Prod** (Quote, Order, Berechtigungen, Produktaktivierung) vorher mit dem Kunden (Ralf) abstimmen. Jede Einstellung, die wir geändert haben, steht im Ergebnisdokument mit Zeitpunkt und Audit-Trail.
- **Hooks:** In dieser Umgebung dürfen Salesforce-Quelldateien nicht per Shell-Befehlen gelesen werden (Python oder Sub-Agenten nutzen); Agent-Aufrufe brauchen `model` und die Zeile "Abydos search: not needed".
- **Temporäre Dateien** (CSV mit Owner-Zuordnung, Pilot-Exports, Fehlerauswertungen) liegen im Scratchpad dieser Sitzung und sind **nicht** im Repo. Die Skripte `scripts/lead_owner_csv.py` und `scripts/activity_link_csv.py` erzeugen sie jederzeit neu. Wichtige Listen für den Kunden liegen als CSV in `docs/`.

---

## 6. Schnellstart für den Kollegen

1. Repo `JK-OrgMergeMigration`, Branch `feature/eu-prod-migration`, zuerst `CLAUDE.md` und die drei Dokumente oben lesen.
2. Orgs prüfen: `sf org list` (Aliase `us-prod`, `JK EU Prod`).
3. Simulation eines Objekts: `cd sfdmu && ./run.sh <Ordner>`. Live nur nach Freigabe: `./run.sh <Ordner> --live` (Bestätigung durch Eintippen des Ziel-Alias) oder über Migration Studio (`npm run sfdmu:gui`).
4. Gefilterter Lauf: eine Kopie der `export.json` mit angepasstem `WHERE` erzeugen und mit `./run.sh <Ordner> --export <datei>` starten.
5. Owner-Nachlauf: `python3 scripts/lead_owner_csv.py <out.csv> --sobject <Objekt> --trace-field <Trace-Feld>`, prüfen (Lesezugriff der Ziel-Owner), dann `sf data upsert bulk …`.
6. Nach jedem Lauf: Bulk-Job-Fehler lesen, Anzahl und Felder gegen die Quelle abgleichen (seitenweise), Ergebnis in `Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md` und die Zeile in `Migration_ToDo_EU_Prod.md` eintragen, lokal committen (keine Co-Author-Zeile).
