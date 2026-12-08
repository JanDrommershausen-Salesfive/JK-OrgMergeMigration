# Migration US → JK EU Prod: Ergebnisse und offene Punkte

Stand: 2026-12-06. Ziel ist `JK EU Prod` (`00D7Q00000Ch276UAB`), Quelle `us-prod`.
Account und Contact sind bereits angelegt (durch Elnazar). Als Nächstes folgt `015_Lead`.

Die Prüfungen unten stammen aus `describe` und Abfragen gegen beide Orgs mit unserem Login. Ein `describe` unterscheidet nicht
zwischen "Feld existiert nicht" und "Feld ist per Berechtigung nicht sichtbar".

## Freigabe der Produktivorg als Ziel

- `migration.project.json` enthält `allowedProductionTargetOrgIds` mit der EU Prod. Das hebt die Sperre für Migrationsläufe auf
  (Studio und `sfdmu/run.sh`). Der Org Cleaner löscht in Produktivorgs weiterhin nie.
- Beschreibung der Funktion: [Feature_Org_Auswahl_und_Projektunabhaengigkeit.md](Feature_Org_Auswahl_und_Projektunabhaengigkeit.md).

## User-Mapping und Fallback-User

- Das Cross-Reference-Feld auf dem User heißt in der EU Prod `old_US_SF_ID__c` (External ID, String 18). In CDEV5 hieß es
  `Legacy_User_id__c`. Alle `export.json` (010 bis 150) und `015_Lead` mappen jetzt `Id → old_US_SF_ID__c`. Läufe gegen CDEV5 gehen damit nicht mehr.
- Fallback-User in der EU Prod: `005Ty00000fi8bnIAA` ("US Data Migration"), `old_US_SF_ID__c` = `005Dn000008FyWSIA0` (US-User "System").
  Der Transform ersetzt sechs US-User bei `OwnerId` und `CreatedById` durch diese ID. Eingetragen wurde der Wert vom EU-Admin.
- Von 120 US-Usern haben 65 ein Gegenstück in der EU (alle aktiv). 55 fehlen, davon 49 inaktiv. Der Fallback deckt nur die sechs hartkodierten User ab.
  Offen: Fallback-Transform für Account, Opportunity, Order, Quote und Asset, und die Abdeckung der 55 fehlenden User.
  Owner fehlender User: Case 8.691, Order 8.653, Task 2.306, Contact 1.644, Lead 1.512, Opportunity 1.369, Account 1.157, Quote 219 (Stand Abfrage us-prod).

## Cross-Org-Trace-Felder in der EU Prod

| Objekt | Feld | Stand |
|---|---|---|
| Account | `AccountCrossOrgTraceID__c` | vorhanden |
| Contact | `ContactCrossOrgTraceID__c` | vorhanden |
| Lead | `LeadCrossOrgTraceID__c` | vorhanden (nach Permission Set sichtbar) |
| Case | `CaseCrossOrgTraceID__c` | vorhanden (nach Permission Set sichtbar) |
| Task | `ActivityCrossOrgTraceID__c` | **fehlt**, Feld ist auf dem Objekt nicht angelegt |
| Event | `ActivityCrossOrgTraceID__c` | **fehlt**, Feld ist auf dem Objekt nicht angelegt |
| OpportunityLineItem | `OpportunityProductCrossOrgTraceID__c` | vorhanden. Die Configs 070 und 090 verwendeten `OpportunityLineItemCrossOrgTraceID__c` und sind angepasst |

Task (140) und Event (150) können erst laufen, wenn das Feld angelegt ist (Text 18, External ID, Unique) und im Permission Set steht.

## Weitere Felder in den Configs, die in der EU Prod nicht sichtbar sind

- `ContentVersion.Language` (160_ContentVersion): nicht vorhanden oder nicht freigegeben. Entscheidung offen: im Permission Set freigeben oder aus der Query nehmen.
- `OpportunityLineItem.Discount` (070): war nicht im Permission Set, ist nach der Freigabe sichtbar.

Nur lesbare System- oder berechnete Felder (`ExpectedRevenue`, `OrderNumber`, `ContentSize`, `ContentSizeLong`, `FileExtension`, `FileType`) brauchen keine Freigabe,
SFDMU überspringt sie.

## Lead (015_Lead): Lauf vom 2026-12-06

**Vorgehen:** Owner werden in zwei Schritten gesetzt. `Lead.OwnerId` ist polymorph (User oder Queue). SFDMU fragt dann im Ziel `Owner.<External-ID-Feld>`
ab, und `old_US_SF_ID__c` gibt es auf der Owner-Relation nicht (Fehler `No such column 'old_US_SF_ID__c' on entity 'Name'`).
Der Match über `Name` oder E-Mail scheidet aus: In der EU gibt es Dubletten (z. B. Shauna Priddy ×3, Angela Jackson ×2, Charles Lerebours ×2,
Lynetta Romine ×2), und der Fallback würde nicht auf `US Data Migration` zeigen. Getestet und verworfen: `excludedObjects` für Group,
EU-User-IDs direkt per Transform setzen (SFDMU meldet "Missing parent").

1. `sfdmu/015_Lead/export.json` lädt die Leads ohne `OwnerId` (kein User-Block, kein Owner-Transform). Die Leads gehören dann dem Lauf-User.
2. Owner-Nachlauf: `scripts/lead_owner_csv.py <csv>` erzeugt `LeadCrossOrgTraceID__c, OwnerId` (Owner über `old_US_SF_ID__c`, sonst Fallback)
   nur für Leads, die im Ziel existieren. Geschrieben wird mit
   `sf data upsert bulk --sobject Lead --file <csv> --external-id LeadCrossOrgTraceID__c --target-org "JK EU Prod"`.
   Die CSV braucht LF-Zeilenenden, sonst bricht der Bulk-Job ab (CRLF wurde im Skript korrigiert).

**Ergebnis (Live-Lauf im Studio, danach Nachlauf):**

| Kennzahl | Wert |
|---|---|
| Leads in der Quelle | 4.470 |
| Angelegt in der EU Prod | 3.397 (alle mit `LeadCrossOrgTraceID__c`) |
| Fehlgeschlagen | 1.073 |
| Owner-Nachlauf | 3.397 von 3.397 erfolgreich |
| Owner Fallback `US Data Migration` | 958 |
| Owner gemappter EU-User | 2.439 (13 User) |

- **Fehler (1.073):** alle `FIELD_INTEGRITY_EXCEPTION: Converted Account empty for a Converted Lead`. Es sind genau die konvertierten Leads
  (`IsConverted = true`, Status `Qualified`). Salesforce legt sie ohne konvertierten Account nicht an. Die "6.794 updated" im Studio sind zwei
  Folgeläufe auf die 3.397 angelegten Leads, keine zusätzlichen Updates.
- **Salutation:** kein `#N/A` im Ziel (nur ein Artefakt der Simulation).
- **Industry (erledigt):** 63 Leads kamen mit `Industry = 'Others'` an. Das ValueMapping `Others → leer` greift in SFDMU nicht (leerer Zielwert wird
  nicht angewendet), und der Wert existiert in der EU nicht (Picklist nicht restricted, daher wurde er akzeptiert). Bereinigt per Bulk-Update
  (`Industry` auf leer, nur Leads mit Trace-ID): 63 von 63 erfolgreich, danach 0 Leads mit `Others`. Das Mapping ist nicht repariert: Bei einem
  erneuten Lead-Lauf kommt `Others` wieder an. Lösung offen, z. B. ein Transform in der Config.

**Offen bei Lead:**
- Konvertierte Leads (1.073): weglassen (`WHERE IsConverted = false`) oder gesondert anlegen. Fachliche Entscheidung.
- `Others → leer` im ValueMapping dauerhaft lösen (Transform in der Config), damit ein weiterer Lauf den Wert nicht erneut schreibt.
- Dubletten gegenüber den 10.359 schon vorhandenen EU-Leads sind nicht geprüft.
- `Salutation`: `Dr.` (5) und `Mrs.` (2) gibt es im Ziel nicht (Feld nicht restricted, die Werte wurden angelegt).

## Lead (015_Lead): Befunde der Vorprüfung (vor dem Lauf)

- `LeadSource`, `Industry` und `Reason__c` sind per ValueMapping vollständig abgedeckt. `Reason__c` ist im Ziel restricted.
- `Salutation`: `Dr.` (5 Leads) und `Mrs.` (2) gibt es im Ziel nicht. Das Feld ist nicht restricted. Entscheidung offen: so lassen oder auf `Ms.`/`Mr.` mappen.
- Im Ziel gibt es bereits 10.359 Leads (Quelle 4.470). Die Config prüft keine Dubletten.
- Alle Owner der Quell-Leads sind über das User-Mapping oder den Fallback abgedeckt.

## Opportunity (060_Opportunity): Vorprüfung und Simulation vom 2026-12-06

Reihenfolge und Stand aller Objekte: [Migration_ToDo_EU_Prod.md](Migration_ToDo_EU_Prod.md).

**Was passt**
- Alle Felder der Query sind im Ziel vorhanden und schreibbar. `OpportunityCrossOrgTraceID__c` ist External ID und unique. Nur `ExpectedRevenue` ist nicht
  schreibbar (System-Feld, Betrag mal Wahrscheinlichkeit), SFDMU überspringt es; das lässt sich per Berechtigung nicht öffnen.
- `StageName`, `Type` und `JK_Department__c` (restricted) sind nach dem ValueMapping vollständig abgedeckt. Es gibt nur den Record Type Master.
- Alle 8.282 Opportunities haben einen Account, und alle diese Accounts existieren in der EU (19.017 mit Trace-ID).

**Owner:** Sieben US-User ohne EU-Gegenstück (alle inaktiv: Bill Niesciur, Eric Matras, Tom Niesciur, Hope Tyler, Natalie Owens, Andy Hubbard, Bill Guerra)
besitzen 1.369 Opportunities und haben 1.388 angelegt. Die Config hatte keinen Fallback-Transform (anders als Contact, Case, Task, Event und Lead).
Er ist jetzt für `OwnerId` und `CreatedById` ergänzt (alle sieben auf `005Dn000008FyWSIA0`, im Ziel der Fallback-User `005Ty00000fi8bnIAA`).
Hope Tyler (`005Dn000007jbluIAA`) kommt gegenüber der Lead-Liste neu dazu. `Opportunity.OwnerId` ist nicht polymorph, das Lead-Problem tritt hier nicht auf.
Simulation: alle 8.282 Owner werden aufgelöst.

**Simulation (Exit 0, nichts geschrieben):** 8.282 Datensätze, 7.215 Missing-Parent-Zeilen aus drei Durchgängen, bezogen auf zwei Lookups:
- `Pricebook2Id`: 1.479 Opportunities, 13 Pricebooks. Die EU hat 16 Pricebooks, aber keines mit `Pricebook2CrossOrgTraceID__c`. Erst nach `040_Pricebook2` lösen sich die Verweise
  auf. Eine Ausnahme ist das US-Standard-Pricebook (36 Opps): `040_Pricebook2` migriert nur `IsStandard = false`, das EU-Standard-Pricebook hat keine Trace-ID.
- `SyncedQuoteId`: 926 Opportunities. Quotes gibt es in der EU noch nicht (0 mit Trace-ID). Die Verknüpfung entsteht erst mit einem zweiten Lauf nach `080_Quote`.

**Entscheidung `LeadSource` (nicht übernommen):** Das ValueMapping der Opportunity hat kein Mapping für `LeadSource`. In der Quelle kommen 34 Werte vor, die meisten gibt es im Ziel
nicht (z. B. `Prospection` 3.949, `JK Shop` 1.587, `Customer` 879, `Trade Show & Event` 545, `Website US` 428). Das Ziel-Feld ist nicht restricted, die Werte würden unverändert
geschrieben, wie bei Lead `Others`. Das Lead-Mapping mit 39 Zeilen (`sfdmu/015_Lead/ValueMapping.csv`) könnte man übernehmen. Das ist bewusst **nicht** geschehen, die Opportunities
werden vorerst ohne Mapping geladen. Offen, ob man die Werte später nachträglich bereinigt.

**Offen bei Opportunity:**
- Vor dem Live-Lauf `040_Pricebook2` laufen lassen. Zweiter Lauf von 060 nach `080_Quote` (`SyncedQuoteId`).
- Entscheidung zum Standard-Pricebook (Trace-ID auf dem EU-Standard-Pricebook setzen oder so lassen).
- Dubletten: In der EU gibt es bereits 259 Opportunities (keine mit Trace-ID), die Config prüft keine Dubletten.

## Währung, Standard-Pricebook und Produkte (Stand 2026-12-06)

Reihenfolge und Stand: [Migration_ToDo_EU_Prod.md](Migration_ToDo_EU_Prod.md). Automatisierung auf Product2:
[technical-documentation/Product2/Product2_Automatisierung_Auswertung.md](technical-documentation/Product2/Product2_Automatisierung_Auswertung.md).

**Währung**
- Die US-Org hat nur USD (kein Währungsfeld), die EU ist Multi-Currency (Unternehmenswährung EUR, USD aktiv). Nur `010_Account` setzt `CurrencyIsoCode`
  (per Mock auf USD). Bei allen anderen Objekten bestimmt die Standardwährung des Lauf-Users die Währung.
- In FullCopy hat `Salesfive DevOps` die Standardwährung USD, deshalb kam dort alles in USD an (Pricebook-Einträge, Opportunities, Leads). In der EU Prod stand er auf EUR:
  die 3.397 migrierten Leads kamen in EUR an und wurden per Bulk-Update auf USD korrigiert (3.397 von 3.397).
- Der Lauf-User wurde danach auf USD gestellt (Abfrage bestätigt). Nach der Migration wieder auf EUR zurückstellen. Nach jedem Lauf die Währung je Objekt nachzählen.

**Standard-Pricebook:** `040_Pricebook2` migriert nur `IsStandard = false`, `050_PricebookEntry` aber alle Einträge, auch die 5.310 des US-Standard-Pricebooks (22.143 weitere in anderen Pricebooks).
Ohne Trace-ID auf dem EU-Standard-Pricebook finden sie keinen Parent. Gesetzt: `Pricebook2CrossOrgTraceID__c` = `01sDn000005iM1XIAU` auf `01s7Q00000JZzeHQAT`, wie in FullCopy.

**Produkte: Zuordnung über die Trace-ID**
- Die EU hat pro `ProductCode` meist zwei Produkte: ein EUR-Material (SKU = Code) und eine USD-Variante (Vertriebskanal `01`, oft inaktiv). Der Match über `ProductCode` allein ist daher nicht eindeutig
  (nur 319 eindeutige Treffer), mit zusätzlichem Filter `CurrencyIsoCode = USD` sind es 4.071.
- Einteilung der 6.284 US-Produkte: eindeutig 4.071, nicht in der EU 1.728, nur als EUR-Variante in der EU 482, mehrdeutig 3.
- Konflikt: Die beiden US-Produkte mit Code `1502544-03` (aktiv `01tVQ00000KqrEQYAZ`, inaktiv `01tDn000004Fu2NIAS`) treffen dasselbe EU-Produkt `01tJz00000K0Z2JIAV`. Das aktive gewinnt, das inaktive bleibt unzugeordnet. Damit **4.070** Zuordnungen.
- Umsetzung: `ProductCrossOrgTraceID__c` auf den bestehenden EU-Produkten gesetzt (Bulk-Update, nur dieses Feld): Pilot mit 200, danach der Rest mit 3.870 in einem Job. 0 Fehler.
  Vorher-Nachher-Vergleich (171 Felder): keine inhaltliche Änderung, nur 3 Mal die Reihenfolge in `B2B_SubstitutedProducts__c` (beim geprüften Beispiel gleiche 9 Einträge). Product2 (34.488) und PricebookEntry (91.275) unverändert.
- **`030_Product2` darf nicht wie konfiguriert laufen:** Ein Upsert aller Felder würde `Name`/`IsActive` auf SAP-Produkten ändern und an der Validierung scheitern oder SAP-Stammdaten überschreiben.
  Für die Zuordnung braucht es kein 030, `050_PricebookEntry` findet die Produkte über die Trace-ID.

**Nicht zugeordnete Produkte (2.213) werden gebraucht:**

| Objekt | Zeilen | betroffene Produkte |
|---|---|---|
| OpportunityLineItem | 1.506 | 77 |
| QuoteLineItem | 1.603 | 72 |
| OrderItem | rund 95.600 (von 550.648) | rund 1.626 |
| PricebookEntry | 3.402 | rund 1.670 |

Entscheidung offen: neu anlegen, auf die EUR-Variante mappen (482 Produkte) oder die Zeilen weglassen.

**Automatisierung auf Product2 (aus der Auswertung):** `ProductTrigger` (alle Insert-/Update-Kontexte), 9 aktive Record-Triggered Flows, 2 Validierungsregeln (`B2B_Active`, `B2B_ProductName`), keine Workflow Rules,
kein Bypass für unseren User.
- Nur Trace-ID updaten: unkritisch (Nebenwirkungen: wertneutraler Selbst-Update durch `B2B_Product_Filter_flow`, Neuberechnung von Ersatzprodukten).
- Neue Produkte anlegen: kritisch, nicht blockiert. Je Produkt 2 PricebookEntries (Standard und "SAP Pricebook", Preis 1), fünf Kategoriefelder auf `OO`, mögliche Katalog-Zuordnung (Annahme des Agenten).
- Alle Felder updaten (so wie ein unverändertes 030): blockiert (Validierung, Profil ohne `SAP_Integration`).
- Nicht gelesen: `EvaluateAndMarkProductsJob`, `ProductMediaTrigger`, `EntitlementProductTrigger`. Die Auswertung wurde nicht per Testlauf bestätigt.
- Einschätzung (noch nicht geprüft): Die automatisch erzeugten Standard-Einträge könnten mit `050_PricebookEntry` kollidieren (Duplikate), wenn neue Produkte angelegt werden.

## Neu angelegte USD-Produkte für Opportunity- und Quote-Positionen (2026-12-07)

**Umfang:** Für `070_OpportunityLineItem` und `090_QuoteLineItem` fehlten 81 US-Produkte (49 nicht in der EU, 32 nur als EUR-Variante in der EU). Entscheidung: alle 81 als **USD-Produkte neu anlegen**,
auch die 32 mit EUR-Variante (die zugeordneten 4.070 hängen durchgehend an USD-Varianten, ein Mapping auf EUR wäre ein Bruch). Erst Test mit 3 Produkten (aktiv, inaktiv, "nur EUR in EU"), dann die restlichen 78.
Durchgeführt mit `run.sh 030_Product2 --export <generierte Datei> --live` mit einer auf die jeweiligen Produkt-IDs eingeschränkten Query. Die gespeicherte `030`-Config wurde nicht verwendet und nicht geändert.

**Ergebnis:** 81 von 81 angelegt, 0 Fehler. Alle USD, `Name`, `ProductCode`, `IsActive`, SKU und Beschreibung stimmen mit der Quelle überein, Ersteller `Salesfive DevOps`.
Das inaktive Testprodukt wurde ohne Validierungsfehler angelegt. Product2 34.488 → 34.569.

**`Family` wurde bewusst nicht geschrieben:** Die US-Werte (Tanning, Wellness, Parts, Used Equipment, Marketing) gibt es in den aktiven EU-Werten nicht. Die EU nutzt das Feld kaum
(34.318 von 34.488 Produkten leer, alle 4.070 zugeordneten leer). Die 81 Produkte haben `Family` leer.

**Nebenwirkung der Product2-Automatisierung (bestätigt im Test):** Je neuem Produkt entstehen automatisch
- 2 Pricebook-Einträge, "Standard Price Book" und "SAP Pricebook", jeweils **Preis 1 USD**, aktiv, ohne Trace-ID (PricebookEntry 91.275 → 91.437, genau +162 bei 81 Produkten);
- `B2B_Sparepart_Product_Category__c` = `OO` und `B2B_Product_Category__c` = `00`. Es entstehen keine Kategorie- oder Medien-Zuordnungen.

**Umgang mit den automatischen Einträgen:**
- **Standard-Einträge:** Auf alle 81 wurde die Trace-ID des jeweiligen US-Standard-Eintrags gesetzt (`PriceBookEntryCrossOrgTraceID__c`, 81 von 81, Preis unverändert 1). Damit aktualisiert `050_PricebookEntry` sie mit dem echten Preis,
  statt ein Duplikat anzulegen. Offen: Ob das im `050`-Lauf so funktioniert, ist noch nicht getestet.
- **SAP-Pricebook-Einträge (81 Stück, Preis 1) bleiben stehen.** Entscheidung: nicht löschen, weil sie später eventuell gebraucht werden. Das wird noch mit dem Kunden geklärt. Risiko: Preis 1 ist ein Platzhalter und kann mit echten SAP-Preisen kollidieren.
  Identifizierbar über Pricebook "SAP Pricebook", Preis 1, Produkte der 81 Trace-IDs (Liste der US-IDs: Scratchpad `products_needed_oli_qli.json`), Ersteller `Salesfive DevOps`, Anlagedatum 2026-12-06/07.

**Offen:**
- Klärung mit dem Kunden zu den 81 SAP-Pricebook-Einträgen (behalten, löschen oder mit echtem Preis befüllen).
- Weitere Produkte für `OrderItem` (rund 1.626 betroffene Produkte, davon die 81 jetzt bereits angelegt). Entscheidung steht aus.

## PricebookEntry (050_PricebookEntry): Läufe vom 2026-12-07

Vorgehen und Reihenfolge: [Migration_ToDo_EU_Prod.md](Migration_ToDo_EU_Prod.md). Beide Läufe wurden über `run.sh` gestartet, nicht über das Studio, und stehen deshalb nicht im Lauf-Archiv des Studios.
Ergebnisdateien liegen unter `sfdmu/050_PricebookEntry/target/`.

**Lauf 1 (Simulation, dann live):** 27.453 Einträge in der Quelle, 27.372 Inserts, 81 Updates (die vorbefüllten Standard-Einträge der 81 neuen Produkte).
Ergebnis: 19.461 angelegt, 81 aktualisiert, **7.911 Fehler** in drei Gruppen:

| Fehler | Anzahl | Ursache |
|---|---|---|
| `REQUIRED_FIELD_MISSING` (Produkt fehlt) | 2.599 | Produkte ohne EU-Gegenstück (1.592 Produkte), erwartet |
| `DUPLICATE_VALUE` ("price definition already exists") | 2.799 | alle im Standard-Pricebook: die EU hat für die zugeordneten USD-Produkte schon einen Standard-Eintrag aus SAP (ohne Trace-ID) |
| `UNABLE_TO_LOCK_ROW` | 2.513 | Sperrkonflikte paralleler Batches (838 im Standard-Pricebook, 1.675 in den anderen) |

**Standard-Einträge (Entscheidung, umgesetzt):**
- Alle 2.799 vorhandenen EU-Standard-Einträge haben genau einen USD-Eintrag je Produkt (daneben jeweils ein EUR-Eintrag). Bei **2.730 von 2.799** weicht der EU-Preis vom US-Preis ab (69 gleich).
  Ein Überschreiben mit US-Preisen wäre falsch gewesen. Gesetzt wurde nur die Trace-ID (`PriceBookEntryCrossOrgTraceID__c`, 2.799 von 2.799, Bulk-Update), mit Vorher-Snapshot:
  Preis, `IsActive`, `UseStandardPrice` und Währung unverändert.
- Grund für die Zuordnung: In der US-Quelle hängen alle 550.648 Order-Positionen (und 82 Opportunity-, 31 Quote-Positionen) an Standard-Pricebook-Einträgen. `OrderItem` braucht die Trace-ID, um den Eintrag zu finden.
- Die Query in `sfdmu/050_PricebookEntry/export.json` hat jetzt `WHERE Pricebook2.IsStandard = false`. Standard-Einträge werden nicht mehr per Upsert geschrieben, damit SAP-Preise nie von US-Preisen überschrieben werden.
  Alle zugeordneten Produkte haben einen EU-Standard-Eintrag aus SAP, die 81 neuen Produkte den automatisch erzeugten (Trace-ID gesetzt).

**Lauf 2 (Simulation, dann live, nur nicht-Standard):** 22.143 Einträge in der Quelle, 2.682 Inserts. Ergebnis: 1.675 angelegt (die Sperrkonflikte aus Lauf 1), 1.007 fehlgeschlagen (Produkt fehlt), Updates 0 Fehler.
Simulation und Live-Lauf stimmen überein.

**Stand danach:** 24.016 Pricebook-Einträge mit Trace-ID (alle USD), davon 2.880 im Standard-Pricebook (2.799 zugeordnet, 81 vorbefüllt). PricebookEntry gesamt: 112.573.

**Offen:**
- **1.007 nicht-Standard-Einträge und 1.592 Produkte (2.599 Einträge insgesamt)** warten auf die Produktentscheidung (neu anlegen, auf EUR-Variante mappen oder weglassen). Danach 050 erneut laufen lassen, die Zuordnung über die Trace-ID macht den Lauf wiederholbar. Hinweis: Neu angelegte Produkte bekommen automatisch einen Standard-Eintrag (Preis 1), der vorher die Trace-ID des US-Eintrags braucht, sonst entsteht wieder `DUPLICATE_VALUE`.
- Standard-Einträge schreibt 050 jetzt nicht mehr. Die 81 vorbefüllten Standard-Einträge der neuen Produkte hat 050 noch im ersten Lauf aktualisiert (81 von 81 ohne Fehler, Preis aus der Quelle nicht einzeln geprüft). Bei weiteren neu angelegten Produkten bleibt der automatisch erzeugte Standard-Eintrag auf Preis 1, bis der echte Preis gesetzt wird.

**Vergleich mit FullCopy (2026-11-05):** Der erste Live-Lauf hatte dort dieselben Fehlerarten (4.484 `DUPLICATE_VALUE`, 3.168 `UNABLE_TO_LOCK_ROW`), ein zweiter Lauf 24 Minuten später legte 2.406 Einträge nach und blieb ohne Fehler.
Die Duplikate hatten dort eine andere Ursache: Alle 6.223 Produkte waren neu, die Duplikate stammen von den automatisch erzeugten Standard-Einträgen. Eine gesonderte Trace-ID-Zuordnung auf vorhandene SAP-Einträge gab es nach den Daten nicht, wie die Duplikate dort aufgelöst wurden, ist nicht rekonstruiert.
In FullCopy stehen weiterhin 6.223 "SAP Pricebook"-Einträge mit Preis 1 (einer je migriertem Produkt). Sie wurden nicht entfernt.

## Prüfung: Wurden bestehende Preise in der EU Prod verändert? (2026-12-07)

**Ergebnis: Nein.** Bestehende EU-Preise und -Produkte sind inhaltlich unverändert.

- **Pricebook-Einträge:** Von allen Einträgen, die vor Beginn der Arbeiten (2026-12-06, 22:00 UTC) existierten, wurden seit Beginn nur **2.799** angefasst, alle von `Salesfive DevOps`: die Standard-Einträge der zugeordneten USD-Produkte,
  bei denen ausschließlich die Trace-ID `PriceBookEntryCrossOrgTraceID__c` geschrieben wurde. Preis, `IsActive`, `UseStandardPrice` und Währung wurden mit dem Vorher-Snapshot verglichen, unmittelbar nach dem Schreiben und nach dem zweiten 050-Lauf nochmals: **0 Abweichungen**.
  Kein anderer bestehender Eintrag wurde geändert, auch nicht durch SAP oder andere User im selben Zeitraum.
- **Alle weiteren Einträge mit Trace-ID** (24.016 insgesamt, ohne die 2.799) sind von uns neu angelegt (19.461 im ersten, 1.675 im zweiten Lauf in den 24 neuen Pricebooks) oder gehören zu den 81 neuen Produkten (Standard-Eintrag war vorher der Platzhalter mit Preis 1, durch 050 aktualisiert).
- **Produkte:** Auf den 4.070 zugeordneten EU-Produkten wurde nur `ProductCrossOrgTraceID__c` geschrieben. Der Vergleich mit dem Snapshot zeigte keine inhaltlichen Änderungen (nur dreimal andere Reihenfolge in `B2B_SubstitutedProducts__c`). Preise liegen im Pricebook-Eintrag, nicht im Produkt.
- **US-Org:** Dort wurde nichts geschrieben. Seit 2026-12-06 sind in `us-prod` 0 Pricebook-Einträge, Produkte, Pricebooks und Opportunities geändert, nur 2 Leads durch einen US-Anwender.
- **Absicherung ab jetzt:** `050_PricebookEntry` schreibt keine Standard-Einträge mehr (`WHERE Pricebook2.IsStandard = false`), SAP-Preise können nicht von US-Preisen überschrieben werden.

## Opportunity und Quote: Vorbereitung (Simulationen vom 2026-12-07)

**Opportunity (060), erneute Simulation nach den Pricebooks:** 8.282 Inserts, 0 Fehler. Alle 1.479 Pricebook-Verweise lösen sich jetzt auf. Als Missing Parent bleibt nur `SyncedQuoteId` (926 Opportunities, 2.778 Zeilen aus drei Durchgängen),
das erst nach `080_Quote` aufgelöst werden kann (zweiter Lauf von 060).

**Quote (080), Vorprüfung:**
- Felder: Alle Felder der Query sind im Ziel vorhanden und schreibbar, keine Typabweichung, keine Pflichtfelder außerhalb der Query. `Status`: alle 5 genutzten Werte (Accepted 782, Rejected 606, Presented 106, Approved 16, Draft 3) existieren im Ziel, kein Mapping nötig.
  Adressfelder sind im Ziel normale Textfelder. Das ValueMapping normalisiert Länder und Bundesstaaten.
- Ersteller: 4 inaktive US-User ohne EU-Gegenstück (Bill Niesciur 129, Natalie Owens 73, Eric Matras 9, Andy Hubbard 8 Quotes, zusammen 219) hatten keinen Fallback. Ergänzt: `core:RecordsTransform` für `CreatedById` auf `005Dn000008FyWSIA0`
  (im Ziel der Fallback-User `005Ty00000fi8bnIAA`), analog zu Opportunity.
- Simulation (Exit 0, nichts geschrieben): 1.513 Inserts, 0 Fehler. Als Missing Parent bleibt nur `OpportunityId` für alle 1.513 Quotes. Das ist erwartet, solange die Opportunities nicht live sind. Contact- und Pricebook-Verweise lösen sich auf.
- **`Quote.OwnerId`:** Das Feld ist polymorph (verweist auf User und Group). Wie bei Lead scheitert SFDMU an `Owner.old_US_SF_ID__c` (`No such column 'old_US_SF_ID__c' on entity 'Name'`),
  ein Versuch mit `OwnerId` in der Query hat die Simulation abgebrochen (zurückgenommen, 080 läuft wieder). Entscheidung: `OwnerId` wird wie bei Lead in einem **Nachlauf** gesetzt, nicht in der Query.
  Dafür gilt `scripts/lead_owner_csv.py --sobject Quote --trace-field QuoteCrossOrgTraceID__c <csv>` (Skript verallgemeinert, Lead bleibt Standard) und anschließend `sf data upsert bulk --sobject Quote --external-id QuoteCrossOrgTraceID__c`.
  Bis dahin gehören die Quotes dem Lauf-User. Das Skript berücksichtigt nur bereits angelegte Quotes und setzt für die vier fehlenden User den Fallback.

**Reihenfolge:** 060 live, dann 080 live, danach 060 erneut (`SyncedQuoteId`, 926 Opps). Opportunity- und Quote-Positionen (070, 090) folgen danach.

## Opportunity (060_Opportunity): Live-Lauf vom 2026-12-07 (Studio)

**Ergebnis:** Studio-Lauf `ok`, Exit 0. 8.282 von 8.282 Opportunities angelegt, 0 Fehler (die "16.564 updated" sind zwei Folgeläufe). 926 Missing Parents, alle `SyncedQuoteId`. Die EU hat jetzt 8.541 Opportunities (vorher 259), davon 8.282 mit Trace-ID.

**Geprüft (alles wie erwartet):**
- Währung: alle 8.282 in USD.
- Pricebook: bei 1.479 gesetzt (Soll 1.479), `SyncedQuoteId` bei 0 (bis die Quotes live sind).
- Owner: Fallback `US Data Migration` bei 1.369 (Soll 1.369), Ersteller-Fallback bei 1.388 (Soll 1.388). Der Lauf-User ist bei keiner Opportunity Owner. `Opportunity.OwnerId` ist nicht polymorph, die Owner liefen direkt im Lauf.
- Inhalt pro Datensatz (8.282 verglichen): Betrag, Close Date, Name, Wahrscheinlichkeit und `CreatedDate` identisch zur Quelle. Einzige Abweichung ist `Type` bei 2.078 Opportunities: `Repeat Business` → `Existing Business` (gewolltes ValueMapping).
- Phasen: Anzahl je Phase entspricht der Quelle nach ValueMapping (Closed Won 4.013, Closed Lost 3.757, Offer 234, Needs Analysis 170, Prospecting 94, Negotiate 14).
- Hinweis zu Summen: `SUM(Amount)` als Aggregatabfrage zeigt in der EU **umgerechnete** Werte (Quelle 143.911.405,09 gegenüber 124.061.556,13 in der EU, Faktor 1,16 = Kurs USD→EUR). Die Rohwerte je Datensatz sind identisch (Summe beider Seiten 143.911.405,09). Für Abgleiche je Datensatz vergleichen, nicht die Aggregatsumme.

**Offen:** `SyncedQuoteId` bei 926 Opportunities, zweiter Lauf von 060 nach `080_Quote`. `LeadSource` wurde ohne Mapping geladen (bewusste Entscheidung, siehe oben): Werte kommen unverändert an.

## OpportunityLineItem (070): Live-Lauf vom 2026-12-07 und inaktive Pricebook-Einträge

**Ergebnis Lauf 1 (Studio):** `ok`, Exit 0. 3.137 Inserts: **2.632 angelegt (alle USD), 505 fehlgeschlagen**, 0 Missing Parents.
Alle 505 Fehler: `FIELD_INTEGRITY_EXCEPTION ... (pricebook entry is inactive)`. Sie hängen an **108 Pricebook-Einträgen, die schon in der US-Quelle inaktiv sind**. Salesforce legt auf inaktiven Einträgen keine neuen Positionen an.
Folge: Bei 395 Opportunities fehlt mindestens eine Position, bei 186 davon weicht der Betrag von der Quelle ab (zusammen rund 5,85 Mio. USD, z. B. 77.475 in der Quelle gegenüber 11.495), weil Salesforce den Betrag aus den Positionen neu berechnet.

**Gleiches Bild in FullCopy:** Dort gab es im ersten 070-Lauf dieselben 505 Fehler (494 + 11), ein zweiter Lauf legte sie ohne Fehler an. Die 108 Einträge stehen dort heute alle auf aktiv (zwischen den Läufen aktiviert, nicht zurückgesetzt).

**Entscheidung (Verfahren):** Die betroffenen Einträge werden **kurzzeitig aktiviert, die Positionen migriert und die Einträge erst zum Schluss wieder deaktiviert**, wenn alle Läufe durch sind (anders als in FullCopy, wo sie aktiv blieben). Das trifft auch Quote- und Order-Positionen.
Die Liste steht in [Preiseintraege_temporaer_aktivieren_EU_Prod.csv](Preiseintraege_temporaer_aktivieren_EU_Prod.csv):
- **1.290 in der Quelle inaktive Einträge, die von Positionen genutzt werden** (von insgesamt 5.638 inaktiven Einträgen): OpportunityLineItem 108 Einträge (505 Positionen), QuoteLineItem 99 (543), OrderItem 1.187 (33.054).
- Spalten: EU-Eintrag, US-Eintrag, Pricebook, Produkt, Gruppe, benötigt von, Zeilen je Objekt, `IsActive` in Quelle und EU vor der Änderung, `Aktiviert_am`, `Deaktiviert_am` (leer, wird am Ende gefüllt).
- Gruppen: nicht-Standard von uns angelegt 103, Standard der 81 neuen Produkte 36, SAP-Standard vorhanden 559, noch nicht in der EU (Produkt fehlt) 592. Für die 592 gibt es noch keinen EU-Eintrag, sie werden erst nach der Produktentscheidung zuordenbar.
- **Stand:** Am 2026-12-07 wurden die 105 für OLI nötigen Einträge von uns aktiviert (95 nicht-Standard plus 10 Standard der 81 neuen Produkte), 105 von 105 erfolgreich (`Aktiviert_am` gesetzt). Die 3 vorhandenen SAP-Standard-Einträge (5 Positionen) wurden **nicht** aktiviert, Entscheidung offen (SAP-Bestand).
  Weitere Einträge für QLI und OrderItem werden vor dem jeweiligen Lauf aktiviert.

**Stolperstein:** `050_PricebookEntry` schreibt `IsActive` aus der Quelle. Ein erneuter 050-Lauf (z. B. nach der Produktentscheidung) setzt aktivierte nicht-Standard-Einträge wieder auf inaktiv. Danach neu aktivieren, oder 050 erst nach allen Positionsläufen wiederholen.

**Offen:** Zweiter 070-Lauf für die 505 Positionen (nach der Aktivierung), danach Vergleich der Opportunity-Beträge mit der Quelle (186 Abweichungen sollten verschwinden). Entscheidung zu den 3 SAP-Standard-Einträgen (5 Positionen).

**Lauf 2 (Studio, nach Aktivierung der 105 Einträge):** `ok`, Exit 0. 505 Inserts: **500 angelegt, 5 fehlgeschlagen**, 0 Missing Parents.
Die 5 Fehler sind die Positionen auf den **3 SAP-Standard-Einträgen**, die bewusst nicht aktiviert wurden (`pricebook entry is inactive`).
**Stand OpportunityLineItem:** 3.132 von 3.137 mit Trace-ID, alle USD.
**Beträge der Opportunities:** Abweichungen zur Quelle von 186 auf **1** gesunken. Dieser eine (`006VQ000008WwnSYAS`, 81.480 in der Quelle gegenüber 64.785, Differenz 16.695) gehört zu den 5 fehlenden Positionen.
**Offen:** Entscheidung zu den 3 SAP-Standard-Einträgen (aktivieren und die 5 Positionen nachziehen, oder auslassen).

**Entscheidung 3 SAP-Standard-Einträge (2026-12-07):** Aktiviert (100003490 "Sunrise 6200 PLT", 100003602 "Inspiration 550 PLT", 500001519 "Affinity 900", alle im Standard Price Book, Preis 0 USD, vorher inaktiv).
3 von 3 erfolgreich, Preis und Währung unverändert. In der CSV mit `Aktiviert_am` vermerkt (damit sind 108 Einträge für OLI aktiviert). Sie müssen am Ende wie die übrigen wieder deaktiviert werden.
Die 5 offenen Positionen kommen mit einem dritten 070-Lauf nach.

**Lauf 3 (Studio, nach Aktivierung der 3 SAP-Standard-Einträge):** `ok`, Exit 0. 5 Inserts, 5 angelegt, 0 Fehler.
**Endstand OpportunityLineItem: 3.137 von 3.137** mit Trace-ID, alle USD. Positionsweise Vergleich mit der Quelle (3.137): Menge, Preis, Rabatt und Beschreibung ohne Abweichung.
**Beträge der Opportunities:** 0 Abweichungen zur Quelle (Rohwerte-Summe auf beiden Seiten 143.911.405,09).

## Quote (080_Quote): Adresskorrekturen JOM-125 (2026-12-07)

**Problem:** Die EU Prod prüft Land und Bundesstaat als Picklist (`BillingCountryCode`/`BillingStateCode`). In FullCopy scheiterten im letzten Quote-Lauf 126 Quotes
(`A country/territory must be specified before specifying a state` 79 und 23, `problem with this state` 20, `problem with this country` 4; Liste: `Quotes_Adressfehler_126.csv`).
Die 126 Quotes haben in der US-Quelle weiterhin dieselben, ungültigen Adressen (z. B. Shipping Country "Overland Park" oder "53965").

**Entscheidung:** Die Korrekturen aus `JOM-125_Quote_Address_Fixes_JK_US.xlsx` werden **in der Migration angewendet**, die US-Org bleibt unverändert.
Umsetzung: `core:RecordsTransform` in `sfdmu/080_Quote/export.json` mit je einer Zuordnung Quote-ID auf korrigierten Wert für `BillingCountry` (86 Quotes), `BillingState` (9), `ShippingCountry` (62) und `ShippingState` (21).
Alle anderen Quotes behalten ihren Originalwert.

**Prüfung:**
- Alle 126 korrigierten Land/Bundesstaat-Paare gegen die EU-Picklists geprüft (Land aktiv, Bundesstaat gültig für das Land): 0 ungültige.
- Simulation: 1.513 Inserts, 0 Fehler, 0 Missing Parents. Alle 126 korrigierten Quotes kommen mit den Werten aus der Excel-Datei heraus (126 von 126).
- Die Simulation prüft die Adressregeln der EU Prod nicht. Ob alle 126 beim echten Insert durchgehen, zeigt erst der Live-Lauf.

**Hinweis:** Die gespeicherte Config enthält jetzt eine Zuordnung für 126 Quote-IDs. Bei erneuter Verwendung in einer anderen Org oder mit einer korrigierten US-Quelle ist sie wirkungslos bzw. redundant (die Werte werden nur ersetzt, wenn die Quote-ID in der Liste steht).

## Quote (080_Quote): Live-Lauf Nr. 1 vom 2026-12-07 (Studio)

**Ergebnis:** `ok`, Exit 0. 1.513 Inserts: **1.507 angelegt, 6 fehlgeschlagen**, 0 Missing Parents. Alle 1.507 in USD, Pricebook bei 1.505, Ersteller-Fallback `US Data Migration` bei 219 (Soll 219), Status wie in der Quelle (Accepted 781, Rejected 603, Presented 104, Approved 16, Draft 3).
Von den 126 Quotes mit bekannten Adressfehlern (JOM-125) sind 123 durchgegangen.

**Die 6 Fehler (alle `There's a problem with this state`):**

| Quote | Problem | Korrektur |
|---|---|---|
| `0Q0Dn000000rTtNKAU`, `0Q0VQ000000BzD30AK`, `0Q0VQ000000BzHt0AK` (JOM-125) | Mexiko, Bundesstaat `CH` (Quelle "Juarez") | `CHH` |
| `0Q0VQ00000D29Fp0AJ` (nicht in JOM-125) | Mexiko, Bundesstaat `Jal.` | `JAL` |
| `0Q0VQ00000Cv0KY0AZ` (nicht in JOM-125) | Shipping State `Wisconsin` (ausgeschrieben) | `WI` |
| `0Q0VQ00000DFCRB0A5` (nicht in JOM-125) | Shipping State `Ohio` (ausgeschrieben) | `OH` |

**Erkenntnis:** Die EU Prod nimmt im Textfeld für den Bundesstaat **ISO-Kürzel**, keine ausgeschriebenen Namen und nicht die Salesforce-Codes. USA: `WI`/`OH` gehen, `Wisconsin`/`Ohio` nicht.
Mexiko: In den vorhandenen EU-Accounts stehen `JAL` (ergibt Code `JA`) und `PUE` (ergibt `PB`), also ISO-3166-2-Kürzel. Chihuahua ist deshalb `CHH`. Das hat die JOM-125-Datei mit `CH` nicht getroffen.
**Meine Picklist-Prüfung vor dem Lauf war zu großzügig:** Sie hat `CH` für Mexiko als gültig bewertet (der Salesforce-Code stimmt), die tatsächliche Annahme beim Insert folgt aber den ISO-Kürzeln. Dasselbe gilt für das Prüfergebnis "0 ungültige". Künftig die Schreibweise an bestehenden EU-Daten gegenprüfen und nicht nur an der Picklist.

**Korrektur (umgesetzt, nicht live):** Die Zuordnung in `sfdmu/080_Quote/export.json` enthält jetzt die ISO-Kürzel für diese 6 Quotes (`CHH` ersetzt `CH`, dazu `JAL`, `WI`, `OH`). Simulation: nur noch diese 6 Inserts, mit den neuen Werten.
**Der Wert `CHH` ist nicht an einem vorhandenen EU-Datensatz bestätigt** (es gibt in der EU keinen Datensatz mit Chihuahua). Er folgt dem ISO-Muster der anderen Mexiko-Staaten. Ob die 3 Ambella-Quotes damit durchgehen, zeigt erst der zweite Lauf.

**Offen:** Zweiter 080-Lauf für die 6 Quotes. Danach Quote-Owner-Nachlauf (alle gehören bisher `Salesfive DevOps`), dann `090_QuoteLineItem` und der zweite 060-Lauf (`SyncedQuoteId`).

**Quote-Lauf Nr. 2 (Studio):** `ok`, Exit 0. 6 Inserts: **3 angelegt** (Wisconsin → `WI`, `Jal.` → `JAL`, Ohio → `OH`), **3 fehlgeschlagen** (die drei Ambella-Quotes mit Mexiko/Chihuahua, `CHH` wurde nicht akzeptiert). EU Quotes: **1.510 von 1.513**, alle USD.

**Ursache Chihuahua:** Die Schreibweise `CHH` (ISO) war geraten. Getestet in **FullCopy** (Kopie der EU Prod mit gleicher Länder-/Staatenkonfiguration) mit Testkonten, die sofort wieder gelöscht wurden:
`CHH`, `CHIH`, `Chihuahua`, `CH`, `Chih.` im Textfeld wurden alle abgelehnt. Der Code `CH` im Feld `BillingStateCode` (Land `MX`) wird akzeptiert, und die Org gibt dann im Textfeld `BillingState` den **Integrationswert `CHI`** aus.
Gleiches Muster für Jalisco (Code `JA` ergibt `JAL`) und Puebla (`PB` ergibt `PUE`). Der Text `CHI` für Billing und Shipping wurde als gültig bestätigt.
**Methode für künftige Fälle:** Den Integrationswert bekommt man, indem man den Code (`...StateCode` und `...CountryCode`) setzt und das Textfeld ausliest. Ausgeschriebene Namen und ISO-Kürzel sind nicht verlässlich.
Aufräumen: Die Testkonten in FullCopy hingen an automatisch erzeugten Entitlements. Beides wurde gelöscht (0 übrig).

**Korrektur (umgesetzt, nicht live):** In `sfdmu/080_Quote/export.json` steht für die drei Ambella-Quotes jetzt `CHI`. Simulation: nur noch diese 3 Inserts, `BillingState`/`ShippingState` = `CHI`.
**Offen:** Dritter 080-Lauf für die 3 Quotes, danach Quote-Owner-Nachlauf.

## Quote (080_Quote): Lauf Nr. 3 und Owner-Nachlauf (2026-12-07)

**Lauf 3 (Studio):** `ok`, Exit 0. 3 Inserts, 3 angelegt, 0 Fehler (Ambella-Quotes mit Bundesstaat `CHI`). **Endstand Quote: 1.513 von 1.513** mit Trace-ID, alle USD. Name, Status, Ablaufdatum, Steuer, Versand und Städte aller 1.513 Quotes ohne Abweichung zur Quelle.

**Owner-Nachlauf: blockiert.** CSV mit 1.513 Quotes erzeugt (1.294 gemappt, 219 Fallback, keine Queue-Owner), `sf data upsert bulk` auf `QuoteCrossOrgTraceID__c`: **1.513 von 1.513 fehlgeschlagen**, nichts geschrieben (alle Quotes gehören weiter `Salesfive DevOps`).
Fehler: `FIELD_INTEGRITY_EXCEPTION: Can't change quote owner. Enable quotes without parent opportunities.`
Ursache: Die Org-Einstellung `enableQuotesWithoutOppEnabled` ist in US, FullCopy und EU Prod `false`. Der Quote-Owner folgt beim Insert dem Ersteller (in der US-Quelle bei 1.513 von 1.513, in FullCopy bei 1.461 von 1.461 gleich dem Ersteller). In der EU Prod stimmt das bei keiner Quote, weil der Owner dort beim Anlegen nicht dem gesetzten `CreatedById` folgte.
**Verfahren aus dem FullCopy-Durchgang** (steht in `Uebergabe_Import_Fehlerzusammenfassung.md`, Zeilen 44 bis 46 und 190, das hatte ich vorab nicht gelesen): Einstellung per Metadaten-Deploy kurz auf `true`, Besitzer per Bulk-Update setzen, danach wieder auf `false` und prüfen.
**Das ist eine Org-Konfigurationsänderung in der Produktivorg und wurde noch nicht durchgeführt (Freigabe offen).**

**Weitere Hinweise aus der Übergabe-Doku, die für Quote relevant waren:** Der Wert `CHI` für Chihuahua und das Muster "Code setzen, Text auslesen" standen dort schon. Im FullCopy-Durchgang wurden die 126 Quotes ohne Adresse angelegt und die Adressen nachgeschrieben (hier stattdessen per Transformation korrigiert, das hat funktioniert). Dort verwies außerdem 1 Quote auf einen fehlenden Contact (`003VQ00001GjMttYAF`); in der EU Prod gab es dazu keinen Fehler.

**Offen:** Freigabe für die kurze Aktivierung von `enableQuotesWithoutOppEnabled`, Owner-Nachlauf (1.513), Einstellung wieder auf `false`.

## Quote-Owner: Einstellung `enableQuotesWithoutOppEnabled` (Entscheidung und Audit-Trail, 2026-12-07)

**Entscheidung:** Die Org-Einstellung `enableQuotesWithoutOppEnabled` in der **EU Prod darf von uns nicht geändert werden** (auch nicht kurz für den Owner-Nachlauf). Es wurde nichts geändert (Setup Audit Trail der EU Prod enthält keine Änderung der Einstellung).
Damit bleibt der Owner-Nachlauf für die 1.513 Quotes offen: Alle Quotes gehören vorerst `Salesfive DevOps`. Die CSV liegt bereit, der Bulk-Upsert scheitert ohne die Einstellung mit `Can't change quote owner. Enable quotes without parent opportunities.`

**Stand der Einstellung (per Metadaten-Abruf `Settings:Quote` am 2026-12-07):** `enableQuote` = `true`, `enableQuotesWithoutOppEnabled` = `false` in **us-prod, FullCopy und JK EU Prod**. Aktuell ist sie also in keiner der drei Orgs aktiviert.

**Wurde sie in FullCopy aktiviert? Ja, kurzzeitig.** Setup Audit Trail der FullCopy (lückenlos ab 2026-11-02 08:45, Sandbox-Refresh):

| Zeitpunkt (UTC) | Benutzer | Aktion |
|---|---|---|
| 2026-11-12 19:43:51 | Salesfive DevOps | `quotesWithoutOppEnabledOffOn` (Einstellung an) |
| 2026-11-12 19:45:00 | Salesfive DevOps | `quotesWithoutOppEnabledOnOff` (Einstellung wieder aus) |

Das Zeitfenster betrug **1 Minute 9 Sekunden**, es gab in diesen Minuten keine weiteren Einträge im Audit Trail. Das passt zum dokumentierten Vorgehen in `Uebergabe_Import_Fehlerzusammenfassung.md` (Einstellung kurz an, Besitzer per Bulk-Update, danach wieder aus).
Nach dem Fenster steht sie in FullCopy wieder auf `false` (Metadaten geprüft). In FullCopy gehören die Quotes den echten Ownern (Owner gleich Ersteller bei 1.461 von 1.461).
In **us-prod** und der **EU Prod** gibt es keine Änderung der Einstellung im Audit Trail (US abgefragt ab 2026-09-01, EU ab 2026-12-01). Der Audit Trail hält nur etwa 180 Tage, davor ist nichts auswertbar.

**Offen / Optionen für den Owner-Nachlauf:**
1. Die Einstellung wird von jemandem mit Berechtigung in der EU Prod kurz umgestellt (z. B. Kunden-Admin), danach führen wir das Bulk-Update und die Prüfung aus und die Einstellung wird wieder auf `false` gesetzt.
2. Die Quotes bleiben beim Lauf-User (kein Owner-Nachlauf). Dann fehlt die Zuordnung zu den Vertriebsmitarbeitern, und Berechtigungen oder Berichte nach Owner stimmen nicht mit der Quelle überein.
3. Entscheidung über den Weg liegt beim Projekt. Bis dahin ist `090_QuoteLineItem` nicht blockiert, die Quote-Owner sind unabhängig davon.

## Quote-Owner: Durchführung wie in FullCopy (2026-12-07, Freigabe durch den Projektverantwortlichen)

**Vorgehen:** Die Einstellung `enableQuotesWithoutOppEnabled` wurde per Metadaten-Deploy (`Settings:Quote`) kurz auf `true` gestellt, die Owner per Bulk-Upsert geschrieben und die Einstellung wieder auf `false` zurückgesetzt (Zurücksetzen als `finally` abgesichert).
Vorab Check-only-Deploy (Validierung `Succeeded`). Laut Setup Audit Trail der EU Prod: **an um 09:50:45, aus um 09:51:23 UTC, Fenster 38 Sekunden**, Benutzer `Salesfive DevOps` (`quotesWithoutOppEnabledOffOn`, `quotesWithoutOppEnabledOnOff`).
Danach per Metadaten-Abruf geprüft: `enableQuote` = `true`, `enableQuotesWithoutOppEnabled` = `false` (Ausgangszustand wiederhergestellt).

**Ergebnis Owner-Upsert (1.513 Quotes):**
- **219 erfolgreich:** die Quotes mit Fallback-Owner `US Data Migration` (Quote-Owner jetzt `US Data Migration` 219).
- **1.294 fehlgeschlagen:** `TRANSFER_REQUIRES_READ: The new owner must have read permission`. Die Meldung `Can't change quote owner` ist durch die Einstellung verschwunden, jetzt blockiert die Berechtigung der neuen Owner.
- Die 1.294 gehören weiter `Salesfive DevOps`.

**Ursache:** Die 9 betroffenen EU-User (Charles Lerebours, Hans Both, Jorgen Larsen, Marie Merrill, Terah Shear, Andy Dunn, Courtney Chamberlin, Edwin Russell, Jen Mink; alle aktiv, Profil `JK Sales User`) haben **keinen Lesezugriff auf das Objekt Quote**.
Per Abfrage der Objektberechtigungen (Profile und Permission Sets, die diesen Usern zugewiesen sind): kein Profil und kein Permission Set mit Quote-Lesen. Der Fallback-User hat ihn, deshalb gingen die 219 durch. In der EU Prod haben 84 Profile bzw. Permission Sets Quote-Lesezugriff, keines davon gehört diesen Usern.
In FullCopy haben dieselben Sales-User aktuell ebenfalls keinen Quote-Lesezugriff, dort wurden die Owner am 2026-11-12 trotzdem gesetzt. Wie das dort zustande kam, lässt sich aus dem Audit Trail nicht rekonstruieren (die Sales-User `Jorgen Larsen` und `Terah Shear` wurden dort am 2026-11-09 und am 2026-11-25 neu angelegt). Eine Vermutung ist, dass die User-Berechtigungen damals anders waren, das ist nicht belegt.

**Offen / Optionen für die 1.294 Quotes (Entscheidung beim Projekt):**
1. Den 9 Usern vorübergehend Quote-Lesezugriff geben (bestehendes Permission Set mit Quote-Lesen zuweisen oder ein temporäres Permission Set), danach erneut `sf data upsert bulk` (die Einstellung muss dafür wieder kurz an sein), danach Berechtigung und Einstellung zurücknehmen. Das sind Berechtigungsänderungen an Produktivusern: nicht durchgeführt, Freigabe offen.
2. Die 1.294 Quotes bleiben beim Lauf-User. Dann stimmen Owner-Berichte und Sharing nicht mit der Quelle überein.
3. Die Quote-Owner werden später im Zuge der Berechtigungsvergabe der Vertriebsmitarbeiter gesetzt (die Nutzer brauchen Quote-Lesezugriff ohnehin, wenn sie ihre Quotes bearbeiten sollen).
Die CSV mit den Owner-Zuordnungen liegt bereit (1.513 Zeilen, davon 219 bereits gesetzt).

## QuoteLineItem (090): Vorbereitung (2026-12-07)

**Inaktive Pricebook-Einträge (Liste `Preiseintraege_temporaer_aktivieren_EU_Prod.csv`):** Von den 99 für QLI relevanten Einträgen waren 91 schon durch den OLI-Schritt aktiv. Die fehlenden **8** (alle nicht-Standard, von uns angelegt, 11 Positionen) wurden aktiviert, 8 von 8 erfolgreich, in der CSV mit `Aktiviert_am` vermerkt. Damit sind **116 Einträge** als aktiviert vermerkt (105 + 3 SAP-Standard + 8). Alle am Ende wieder deaktivieren.

**Standard-Einträge ohne Trace-ID (die 838 aus den Sperrkonflikten von 050 Lauf 1):** Es waren existierende SAP-Standard-Einträge der zugeordneten Produkte, die im ersten Lauf an Sperrkonflikten scheiterten, bevor sie als Duplikate erkannt wurden.
Alle 838 hatten genau einen USD-Standard-Eintrag in der EU, bei 827 weicht der EU-Preis vom US-Preis ab (11 gleich). Gesetzt wurde nur die Trace-ID (`PriceBookEntryCrossOrgTraceID__c`), mit Vorher-Snapshot: 838 von 838, Preis, `IsActive` und Währung unverändert.
Damit haben **3.718 von 5.310** US-Standard-Einträgen eine Trace-ID in der EU. Die übrigen 1.592 warten auf fehlende Produkte (Produktentscheidung).

**Config 090:** Ersteller-Fallback ergänzt. 4 inaktive US-User ohne EU-Gegenstück (Bill Niesciur, Natalie Owens, Andy Hubbard, Eric Matras) hatten 416 Positionen angelegt (Missing Parent `CreatedById`). `core:RecordsTransform` auf `005Dn000008FyWSIA0` (im Ziel Fallback-User `005Ty00000fi8bnIAA`), analog zu Quote.

**Simulation (Exit 0, nichts geschrieben):** 3.450 Inserts, 0 Fehler, **0 Missing Parents**. Produkt, Pricebook-Eintrag und Quote lösen sich bei allen 3.450 auf, die Opportunity-Position bei 2.737 (die übrigen haben in der Quelle keine). `CreatedById` bei allen 3.450 auf einen EU-User aufgelöst.
Zum Vergleich FullCopy: Dort scheiterten 3 bis 7 Positionen an fehlenden Quotes (`QuoteId`), das tritt hier nicht auf (alle 1.513 Quotes existieren).

**Offen:** Live-Lauf von `090_QuoteLineItem`, danach Vergleich der Positionen mit der Quelle und der Quote-Beträge. Danach zweiter Lauf von `060_Opportunity` für `SyncedQuoteId` (926 Opportunities).

## QuoteLineItem (090_QuoteLineItem): Live-Lauf vom 2026-12-07 (Studio)

**Ergebnis:** `ok`, Exit 0. **3.450 von 3.450** Quote-Positionen angelegt, **0 Fehler, 0 Missing Parents** (die "6.900 updated" sind zwei Folgeläufe). Alle in USD.
Positionsweise Vergleich mit der Quelle (3.450): Menge, Preis, Rabatt, Beschreibung, Sortierung und Service-Datum ohne Abweichung. Verknüpfung zur Opportunity-Position bei 2.737 gesetzt (wie in der Simulation, die übrigen haben in der Quelle keine).
Ersteller: Fallback `US Data Migration` für die 416 Positionen der vier inaktiven User, sonst die gemappten EU-User.
**Quote-Summen** (`Subtotal`, `TotalPrice`, `GrandTotal`, `Discount`, `LineItemCount`): bei allen 1.513 Quotes identisch zur Quelle.
**Unverändert nach dem Lauf:** Opportunity-Positionen 3.137, Opportunity-Beträge 0 Abweichungen, `SyncedQuoteId` bei 0 Opportunities (noch nicht gesetzt).
Mit den vorab aktivierten Pricebook-Einträgen (8) und den 838 zugeordneten Standard-Einträgen ging der Lauf ohne die Fehler aus FullCopy durch (dort 3 bis 7 Positionen wegen fehlender Quotes).

**Offen:** Zweiter Lauf von `060_Opportunity` für `SyncedQuoteId` (926 Opportunities). Beobachten: Opportunity-Positionen (3.137) und Opportunity-Beträge dürfen sich dadurch nicht ändern (in FullCopy blieb die Zahl der Positionen nach diesem Lauf unverändert).

## Opportunity (060_Opportunity): zweiter Lauf für `SyncedQuoteId` (2026-12-07, Studio)

**Ergebnis:** `ok`, Exit 0, keine Inserts, 24.846 Updates in drei Durchgängen, **231 Fehler**, 0 Missing Parents. `SyncedQuoteId` wurde bei **695 von 926** Opportunities gesetzt.

**Vorher-Nachher-Vergleich der 926 Opportunities (Snapshot vor dem Lauf):** Opportunity-Positionen 2.263 vorher und nachher, dieselben IDs, keine gelöscht, keine neu angelegt, keine geänderten Werte (Menge, Preis, Gesamtpreis, Pricebook-Eintrag).
Beträge und Pricebooks der Opportunities unverändert, die Summen der 997 zugehörigen Quotes unverändert. Das Setzen von `SyncedQuoteId` ersetzt die Positionen nicht (deckt sich mit `Uebergabe_Import_Fehlerzusammenfassung.md`).

**Die 231 Fehler** (`INVALID_OPERATION: This quote can't be synced ...`):

| Ursache | Opportunities | Details |
|---|---|---|
| inaktive oder archivierte Produkte | 199 | 33 inaktive Produkte auf 256 Quote-Positionen. 24 davon haben wir angelegt (in den USA inaktiv), 9 sind SAP-Bestand (zugeordnet). In der US-Quelle sind 30 inaktiv und 3 aktiv (dort ist die zugeordnete EU-Variante inaktiv) |
| inaktives Pricebook | 32 | alle am Pricebook "Special [NASH-2024] Equip. Price Book" (auch in der US-Quelle inaktiv) |

**Vergleich FullCopy:** Dort waren alle 33 Produkte und das NASH-Pricebook aktiv, `SyncedQuoteId` wurde bei 894 von 895 gesetzt.

**Entscheidung (2026-12-07):**
1. **NASH-Pricebook (32 Opportunities):** kurz aktiviert (`01sTy000003dUnqIAE`, von uns angelegt, vorher inaktiv), danach 060 erneut laufen lassen, das Pricebook am Ende wieder deaktivieren. Liste: [Pricebooks_temporaer_aktivieren_EU_Prod.csv](Pricebooks_temporaer_aktivieren_EU_Prod.csv) (`Aktiviert_am` gesetzt, `Deaktiviert_am` am Ende pflegen).
2. **199 Opportunities mit inaktiven Produkten:** Es wird nichts unternommen. Die Produktaktivierung ist mit der Validierungsregel `B2B_Active` auf das Profil System Administrator bzw. die Berechtigung `SAP_Integration` beschränkt, beides hat der Lauf-User nicht, und die Aktivierung legt automatisch einen Pricebook-Eintrag mit Preis 0 an. Diese Opportunities bleiben ohne `SyncedQuoteId`.
   Alle Quotes, Opportunity- und Quote-Positionen sind trotzdem migriert, es fehlt nur der Verweis auf die synchronisierte Quote. Bei Bedarf kann der Kunde oder SAP die 33 Produkte aktivieren, danach genügt ein weiterer Lauf von 060.

**Offen:** Dritter 060-Lauf für die 32 NASH-Opportunities (danach 727 von 926 verknüpft, 199 offen).

**Dritter 060-Lauf (Studio, nach Aktivierung des NASH-Pricebooks):** `ok`, Exit 0, 24.846 Updates, **221 Fehler**, 0 Missing Parents. `SyncedQuoteId` jetzt bei **705 von 926** (vorher 695).
Alle 221 Fehler: `This quote can't be synced because it has inactive or archived products.` Kein Pricebook-Fehler mehr.
**Erwartet waren 727.** Von den 32 NASH-Opportunities wurden nur **10** verknüpft. Die übrigen **22** haben zusätzlich Quote-Positionen auf inaktiven Produkten (16 inaktive Produkte, davon 9 schon in der Liste der 33, 7 neu). Der Pricebook-Fehler hatte den Produktfehler überdeckt.
Damit blockieren insgesamt **40 inaktive Produkte** die Synchronisierung von **221 Opportunities** (199 aus dem zweiten Lauf plus 22).

**Vorher-Nachher-Vergleich der 926 Opportunities (erneut gegen den Snapshot):** Opportunity-Positionen 2.263 vorher und nachher, dieselben IDs, keine geänderten Werte. Beträge, Pricebooks und die Summen der 997 Quotes unverändert. Auch dieser Lauf hat keine Nebenwirkungen.

**Stand `SyncedQuoteId`:** 705 von 926 verknüpft, 221 offen (alle wegen inaktiver Produkte, Aktivierung nur durch SAP bzw. Kunden möglich, siehe `B2B_Active`).
**NASH-Pricebook:** Bleibt aktiv, bis alle Läufe durch sind (Liste `Pricebooks_temporaer_aktivieren_EU_Prod.csv`). Es wird für die 10 verknüpften Opportunities nur beim Setzen gebraucht, nicht mehr danach. Wird die Aktivierung der Produkte nicht angefragt, kann es sofort wieder deaktiviert werden.

**Entscheidung (2026-12-07): Die Aktivierung der Produkte wird nicht angefragt.** Die 221 Opportunities bleiben endgültig ohne `SyncedQuoteId` (40 inaktive Produkte, `B2B_Active`). Das NASH-Pricebook wird deshalb wieder deaktiviert.
**NASH-Pricebook wieder deaktiviert** (`01sTy000003dUnqIAE`, 2026-12-07): Update erfolgreich, `IsActive` = `false` wie in der US-Quelle. In [Pricebooks_temporaer_aktivieren_EU_Prod.csv](Pricebooks_temporaer_aktivieren_EU_Prod.csv) `Deaktiviert_am` gesetzt.
Nach der Deaktivierung unverändert: `SyncedQuoteId` bei 705 Opportunities, 3.137 Opportunity-Positionen, 3.450 Quote-Positionen. Am NASH-Pricebook hängen 60 Opportunities und 73 Quotes, die bestehenden Verknüpfungen bleiben bestehen (inaktiv betrifft nur neue Zuordnungen).
**Offen:** Nichts mehr zu `SyncedQuoteId`. Die 221 Opportunities sind dokumentiert als bewusst ohne Verknüpfung zur synchronisierten Quote (Quotes, Opportunity- und Quote-Positionen sind vollständig migriert).

## Order (100_Order): Vorprüfung und Simulation (2026-12-07)

**Quelle und Ziel:** 148.057 Orders in der Quelle (2023: 79.983, 2024: 23.338, 2025: 23.740, 2026: 20.996), alle am Standard Price Book (in der EU aktiv, per Trace-ID zugeordnet). Die EU hat bereits 12.230 Orders (nicht von uns, die Config prüft keine Dubletten).

**Felder:** Alle 67 Felder der Query sind im Ziel vorhanden und schreibbar. Restricted Picklists: `Status`, `Distributor_Rep__c`, `Customer_Status__c`, `Survey_Rating__c`, `Funding__c`, `Forecast_Rating__c`. Alle genutzten Werte existieren im Ziel, `Status` geht per ValueMapping komplett auf `Draft`
(US-Werte Completed, Canceled, Pending, Scheduled, Shipped, Installed, wie im FullCopy-Durchgang, weil Salesforce Orders nur als Draft anlegt). Die Status-Information der Quelle geht damit in der EU verloren, `Order.Type` ist in der Quelle immer leer.
**`Order.OwnerId`** ist polymorph (User/Group) und steht nicht in der Query: Die Orders gehören nach dem Lauf dem Lauf-User, Owner per Nachlauf (wie bei Lead und Quote, laut Übergabe-Doku im FullCopy-Durchgang per Bulk-Update gesetzt).

**Simulation (Exit 0, 2:16 min, nichts geschrieben):** 148.057 Inserts, 0 Fehler, **0 Missing Parents** (Account, Pricebook, Opportunity, Contact, User). Alle Ersteller sind auf EU-User aufgelöst (Charles Lerebours 78.514 und "JK Admin" 69.426 in der Quelle), OpportunityId bei 1.593 gesetzt.
Hinweis aus der Übergabe-Doku (FullCopy): `UNABLE_TO_LOCK_ROW` bei großen Läufen (mehrere Läufe nötig), Bulk-Abfrage der Orders im Ziel kann in ein "Polling time out" laufen.

## OrderItem: inaktive Pricebook-Einträge (Stand der CSV, 2026-12-07)

Die CSV `Preiseintraege_temporaer_aktivieren_EU_Prod.csv` wurde nach der Zuordnung der 838 Standard-Einträge aktualisiert (136 Zeilen haben jetzt einen EU-Eintrag).
Für OrderItem relevant (in der Quelle inaktive Einträge mit Positionen darauf): **1.187 Einträge, 33.054 Positionen**:
- SAP-Standard-Einträge (Bestand, Trace-ID gesetzt): 695 Einträge, 25.469 Positionen (3 davon schon aktiviert)
- Standard-Einträge der 81 neuen Produkte (von uns): 36 Einträge, 1.508 Positionen (10 schon aktiviert)
- noch nicht in der EU (Produkt fehlt): 456 Einträge, 6.077 Positionen (nicht migrierbar, Produktentscheidung)
Noch zu aktivieren, damit diese Positionen angelegt werden können: **718 Einträge (25.845 Positionen)**, davon **692 SAP-Standard-Einträge mit 25.341 Positionen**.
Die Aktivierung der SAP-Bestandseinträge ist eine Entscheidung (bei OLI waren es nur 3). (Korrektur 2026-12-07: Für OrderItem ist die Aktivierung nicht nötig, siehe Abschnitt zum Block 2026. Positionen auf inaktiven Einträgen werden trotzdem angelegt.)

## Order und OrderItem: Automatisierung in der EU Prod (Auswertung, 2026-12-07)

Vollständige Auswertung (vom Agenten aus dem abgerufenen Quelltext erstellt, ungetestet): [technical-documentation/Order/Order_Automatisierung_Auswertung.md](technical-documentation/Order/Order_Automatisierung_Auswertung.md). Der Quelltext wurde von mir nicht nachgelesen, die Aussagen zu Feldern und Einstellungen unten habe ich gegen Config und Daten geprüft.

**SAP:** Anlegen und Ändern der Orders und OrderItems in unserem Umfang löst **keine** Nachricht an SAP, keine E-Mails, keine Callouts und keine Platform Events aus.
- Der `OrderTriggerHandler` hat kein `afterInsert`, beim Insert wird nie gesendet.
- Der SAP-Versand läuft nur im Order-**Update** und braucht einen Statuswechsel (Activated bei gesetzter `PoNumber`, sonst Payment Received) und ein gefülltes `SalesStoreId`. Dann setzt der Trigger `SAP_TransmissionStatus__c` auf `Pending` und reiht einen Queueable mit Callout (`callout:SAP_Services`) ein. Ein Bypass existiert nicht.
- In der Order-Query stehen weder `SalesStoreId` noch `SAP_TransmissionStatus__c`, `SAP_OrderStatus__c`, `SAP_CompleteDeliveryOption__c` noch `SAP_SelectedShippingAddress__c` (geprüft). `Status` bleibt `Draft`. **Ein späteres Aktivieren der Orders wäre nicht folgenlos** (SAP-Versand) und gehört nicht zu dieser Migration.

**Szenarien (Einschätzung des Agenten):** Order-Insert (Draft) unkritisch (1 SOQL im Trigger). Order-Update (nur Lookups und OwnerId) unkritisch, solange `Status`, `SAP_OrderStatus__c` und `SAP_TransmissionStatus__c` unverändert bleiben. OrderItem-Insert kritisch, für negative Mengen blockiert. OrderItem-Update (Lookups) unkritisch bis kritisch.
Es gibt keine aktiven Record-Triggered Flows auf Order oder OrderItem. Der einzige aktive Order-Flow läuft nachts und betrifft nur `Waiting for Payment Confirmation`. Zwei aktive Validierungsregeln auf Order, davon relevant `SAP_CompleteDeliveryOption__c` (nur leer, `0` oder `1`), das Feld steht nicht in unserer Query.

**Risiken für die OrderItem-Läufe:**
1. **Negative Mengen:** In der EU Prod steht `enableNegativeQuantity` = `false` (und `enableZeroQuantity` = `false`). In der Quelle haben **11.957** Positionen eine negative Menge (keine mit Menge 0). Sie würden scheitern (`Can't save order products with negative quantities`), wie in FullCopy (dort 11.911). Voraussetzung wäre eine Änderung der Org-Einstellung, die wir nicht ohne Freigabe vornehmen.
2. **DLRS-Rollups auf OrderItem:** Fünf aktive Realtime-Rollups (Declarative Lookup Rollup Summaries, `dlrs_OrderItemTrigger`) summieren auf die Order (u. a. `Total_Cost__c`, `Sales_Order_Amount__c`). Das erzeugt bei 550.000 Positionen Sperrkonflikte (`UNABLE_TO_LOCK_ROW`) und Laufzeit. Empfehlung des Agenten: nach `OrderId` sortieren, seriell oder wenige parallele Jobs. Das passt zu den Sperrkonflikten aus FullCopy.
3. **Summenfelder auf der Order werden überschrieben:** `Total_Cost__c`, `Sales_Order_Amount__c`, `Effective_Total_Cost__c`, `Order_Level_Discount__c` und `Total_of_Discountable_Item__c` stehen in unserer Order-Query. Nach dem Laden der Positionen berechnet DLRS sie neu. Fehlen Positionen (456 inaktive Einträge ohne EU-Produkt, 11.957 negative Mengen, nicht aktivierte SAP-Einträge), weichen die Summen von der Quelle ab, wie bei den Opportunity-Beträgen.

**Nicht geprüft:** DLRS-Paketcode, Order-Sharing (OWD), Duplicate Rules (per Tooling-API nicht abfragbar), das tatsächliche Verhalten bei negativer Menge (ungetestet).

## Order und OrderItem: Entscheidungen und Plan (2026-12-07)

**Entscheidungen:**
1. **SAP-Standard-Einträge dürfen nicht aktiviert werden.** Die 692 vorhandenen SAP-Standard-Einträge (25.341 Order-Positionen, rund 4,6 % der 550.648) bleiben inaktiv. (Korrektur 2026-12-07: Bei OrderItem scheitern sie nicht, 459 Positionen auf inaktiven SAP-Einträgen wurden angelegt.) Bei OLI und QLI war die Aktivierung nötig. In der CSV `Preiseintraege_temporaer_aktivieren_EU_Prod.csv` mit dem Hinweis "Aktivierung nicht freigegeben" vermerkt.
2. **Negative Mengen werden vorerst ausgelassen.** In der EU Prod steht `enableNegativeQuantity` = `false`, in us-prod und FullCopy = `true`. In FullCopy wurde die Einstellung am 2026-11-26 10:22 von Josip Mahovlic aktiviert (Setup Audit Trail, `negativeOIQuantityEnabledOffOn`), in der EU Prod gibt es keine Änderung.
   Betroffen sind **11.957** Positionen in der Quelle (2026: 1.183, 2025: 1.596). Umsetzung: In allen sieben OrderItem-Jahres-Configs (`111` bis `117`) steht jetzt `AND Quantity >= 0` in der Query. **Offen**, bis die Einstellung in der EU Prod angeglichen ist; dann den Filter wieder entfernen und die Blöcke wiederholen.
3. **DLRS-Rollups sind akzeptiert,** die Sperrkonflikte werden durch mehrere Läufe je Block aufgefangen.
4. **Reihenfolge:** Zuerst `100_Order` (alle Jahre in einem Lauf, ggf. mehrere Läufe), danach die Jahres-Blöcke **2026 (`117`) und 2025 (`116`)**. Die Blöcke 2020 bis 2024 (`111` bis `115`) laufen später, ggf. erst am Folgetag. `110_OrderItem` (alle Jahre) wird nicht gestartet (zu groß).

**Aktivierung eigener Pricebook-Einträge für OrderItem:** 26 Standard-Einträge der 81 von uns angelegten Produkte aktiviert (26 von 26 erfolgreich, in der CSV vermerkt). In der CSV sind jetzt **142 Einträge** als aktiviert vermerkt. Dazu stehen 692 SAP-Einträge ohne Freigabe und 456 mit fehlendem Produkt.

**Block 2026 und 2025 (Quelle):** 2026: 78.366 Positionen (davon 1.183 mit negativer Menge, ausgelassen), 2025: 92.103 Positionen (1.596 negativ). Alle Ersteller beider Jahre sind auf EU-User gemappt, ein Ersteller-Fallback ist dort nicht nötig.
Die Jahres-Blöcke laden nach dem Lauf der Orders. Eine Simulation der Positionen ist erst nach `100_Order` aussagekräftig, vorher fehlt jeder Parent (Order).

**Offen:** Live-Lauf `100_Order`, Order-Owner-Nachlauf (polymorph, wie Lead und Quote, Leseberechtigung der neuen Owner auf Order noch zu prüfen), OrderItem-Blöcke 2026 und 2025, danach 2020 bis 2024. Nicht migrierbare Positionen am Ende zählen und festhalten: SAP-Einträge (25.341), negative Mengen (11.957), Produkt fehlt (456 Einträge, rund 6.077 Positionen).

## Order (100_Order): Live-Lauf vom 2026-12-07 (Studio)

**Ergebnis:** `ok`, Exit 0, Dauer 6,7 Minuten (FullCopy: 8,4 Minuten). **148.057 von 148.057** Orders angelegt, **Insert 0 Fehler**, 0 Missing Parents. Die "296.114 updated" sind zwei Folgedurchgänge. In den Update-Durchgängen 6 Fehler (`DUPLICATE_VALUE` bei `OrderCrossOrgTraceID__c`). Die EU hat jetzt 160.289 Orders (vorher 12.230), davon 148.057 mit Trace-ID.

**Die 6 Fehler sind folgenlos:** Jede der 6 Trace-IDs gehört in der EU genau einer Order (keine Dubletten), und bei den 6 Orders sind alle geprüften Verknüpfungen korrekt (19 Verknüpfungen, 0 Abweichungen; `Installer__c` nicht geprüft). Der Fehler entstand beim Wiederschreiben der Trace-ID im Update-Pass.

**Geprüft (alle 148.057 gegen die Quelle):** Währung alle USD, `Status` alle `Draft`, Pricebook alle Standard Price Book, Ersteller wie in der Quelle (Charles Lerebours 78.514, JK Admin 69.426, Zach Tolley 69 ...).
Feldvergleich je Order (`EffectiveDate`, `PoNumber`, `SAP_Order__c`, `CreatedDate`, `Sales_Order_Amount__c`, `Total_Cost__c`, `Effective_Total_Cost__c`, `Order_Level_Discount__c`, `Total_of_Discountable_Item__c`): **0 Abweichungen**. Die Summenfelder stimmen jetzt, weil noch keine Positionen geladen sind (DLRS rechnet sie nach den Positionen neu).
Owner: alle 148.057 gehören `Salesfive DevOps` (Nachlauf offen).

**Hinweis zur Abfrage:** Die sf-CLI liefert pro Abfrage höchstens 50.000 Zeilen. Vergleiche über große Objekte seitenweise nach Id holen. Das Skript `scripts/lead_owner_csv.py` wurde entsprechend korrigiert (es hatte bei der EU-Abfrage der vorhandenen Datensätze auf 50.000 begrenzt).

## Order-Owner-Nachlauf: Berechtigung (Stand 2026-12-07, vor dem Schreiben)

CSV `order_owner_update.csv` erzeugt: 148.057 Orders, 139.404 auf gemappte EU-User, 8.653 auf den Fallback `US Data Migration` (40 verschiedene Owner, alle aktiv).
Ein Owner-Wechsel braucht Lesezugriff des neuen Owners auf Order (sonst `TRANSFER_REQUIRES_READ`, wie bei Quote). Prüfung der Objektberechtigungen der zugewiesenen Profile und Permission Sets:
- **25 von 40 Owner dürfen Order lesen:** 66.256 Orders (**44,8 %**).
- **15 von 40 Owner dürfen Order nicht lesen:** 81.801 Orders (**55,2 %**). Größte: JK Admin 49.627, Jennifer Singleton 12.073, Terah Shear 7.243, Kayla Moody 4.809, Shauna Priddy 4.111, Walker Priddy 1.608.
**Offen / Entscheidung:** Owner nur für die 66.256 setzen (gemischter Stand), alle Orders beim Lauf-User lassen oder den 15 Usern Order-Lesezugriff geben (Berechtigungsänderung an Produktivusern, nicht ohne Freigabe). Eine Einstellung wie bei Quote ist bei Order nicht bekannt, nicht geprüft.

## OrderItem 2026 (117): Simulation (2026-12-07)

Quelle (mit `Quantity >= 0`): 77.183 Positionen. Simulation Exit 0: 77.183 Inserts, 0 Fehler, **3.716 Positionen mit fehlendem Parent** (106 Produkte ohne EU-Gegenstück: `Product2Id`, `PricebookEntryId`, `Product_Invoiced__c`). Alle Orders, Ersteller und die übrigen Pricebook-Einträge lösen sich auf, keine negativen Mengen in der Ausgabe.
**Erwartung für den Live-Lauf 2026 (korrigiert nach dem Lauf):** 77.183 abzüglich 3.716 (Produkt fehlt), also rund **73.467 Positionen (95 %)**. Positionen auf inaktiven Einträgen blockieren bei OrderItem nicht. Dazu mögliche Sperrkonflikte (DLRS), die mehrere Läufe brauchen.
Für 2025 (92.103 Positionen, 1.596 negativ ausgelassen): 3.293 Positionen liegen auf nicht freigegebenen SAP-Einträgen.

**Entscheidung Order-Owner (2026-12-07):** Die Owner der Orders werden **erst nach der Zuweisung der Permission Sets gesetzt**, also wenn die Vertriebs-User Lesezugriff auf Order haben. Bis dahin gehören alle 148.057 Orders `Salesfive DevOps`, es wird nichts geschrieben.
Dasselbe gilt für die **1.294 Quotes**, deren Owner an fehlendem Quote-Lesezugriff scheiterten (siehe Abschnitt "Quote-Owner"). Beide Nachläufe können nach der Zuweisung in einem Zug erfolgen:
- Order: CSV `order_owner_update.csv` neu erzeugen (`python3 scripts/lead_owner_csv.py <csv> --sobject Order --trace-field OrderCrossOrgTraceID__c`), danach `sf data upsert bulk --sobject Order --external-id OrderCrossOrgTraceID__c`. Die Aktualisierung der Order ändert weder `Status` noch SAP-Felder, ein SAP-Versand wird dadurch nicht ausgelöst.
- Quote: wie dokumentiert, dafür muss `enableQuotesWithoutOppEnabled` wieder kurz aktiv sein (Fenster wie am 2026-12-07, 38 Sekunden).
- Vorher prüfen, ob alle Owner Lesezugriff haben (Objektberechtigungen je Owner abfragen). Die Owner-CSV vor dem Lauf neu erzeugen, weil bis dahin weitere User dazugekommen sein können.

## OrderItem 2026 (117_OrderItem_2026): Läufe vom 2026-12-07 (Studio)

**Läufe:**

| Lauf | Dauer | Inserts versucht | angelegt | Fehler |
|---|---|---|---|---|
| 1 | 17,8 min | 77.183 | 27.201 | 49.982 (47.832 Sperrkonflikte `UNABLE_TO_LOCK_ROW`, 2.150 Produkt/Pricebook-Eintrag fehlt) |
| 2 | 26,7 min | 49.982 | 36.379 | 13.603 (10.366 Sperrkonflikte, 3.237 Produkt/Pricebook-Eintrag fehlt) |

**Stand nach Lauf 2:** **63.580 von 77.183** Positionen in der EU (82,4 %), alle in USD, keine Dubletten. Ein weiterer Lauf ist nötig.
**Erwartung nach Lauf 3:** Die 10.366 Sperrkonflikte werden wiederholt. Dauerhaft fehlschlagen die Positionen mit fehlenden Produkten: 3.237 bisher sichtbar, laut Simulation insgesamt 3.716 (die übrigen rund 479 stecken noch in den Sperrkonflikten). Endstand damit rund **73.467** (77.183 minus 3.716).

**Geprüft (angelegte Positionen gegen die Quelle, 63.580):** Menge, Preis, Service-Datum, Ende-Datum, Beschreibung und Erstelldatum: **0 Abweichungen**. Alle Positionen haben ein Gegenstück in der Quelle.

**Wichtiger Befund (Korrektur einer Annahme):** Positionen auf **inaktiven Pricebook-Einträgen** werden bei OrderItem **angelegt** (anders als bei OLI und QLI). Im Block 2026 sind 459 Positionen auf inaktiven Standard-Einträgen der SAP-Gruppe angelegt worden, ohne dass wir diese aktiviert haben (Produkte ebenfalls inaktiv).
Damit ist die **Aktivierung der 692 SAP-Standard-Einträge für OrderItem nicht nötig** (und war nicht freigegeben). Die 25.341 Positionen darauf gehen nicht verloren. Der Aufwand der Liste gilt nur für OLI und QLI (erledigt). Die Hinweise in der CSV sind entsprechend korrigiert.

**Lauf 3 (Studio):** `ok`, Exit 0, 21,1 Minuten. 13.603 Inserts versucht, **9.887 angelegt, 3.716 fehlgeschlagen** (alle `Required fields are missing: [PricebookEntryId, Product2Id]`, Produkt ohne EU-Gegenstück), keine Sperrkonflikte mehr.
**Endstand Block 2026: 73.467 von 77.183** Positionen (genau die Erwartung), alle USD. Die 3.716 fehlenden sind die Positionen mit den 106 Produkten ohne EU-Gegenstück (Produktentscheidung). Hinzu kommen die 1.183 bewusst ausgelassenen negativen Mengen (Quelle gesamt 78.366).

## Order-Summenfelder nach dem Laden der Positionen (Befund 2026-12-07)

Vergleich der 20.913 Orders des Jahres 2026 mit der Quelle nach Lauf 3:
- **19.874 Orders (95 %) haben abweichende Summenfelder.** `Sales_Order_Amount__c` (16.961), `Effective_Total_Cost__c` (18.838), `Order_Level_Discount__c` (18.421), `Total_of_Discountable_Item__c` (18.826), `Total_Cost__c` (2.994, meist Rundung im vierten Nachkommastellen), `TotalAmount` (1.807).
- **Ursache: Das Laden der Positionen überschreibt die vier Felder mit `0`** (DLRS-Realtime-Rollups auf `OrderItem`, siehe Auswertung). Beleg: **Orders ohne Positionen in der EU (1.236): 0 Abweichungen** (die migrierten Werte der Order stimmen). **Orders mit Positionen (19.677): bei 18.930 stehen in allen vier Feldern `0`**, in der Quelle hatten sie Werte (z. B. `Sales_Order_Amount__c` 69,96 gegenüber 0).
  Die Rollups rechnen offenbar aus Item-Feldern, die in der EU nicht oder anders befüllt sind, und ergeben 0.
- `TotalAmount` (Standard-Rollup) weicht bei 1.807 Orders ab. Das ist durch fehlende Positionen erklärt (1.950 Orders haben weniger Positionen als in der Quelle: fehlende Produkte, ausgelassene negative Mengen; 927 Orders haben gar keine Position in der EU, obwohl die Quelle welche hat).

**Plan (noch nicht umgesetzt):** Die Order-Summenfelder werden **am Ende** wiederhergestellt: Nach dem Laden **aller** OrderItem-Blöcke (2020 bis 2026) wird `100_Order` noch einmal gelaufen (Update der vorhandenen Orders, die Felder werden wieder auf die Quellwerte gesetzt). Bis dahin ist jeder neue Positionsblock für seine Orders eine neue Überschreibung, ein früherer Lauf würde wieder zurückgesetzt.
Nach dem Order-Update die Felder erneut gegen die Quelle vergleichen. Die Annahme, dass ein Update der Order die DLRS-Summen nicht wieder auf 0 setzt, ist **noch nicht getestet** (die Auswertung nennt nur `dlrs_OrderItemTrigger`).

## Asset (120_Asset): Vorprüfung und Simulation (2026-12-07)

**Quelle:** 45.331 Assets (2023: 1.041, 2024: 11.296, 2025: 30.020, 2026: 2.974). Alle 28 Felder der Query sind im Ziel vorhanden und schreibbar, `OwnerId` ist bei Asset nicht polymorph (nur User) und steht in der Query. Alle Owner sind auf EU-User gemappt (kein Fallback nötig). `DigitalAssetStatus`, `Status` und `StatusReason` sind in der Quelle nie befüllt. `CreatedDate`/`CreatedById` sind bei Asset nicht schreibbar (wie in FullCopy).
**Simulation (Exit 0, 1:30 min, nichts geschrieben):** 45.331 Inserts, 0 Fehler. Die Simulation prüft keine Validierungsregeln.

**Zwei Probleme, die Entscheidungen brauchen:**
1. **Namen über 40 Zeichen: 9.888 Assets (21,8 %).** Im Ziel gilt die Regel `Asset_Name_max_40_Chars` mit der Formel `IF(LEN(Name) > 40, true, false)` (Meldung: Grenze wegen SAP). Es gibt **keinen Bypass** (keine Profil- oder Berechtigungsausnahme in der Formel). Längster Name: 91 Zeichen (366 Assets über 80). Beispiel: "1457104 - Planet Fitness Passion 40/3 AC White - 12min" (54 Zeichen, Muster "<Nummer> - <Produktname>").
   Optionen: (a) Name auf 40 Zeichen kürzen und den vollen Namen in `Description` ablegen, (b) diese Assets auslassen (damit auch Cases mit diesen Assets ohne `AssetId`), (c) die Regel vorübergehend deaktivieren (Konfigurationsänderung in der Produktivorg, nicht ohne Freigabe).
2. **Produkt fehlt bei 10.617 Assets (23 %):** 397 Produkte ohne EU-Gegenstück (Missing Parent `Product2Id`). `Product2Id` ist bei Asset kein Pflichtfeld, die Assets würden **ohne Produkt** angelegt. Das hängt an der offenen Produktentscheidung (die 397 Produkte gehören zu den 2.133 nicht zugeordneten).

**Aus FullCopy zusätzlich bekannt:** `SC_AssetTrigger` verursacht im Update-Pass `Too many future calls: 51` (laut Übergabe-Doku unkritisch, weil kein Asset eine `ParentId` hat).

## Case (130_Case): Vorprüfung (2026-12-07)

**Quelle:** 42.002 Cases. Config hat einen Ersteller-Fallback (sechs US-User auf `005Dn000008FyWSIA0`), `OwnerId` steht nicht in der Query (polymorph, Owner per Nachlauf nach der Permission-Set-Zuweisung). `RecordType.DeveloperName` wird über ein ValueMapping mit 5 Einträgen gemappt (US: Accounting, JK America, Service, Sunlync, Zendesk Ticket Sync; EU: SF Support, Support BeNeLux, Support DE & RoW, Support General, Support SunLync). 5.511 der scheiternden Cases haben keinen Record Type.
**Restricted Picklists:** 42 restricted Felder in der Query. Bei **sieben** fehlen genutzte US-Werte im Ziel, das lässt **6.192 Cases (14,7 %)** beim Insert scheitern (`INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST`; in FullCopy 6.120):
`Sunlync_Case_Reason__c` 2.820 Cases, `Service_Case_Escalation__c` 1.992, `Service_Case_Type__c` 825, `SL_T__c` 578, `SunLync_Software_Build__c` 45, `Service_Resolution__c` 9, `SunLync_Software_Version__c` 2.
Bei `Sunlync_Case_Reason__c` entstehen alle 13 Abweichungen durch angehängte geschützte Leerzeichen (NBSP) in den US-Werten, ein bereinigter Wert existiert im Ziel.
**Nicht restricted, aber ohne Entsprechung im Ziel (Werte würden unverändert geschrieben):** `Type` 39.144 Cases (z. B. `SunLync` 6.971, `Spam` 925), `Origin` 681, `Status` 352 (`On Hold`, `In Process`), `Priority` 168, `Reason` 2.
**Entscheidungsliste:** [Case_Picklist_Mapping_Entscheidung_EU_Prod.csv](Case_Picklist_Mapping_Entscheidung_EU_Prod.csv): je Feld und US-Wert die Anzahl Cases, die erlaubten EU-Werte, ein Vorschlag (automatisch nur bei den NBSP-Fällen) und die Spalte `Entscheidung_EU_Wert` zum Ausfüllen.
**Aus FullCopy zusätzlich bekannt:** Validierung "Asset muss zum Account passen" (2.568 Cases), 1.809 Cases mit Asset, das fehlte. Die Automatisierung (E-Mails, Zuweisung) auf Case ist noch in Auswertung (Agent läuft).

## Task und Event (140, 150)
Das Trace-Feld `ActivityCrossOrgTraceID__c` ist in der EU Prod weiterhin nicht sichtbar (Stand 2026-12-07). Ohne das Feld können beide Objekte nicht laufen. `WhatId`/`WhoId` sind polymorph und werden nach dem Lauf per Bulk-Update gesetzt (wie in FullCopy).

## Asset: Namenskürzung umgesetzt (2026-12-07)

**Entscheidung:** Namen über 40 Zeichen werden auf 40 Zeichen gekürzt (`substring(0, 40).trim()`), der volle Name kommt in die `Description`: Ist sie leer, steht dort `Originalname: <voller Name>`; ist sie belegt, bleibt der vorhandene Text unverändert und `\n\nOriginalname: <voller Name>` wird angehängt.
Umsetzung als `core:RecordsTransform` in `sfdmu/120_Asset/export.json` (die Transformation für `Description` muss **vor** der für `Name` stehen, sonst sieht sie den schon gekürzten Namen).
**Simulation (Exit 0, 0 Fehler):** 45.331 Inserts, **0 Namen über 40 Zeichen**, längster Name 40. 9.888 Assets mit `Originalname:` in der Description: **9.449 neu befüllt, 439 an vorhandene Description angehängt**. Alle 35.443 Assets mit kurzem Namen haben unveränderte Description. Die Kürzung erzeugt keine doppelten Namen (9.888 verschiedene).
**Bekannte Folge:** Das Ende der gekürzten Namen fehlt im Namensfeld (z. B. "... - 12min" wird "... AC Wh"), der volle Name steht in der `Description`.

## Automatisierung Asset, Case, Task, Event in der EU Prod (Auswertung, 2026-12-07)

Vollständige Auswertung (vom Agenten aus dem Quelltext erstellt): [technical-documentation/Case_Task_Event_Asset/Automatisierung_Auswertung.md](technical-documentation/Case_Task_Event_Asset/Automatisierung_Auswertung.md). Ein Teil der Aussagen unten wurde von mir im Quelltext nachgeprüft (markiert).

**Asset:**
- **Callout an das produktive SAP (KORRIGIERT am 2026-12-07 nach den Läufen):** Der `SC_AssetTrigger` ruft nach **jedem** Update `SC_AssetToCPI.processRequest` auf, außer der User hat das Profil `SAP Integration` oder ist AutomatedProcess ("External System Administrator" gehört nicht dazu).
  Dort gibt es Sonderfälle (Account-Wechsel: DISMANTLETP/INSTALL, `ParentId`-Änderung: DISMANTLEEQ/INSTALL, Betriebsstunden: CHANGEHOURS). **Alle anderen Updates senden eine `CHANGEDATA`-Anfrage** (`SC_SAPTransfer.transferAsset`, `@future(callout=true)`) an das produktive SAP.
  Die frühere Aussage in diesem Dokument, Callouts entstünden nur in den drei Sonderfällen, war falsch (ich hatte den Quelltext nur bis `parentChangeRequired` gelesen). Die Zusammenfassung des Agenten ("jedes Asset-Update löst einen Callout aus") war richtig. Der Insert löst keinen Callout aus.
- **Aber (verifiziert):** `processRequest` fragt je Datensatz vor der Bedingung 2 bis 4 SOQL ab (Accounts und Parent-Assets). Bei Update-Chunks mit 200 Datensätzen scheitern deshalb viele Updates am Limit (`Too many SOQL queries`/Future-Limit, wie in FullCopy `Too many future calls: 51`). Unkritisch, weil die Lookups schon beim Insert stehen, aber der Update-Pass erzeugt viele Fehler.
- **Adressfelder werden beim Insert überschrieben (verifiziert):** `beforeInsert` ruft `processAccountIdChange` auf und setzt Street, City, State, PostalCode und Country des Assets aus der Lieferadresse des Accounts. Die Adressfelder aus der Quelle (in unserer Query) gehen dabei verloren.
- Validierung `Asset_Name_max_40_Chars` ist mit der Kürzung umgangen (siehe oben).
- Empfehlung: Pilot mit wenigen Assets, danach prüfen, ob SAP-Aufrufe oder Apex-Jobs entstehen.

**Case (Aussagen des Agenten, nicht nachgeprüft):**
- Keine ausgehende Kundenmail im Quelltext. Die Auto-Response-Regel "Autoresponder" ist aktiv (Annahme des Agenten: bei Bulk-API-Insert nicht ausgelöst, **ungeprüft**). Keine Assignment- und Escalation-Regel für Case, keine Workflow-Regeln.
- Intern: Der Flow `SF_Support` mailt bei Status- oder Assignee-Wechsel. Der Milestone-Prozess "de - premium" mailt bei offenen Cases (Status `New`) an `Support_DE_RoW_Management`.
- Der Trigger vergibt automatisch ein **Entitlement**, der Milestone-Start hängt an `CreatedDate`, bei historischen Cases also sofort überfällig. Flows **kürzen den Betreff auf 40 Zeichen und überschreiben `Type` und Language**.
- Validierung "Asset muss zum Account passen" (`Asset.AccountId <> AccountId`), kein Bypass. Rund 50 restricted Picklists.
- **Owner nie auf die Queues `Support_DE_RoW` oder `Support_BeNeLux` setzen** (löst `routeWork` aus).
- Empfehlung: Pilot mit 200 Cases, dabei prüfen, ob E-Mails, Entitlements oder Milestones entstehen. Nicht ohne Pilot live.

**Task (Aussagen des Agenten):** Kein SMS-, RingCentral- oder Mail-Flow aktiv, nur eine interne Custom Notification, wenn der Owner eine Gruppe ist. Der Managed-Trigger `aircall.TaskTrigger` war nicht lesbar. **Event:** Ein Flow setzt nur `Location`, die Managed-Trigger `FSL.TR004_*` sind nicht lesbar. Beide unkritisch mit Vorbehalt, Pilot empfohlen.

**Nicht geprüft (Agent):** Managed-Trigger (Aircall, FSL), ob der Lauf-User den SAP-Principal nutzen darf, ob SFDMU/Bulk API Auto-Response oder User-Mails auslöst, ob geschlossene Cases Milestones erzeugen, Deliverability, `SC_EmailMessageTrigger`, Limits mit echten Daten.

## OrderItem 2025 (116_OrderItem_2025): Läufe vom 2026-12-07 (Studio)

**Läufe (3):**

| Lauf | Dauer | Inserts versucht | angelegt | Fehler |
|---|---|---|---|---|
| 1 | 19,5 min | 90.507 | 30.357 | 60.150 (55.594 Sperrkonflikte, 4.556 Produkt fehlt) |
| 2 | 27,3 min | 60.150 | 33.066 | 27.084 (20.598 Sperrkonflikte, 6.486 Produkt fehlt) |
| 3 | 24,6 min | 27.084 | 19.413 | 7.671 (alle Produkt fehlt, keine Sperrkonflikte mehr) |

**Endstand Block 2025: 82.836 von 90.507** Positionen (genau die Erwartung aus der Simulation), alle USD, keine Dubletten. Die 7.671 fehlenden sind Positionen mit 593 Produkten ohne EU-Gegenstück (Produktentscheidung). Dazu kommen die 1.596 bewusst ausgelassenen negativen Mengen.
**Geprüft (alle 82.836 gegen die Quelle):** Menge, Preis, Service-Datum, Ende-Datum, Beschreibung, Erstelldatum: 0 Abweichungen, alle Positionen haben ein Gegenstück in der Quelle. Positionen auf inaktiven Einträgen wurden wie bei 2026 ohne Aktivierung angelegt.
**OrderItems gesamt mit Trace-ID in der EU: 156.303** (2026: 73.467, 2025: 82.836).
**Wie bei 2026:** Die Order-Summenfelder der 2025-Orders sind jetzt ebenfalls durch DLRS überschrieben und werden am Ende mit dem letzten `100_Order`-Lauf wiederhergestellt.

## Case (130_Case): Simulation und Befunde (2026-12-07, vor dem Asset-Lauf)

**Reihenfolge:** Asset vor Case. Die Simulation von `130_Case` war nur ein Konfigurationstest, 8.134 Cases haben dort ein fehlendes Asset (`AssetId`), weil die Assets noch nicht in der EU sind. Case läuft erst nach Asset.
**Simulation (Exit 0, 2:44 min, nichts geschrieben):** 42.011 Inserts, 0 Fehler. Missing Parents: `AssetId` 8.134 Cases (Asset noch nicht migriert), `Customer_Support_Agent__c` 607 Cases (4 US-User ohne EU-Gegenstück: Duston Williamson 581, Brittany Ball 12, Kristie Carter 9, Chris Escobar 5; das Feld bleibt leer), `ContactId` 1.

**Config angepasst:**
- **Ersteller-Fallback erweitert:** Die Transformation deckte nur 6 US-User ab. 17 weitere inaktive Support-User ohne EU-Gegenstück hatten **11.730 Cases** angelegt (u. a. Dustin Hayden 7.520, Brittany Ball 1.031, Chris Escobar 717, Duston Williamson 674, Bond Rouse 534, Kristie Carter 500). Die Transformation umfasst jetzt 23 User, alle `CreatedById` werden aufgelöst (Simulation: 42.011 von 42.011 auf EU-User).
- **`Sunlync_Case_Reason__c`:** 13 Werte mit angehängten geschützten Leerzeichen sind per `ValueMapping.csv` auf den exakten EU-Wert gemappt (2.820 Cases). Die übrigen restricted Werte bleiben bis zur Entscheidung (Liste `Case_Picklist_Mapping_Entscheidung_EU_Prod.csv`, noch nichts eingetragen): `Service_Case_Escalation__c` 1.992, `Service_Case_Type__c` 825, `SL_T__c` 578, `SunLync_Software_Build__c` 45, `Service_Resolution__c` 9, `SunLync_Software_Version__c` 2. Diese rund 3.450 Cases würden beim Insert scheitern und sich später nachladen lassen.

**Record Type (offen, wichtig):** Das Mapping der Record Types (US `Zendesk_Ticket_Sync`, `Accounting`, `Customer_Support`, `Service` auf `Support_General`, `Sunlync` auf `Support_SunLync`) greift laut FullCopy **nicht**: Dort haben **alle 32.427** migrierten Cases den Record Type `Support_BeNeLux` (Standard-Record-Type des Lauf-Users). In der Quelle haben 33.157 von 42.002 Cases gar keinen Record Type, der Rest verteilt sich auf fünf Typen.
In der EU Prod ist für den Lauf-User ebenfalls `Support BeNeLux` der Standard-Record-Type (`Support General` und `Support SunLync` sind für den User nicht verfügbar). Ohne Gegenmaßnahme landen alle 42.000 Cases dort.
Ein Record Type steuert in der EU Prod Entitlement, Milestones und Flows (Auswertung der Automatisierung). Das Ziel-Record-Type muss vor dem Lauf entschieden und im Pilot getestet werden. Voraussetzung wäre auch die Verfügbarkeit der Record Types für den Lauf-User.

## Asset (120_Asset): Läufe vom 2026-12-07 (Studio, 2 Läufe)

**Ergebnis:** Lauf 1 (16:29 UTC, 8,5 min): **45.331 von 45.331 Assets angelegt, Insert 0 Fehler**, 10.617 Missing Parents (Produkt). Lauf 2 (16:38 UTC, 9,6 min): keine Inserts, nur Update-Durchgänge. EU: 45.331 Assets mit Trace-ID, alle USD.
**Alle Update-Durchgänge sind gescheitert:** Jede der 45.331 Zeilen in beiden Läufen (zusammen rund 225.000 Update-Versuche) endete mit `CANNOT_INSERT_UPDATE_ACTIVATE_ENTITY: SC_AssetTrigger: System.LimitException: Too many future calls: 51`. Der Trigger will je Datensatz einen `@future`-Callout einreihen, bei 200er-Chunks überschreitet das das Limit von 50, die Transaktion wird zurückgerollt.

**Wurde etwas an SAP gesendet? Nein (geprüft per `AsyncApexJob`):** Seit 16:20 UTC gibt es 3 Future-Jobs `SC_SAPTransfer.transferAsset`. Sie wurden von den Technikern Ralf Heidemann (zwei, 16:22 und 16:39) und Kurt Reh (16:56) ausgelöst, also vom normalen Tagesgeschäft. **Kein `transferAsset`-Job stammt von `Salesfive DevOps`** (unserem Lauf-User). Weil alle Updates zurückgerollt wurden, wurden keine Callouts eingereiht.
**Das war Glück durch das Limit, keine Absicherung.** Ein Update-Lauf mit höchstens 50 Datensätzen je Transaktion würde echte `CHANGEDATA`-Anfragen mit US-Daten an das produktive SAP senden.

**Geprüft (45.331 gegen die Quelle):** Seriennummer, Installations- und Kaufdatum, Menge, Preis, Status: 0 Abweichungen. Account und Contact bei allen gesetzt wie in der Quelle. Namen: alle 9.888 Namen über 40 Zeichen korrekt gekürzt und mit `Originalname:` in der Description. Owner sind direkt beim Insert gesetzt (Charles Lerebours 36.760, JK Admin 5.612, Lynetta Romine 1.149 ...).
**Abweichungen:** Produkt bei 10.617 Assets nicht gesetzt (30.091 in der Quelle, 19.474 in der EU, wie vorhergesagt). Adressfelder weichen bei rund 975 Assets (2,2 %) ab (Straße 975, Stadt 946, PLZ 943, Land 946): Der Insert-Trigger überschreibt sie mit der Lieferadresse des Accounts.

**Folge und Regel:**
- **`120_Asset` nicht noch einmal laufen lassen.** Jeder Lauf besteht aus Update-Durchgängen auf allen Assets. Die Updates scheitern aktuell am Limit, würden aber bei kleinen Chunks echte SAP-Aufrufe auslösen.
- **Das nachträgliche Setzen des Produkts bei den 10.617 Assets ist ein Update** und damit nur möglich mit einem User mit Profil `SAP Integration`, mit deaktiviertem Trigger (Org-Änderung) oder wenn der Kunde SAP-Aufrufe für diese Assets akzeptiert. Alternative: Assets löschen und nach der Produktentscheidung neu anlegen (nur Insert). Offen.
- Für Task und Event gilt die gleiche Vorsicht: Änderungen an Assets nur über Inserts.

## Case: Freigabeprüfung vor dem Lauf (2026-12-07, nach dem Asset-Lauf)

**Ergebnis: Case ist noch nicht freigegeben.** Zahlen aus der Quelle (42.018 Cases):
- **Asset/Account-Regel:** Bei **3.466 von 8.137 Cases mit Asset** passt der Account des Cases nicht zum Account des Assets. Die Regel im Ziel (`Asset.AccountId <> AccountId`, kein Bypass) lehnt diese Cases ab (FullCopy: 2.568). Option: Diese Cases ohne `AssetId` laden (Query-Filter plus zweiter Lauf mit `AssetId` leer).
- **Record Type:** Ohne Gegenmaßnahme landen alle Cases im Standard-Record-Type des Lauf-Users, `Support_BeNeLux` (in FullCopy bei allen 32.427 so). In der Quelle haben 33.157 Cases keinen Record Type.
- **Restricted Picklists:** Rund 3.450 Cases scheitern weiter, bis die Entscheidungsliste (`Case_Picklist_Mapping_Entscheidung_EU_Prod.csv`) ausgefüllt ist (die 2.820 Cases mit `Sunlync_Case_Reason__c` sind per Mapping gelöst).
- **Offene Cases:** **832** Cases sind nicht geschlossen (New 437, In Process 265, On Hold 89, Escalated 41; nach Jahr: 2023: 48, 2024: 64, 2025: 167, 2026: 553). Nach der Auswertung der Automatisierung lösen offene Cases mit Status `New` interne Mails aus (Milestone-Prozess an `Support_DE_RoW_Management`), und der Entitlement-Milestone hängt am historischen `CreatedDate`.
- **Owner:** 12.798 Cases (30 %) gehören in der Quelle Queues. `OwnerId` steht nicht in der Query. Beim späteren Nachlauf nie auf die EU-Queues `Support_DE_RoW` und `Support_BeNeLux` setzen (Routing).
- **Flows (Aussage des Agenten):** kürzen den Betreff auf 40 Zeichen und überschreiben `Type` und Sprache.

**Empfohlenes Vorgehen:** (1) Record Type und Asset/Account-Umgang entscheiden, (2) Picklist-Mapping eintragen, (3) Pilot mit 200 **geschlossenen** Cases, dabei Record Type, Betreff, Entitlement und Milestones prüfen und kontrollieren, ob Mails entstehen, (4) Gesamtlauf der geschlossenen Cases, (5) die 832 offenen Cases zuletzt und getrennt.


## Case (130_Case): Läufe, Record Type, Nachbearbeitung (2026-12-07, Studio und Bulk-Nachläufe)

**Entscheidungen (Projektverantwortlicher):** Record Type `Support_General` für alle; Cases mit Asset/Account-Abweichung werden ohne `AssetId` geladen (Liste: [Cases_ohne_Asset_wegen_Account_Abweichung.csv](Cases_ohne_Asset_wegen_Account_Abweichung.csv), 3.467 Cases, davon 3.358 geschlossen); restricted Picklists zunächst leer, später nachladen; offene Cases zuletzt.

**Lauf 1 (Studio, live, gestartet 18:29, also vor der Config-Anpassung):** Studio meldete "42.025 eingefügt, 0 Fehler". Tatsächlich scheiterten laut Bulk-Job **6.531 Inserts**: Asset gehört nicht zum Account 3.108, `Service_Case_Escalation__c` 1.992, `Service_Case_Type__c` 806, `SL_T__c` 569, `SunLync_Software_Build__c` 9, `Service_Resolution__c` 9. Die Studio-Kennzahl zählt verarbeitete, nicht erfolgreiche Zeilen. Der Lauf lief ohne `IsClosed`-Filter, dadurch kamen 653 offene Cases in die EU (651 aus der US-Quelle offen). Lehre: Lauf-Ergebnis immer gegen die Org prüfen (Bulk-Job `sf data bulk results`).

**Record Type:** SFDMU setzt den Record Type nicht. Getestet in Simulationen (200 Cases): `RecordType.DeveloperName` in Query/Transform (Feld wird entfernt), feste Ziel-ID per Transform (`#N/A`), ValueMapping auf `RecordTypeId` mit DeveloperName, Quell-ID, Ziel-DeveloperName und Ziel-ID (jeweils leer). Alle Cases erhielten beim Insert den Default `Support_BeNeLux`. Der Default des Migrationsusers ließ sich nicht ändern (Profil). Verfügbar ist `Support_General` nach Freigabe aller Record Types im Permission Set.

**Automatisierung (Agent, [Case_Automation_RecordType_Wechsel.md](technical-documentation/Case_Task_Event_Asset/Case_Automation_RecordType_Wechsel.md)):** Der Flow `SC_Benelux_Case_Trigger` läuft nur bei `Support_BeNeLux`, kürzt den Betreff auf 40 Zeichen, überschreibt `SC_Original_Subject__c`, setzt `Language__c` (English) und `Global_Visibility__c` (false). Keine Kundenmails, Callouts, Assignment- oder Escalation-Regeln in den Szenarien. Autoresponder: beim Pilot keine `EmailMessage` entstanden (Beweis nicht möglich, kein Hinweis auf Versand). Der Wechsel BeNeLux nach General erzeugt keine Fehler.

**Pilot (live, 200 zuvor fehlgeschlagene geschlossene Cases):** 200 von 200 angelegt, danach Record-Type-Update 200 von 200. Betreff bei 35 Cases gekürzt, `SC_Original_Subject__c` enthielt den vollen Text. `Language__c` und `Global_Visibility__c` gibt es in der US-Org nicht (kein Datenverlust). `Sunlync_Case_Reason__c`: NBSP entfernt (gewollt).

**Lauf 2 (Studio, aktuelle Config mit Filter `IsClosed = true`) und Nachläufe:**
- Geschlossene Cases in der EU: 41.186 von 41.189, die restlichen 3 wurden in einem Nachlauf (Filter auf die drei Ids, live) geladen, siehe unten. Damit sind alle 41.189 geschlossenen Cases in der EU.
- Record Type: Bulk-Update (nur Trace-ID und `RecordTypeId`) für 41.637 Cases, 41.637 erfolgreich, 0 Fehler. Danach sind alle 41.837 Cases mit Trace-ID `Support_General`.
- Betreff: 7.798 gekürzte Betreffs per Bulk-Update aus der US-Quelle wiederhergestellt (alle ein Präfix des Originals, `SC_Original_Subject__c` identisch). Danach 0 Abweichungen zur Quelle.
- Fehlende Parents 610 (`Customer_Support_Agent__c` 603 in der Simulation, `ContactId` 1): die Felder wurden leer geladen.

**Offen:**
- Offene Cases: 188 von 839 fehlen (Stand vor dem Nachlauf der 3 geschlossenen). Die 651 vorhandenen offenen Cases hatten Flows und Milestones (Priority High bei "Kundenvorgang eskalieren"); prüfen, ob Priorität oder Daten verfälscht sind.
- Restricted Picklists nachladen (Entscheidung zu `Case_Picklist_Mapping_Entscheidung_EU_Prod.csv` steht aus). Beim Nachladen erneut Flows und Trigger.
- Case-Owner per Nachlauf nach der Permission-Set-Zuweisung (nie auf die Queues `Support_DE_RoW`/`Support_BeNeLux`).
- Entitlements und Milestones auf den geladenen Cases stichprobenartig prüfen.

**Nachlauf der 3 fehlenden geschlossenen Cases (Studio-Config, Filter auf die drei Ids, live):** Der erste Versuch scheiterte bei allen 3 mit `bad value for restricted picklist field: E104/#420` bzw. `E170`. Ursache: `Error_Code__c` ist in der EU ein **abhängiges** Picklist (Controlling-Feld `Service_Case_Reason__c`, gültig nur bei "Error Code"). In der US-Org stehen diese drei Cases mit `Service_Case_Reason__c` = "Other" (00013225) bzw. "Maintenance / Wear & Tear" (00014877, 00020634) und trotzdem einem Fehlercode. Die Werte selbst sind in der EU erlaubt (alle Record Types), es ist die Kombination. Dieses Feld stand nicht in meiner Liste der restricted Felder, weil ich nur fehlende Werte geprüft hatte, nicht die Abhängigkeit. Es betrifft in der ganzen Quelle nur diese 3 Cases (1.978 weitere Cases mit Fehlercode haben "Error Code" als Grund).
Lösung: `Error_Code__c` wurde bei diesen 3 per Transform geleert. Verlorene Werte, falls später nachgetragen werden soll: `500VQ00000VTTcgYAH` (00013225) = `E104/#420`, `500VQ00000WufZJYAZ` (00014877) = `E170`, `500VQ00000dRRlgYAG` (00020634) = `E104/#420`. Danach: Insert 3 von 3, Record-Type-Update auf `Support_General` 3 von 3, Betreff unverändert (waren kürzer als 40 Zeichen). Der Transform steht nur im Nachlauf, nicht in der gespeicherten `export.json` (es gibt keine weiteren betroffenen Cases, auch nicht bei den offenen).

**Prüfung der bereits geladenen offenen Cases (653 in der EU, 2026-12-07):** Alle sind `Support_General`, `Language__c` = English (vom BeNeLux-Flow beim Insert). Es gibt **keine** CaseMilestones, **keine** Entitlements und **keine** EmailMessages zu migrierten Cases. Betreff, Beschreibung, Origin, Type, Priority (Medium/High/Low wie in der Quelle) und Status stimmen mit der Quelle überein, die Priorität wurde vom Milestone-Prozess nicht verändert. Fünf Abweichungen sind Änderungen in der Quell-Org nach dem Laden (4 Cases dort inzwischen geschlossen: 00047600, 00048909, 00048911, 00048913; 00037538 von In Process auf On Hold). Von 839 offenen Cases fehlen noch 186 (nicht geladen, bewusst zuletzt).
**Hinweis Delta:** Die US-Org wird weiter bearbeitet. Für die Cases (und alle anderen Objekte) braucht es vor dem Cut-over einen Delta-Lauf auf Basis `LastModifiedDate`; bei Cases ist zu entscheiden, ob Statusänderungen bereits geladener Cases nachgezogen werden.

## Case: Vorbereitung der offenen Cases (2026-12-07, Simulation, noch nicht geladen)

**Umfang:** Die Quelle hat jetzt 845 offene Cases (heute weiter angewachsen), davon fehlen **196** in der EU (nicht 186). Config: die gespeicherte `130_Case/export.json` mit dem Filter `Id IN (...)` statt `IsClosed = true` (per `run.sh --export`, die gespeicherte Datei bleibt unverändert).
**Simulation (196 Cases):** 196 Inserts, 0 Fehler, 1 fehlender Parent. Status: New 116, In Process 49, On Hold 22, Escalated 9. Priority: Medium 190, High 1, `Show Stopper` 1 (Priority ist in der EU nicht restricted, wird unverändert geschrieben), 2 ohne Wert.
**Vorab-Prüfung gegen die EU-Regeln (eigene Prüfung, weil die Simulation DML-Fehler nicht zeigt):** keine Verstöße bei restricted Picklists, keine Verletzung abhängiger Picklists (`Error_Code__c` bei 24 Cases gesetzt, alle konsistent mit `Service_Case_Reason__c`). Bei 109 der 126 Cases mit Asset passt der Account nicht zum Asset, alle 109 stehen auf der Nulling-Liste (`AssetId` wird leer geladen), 16 behalten ihr Asset.
**Plan:** Pilot mit 20 zufällig gewählten Cases (live), prüfen (Record Type, Betreff, `Language__c`, keine Milestones/Entitlements/Mails, Priorität), danach die restlichen 176. Danach Record-Type-Update auf `Support_General` und Betreff aus der Quelle wiederherstellen, wie bei den geschlossenen Cases. Risiko offener Cases: Entitlement-Zuweisung und Milestone "Kundenvorgang eskalieren" (Priority High, bei "de - premium" interne Mail, 18 aktive Entitlements). Bei den 651 bereits geladenen offenen Cases entstanden keine Milestones, es wird dasselbe erwartet.

**Offene Cases: Pilot und Gesamtlauf (2026-12-07, live per `run.sh --export`):** Pilot 20 von 20, Rest 176 von 176, jeweils 0 Fehler (insgesamt 196 neu angelegt). Pilot-Prüfung: 0 Milestones, 0 E-Mails, 0 Entitlements, Priorität unverändert (Medium), Status/Origin/Type/Beschreibung wie in der Quelle. Danach Record-Type-Update auf `Support_General` (196 von 196) und Betreffs aus der Quelle wiederhergestellt (25 von 25; der BeNeLux-Flow hatte sie gekürzt).
**Endabgleich Case (21:05):** Quelle 42.040, EU mit Trace-ID 42.036, **alle 42.036 `Support_General`**, kein Case der EU fehlt in der Quelle, 0 Entitlements. Fehlend sind 4 Cases, die in der US-Org nach dem Laden **neu angelegt** wurden (`500jm0000023p4tAAA` offen, `500jm0000022huBAAQ`, `500jm0000023oIVAAY`, `500jm0000023Mm5AAE` geschlossen): gehören in den Delta-Lauf. Ein Betreff weicht ab (in der Quelle nachträglich geändert).
**Case ist damit bis auf folgende Punkte abgeschlossen:** restricted Picklists nachladen (Entscheidung ausstehend), Owner-Nachlauf, 3.467 Cases ohne Asset (Liste), fehlende Parents (`Customer_Support_Agent__c` u. a.), Delta-Lauf.

## Case: Owner-Nachlauf (2026-12-07, Bulk-Upsert über `CaseCrossOrgTraceID__c`)

Erzeugt mit `scripts/lead_owner_csv.py --sobject Case --trace-field CaseCrossOrgTraceID__c`. Vorab geprüft: alle 36 Ziel-Owner sind aktiv und haben Lesezugriff auf Case (kein `TRANSFER_REQUIRES_READ`). **Ergebnis:** 42.036 von 42.036 verarbeitet, 0 Fehler (Bulk-Job 750Ty00000uTCC5IAO), alle Owner wie geplant. Zuordnung: 20.547 auf den passenden EU-User, 8.691 (User ohne EU-Gegenstück) und 12.798 (US-Queues) auf den Fallback-User "US Data Migration".

**Fehlende Queues (Entscheidung ausstehend):** Alle 12.798 Cases, die in der US-Org einer Queue gehören, liegen jetzt beim Fallback-User, davon **183 offene Cases**. Liste: [Case_Queues_ohne_EU_Gegenstueck.csv](Case_Queues_ohne_EU_Gegenstueck.csv).
- Ohne EU-Gegenstück: **Customer Support** (9.826 Cases, 2 offen) und **Support Level 2** (1 Case, offen).
- Mit gleichnamiger EU-Queue, die Case besitzen darf (Vorschlag für eine Zuordnung, nicht umgesetzt): Technician (771, offen 30), SunLync Level 1 (731), Advanced Service Queue (727), SunLync Level 2 (426), SunLync Level 3 (161, offen 60), Enhancement Request (145, offen 87), Implementation (9, offen 2), Support Level 1 (1, offen 1). Zusammen 2.971 Cases, davon 183 - 3 = 180 offene (ohne die zwei Queues ohne Gegenstück).
- Nie gesetzt werden die EU-Queues Support DE & RoW und Support BeNeLux.

**Queue-Zuordnung umgesetzt (2026-12-07, Projektverantwortlicher):** Die 8 US-Queues mit gleichnamiger EU-Queue wurden per Bulk-Update (nur `OwnerId`) zugeordnet: 2.971 von 2.971, 0 Fehler, Case-Anzahl unverändert (42.036). Dort liegen jetzt Technician 771, SunLync Level 1 731, Advanced Service Queue 727, SunLync Level 2 426, SunLync Level 3 161, Enhancement Request 145, Implementation 9, Support Level 1 1. **Weiter beim Fallback-User** "US Data Migration": Cases der Queues **Customer Support** (9.826) und **Support Level 2** (1), zusammen 9.827 Cases, davon 3 offen. Entscheidung für diese beiden Queues steht aus.

## Event und Task (150_Event, 140_Task): Läufe vom 2026-12-07

**Event (live, `run.sh`):** 49 von 49 angelegt, 0 Fehler. Alle verglichenen Felder (Betreff, Ort, Start, Ende, Dauer, Beschreibung, Type, IsPrivate, ShowAs) stimmen mit der Quelle überein, Ersteller sind die echten User, Owner ist der Migrationsuser.
**Task, Konfiguration:** Die Ersteller-Fallback-Liste hatte nur 6 User, bei 2.329 Tasks war der Ersteller nicht auflösbar. Erweitert auf 29 User (Case-Liste plus 6 weitere), danach in der Simulation 49.231 Inserts, 0 fehlende Parents. `WhoId`, `WhatId` und `OwnerId` sind nicht in der Query (polymorph): Alle Tasks und Events gehören zunächst dem Migrationsuser und haben keine Verknüpfung zu Account, Contact oder Case (Nachlauf per Bulk-Update, Skript noch zu erstellen).
**Task, Pilot (live, 200 zufällige):** 200 von 200, 0 Abweichungen zur Quelle, keine E-Mails.
**Task, Gesamtlauf (Studio, 21:34):** Insert 49.037 verarbeitet, **3 fehlgeschlagen** (Bulk-Job 750Ty00000uTZbgIAG), beide Update-Durchgänge 49.234 von 49.234. Abgleich mit der Quelle: 49.234 von 49.238 Tasks in der EU, 0 Abweichungen in den geprüften Feldern (Betreff, Fälligkeit, Status, Priority, Beschreibung, Type, Anrufdauer/-typ, Erinnerung, Subtype), Ersteller: 2.328 beim Fallback-User, Owner bei allen der Migrationsuser, keine E-Mails.
**Die 3 fehlgeschlagenen Tasks** (`00TVQ000008hnfM2AQ` "Run open quotes", `00TVQ00000bVagL2AS` "Other", `00TVQ00000w8zpi2AA` "Call"; alle offen, 2024 bis 2026) sind die **einzigen wiederkehrenden Aufgaben** (`IsRecurrence = true`, RecursDaily/RecursWeekly, Enddatum bereits vergangen). Fehler: `DUPLICATE_VALUE` auf `ActivityCrossOrgTraceID__c`. Vermutete Ursache (nicht belegt): Salesforce legt beim Insert einer Serie die Folgeaufgaben an und kopiert das eindeutige Trace-Feld mit. Option: als Einzelaufgaben ohne Wiederholung laden (`IsRecurrence` und Recurrence-Felder leer) oder auslassen. Entscheidung offen.
**Weiter in der Quelle neu:** 1 Task vom 2026-12-07 (`00Tjm000002K6t8EAC`, nach dem Lauf angelegt), gehört in den Delta-Lauf.

## Task und Event: Owner- und Verknüpfungs-Nachlauf (2026-12-07, Bulk-Upsert über `ActivityCrossOrgTraceID__c`)

**Entscheidung:** Die 3 wiederkehrenden Tasks (`00TVQ000008hnfM2AQ`, `00TVQ00000bVagL2AS`, `00TVQ00000w8zpi2AA`, Duplikat-Fehler beim Insert) werden **ausgelassen**.
**Owner:** Erzeugt mit `scripts/lead_owner_csv.py --sobject Task|Event --trace-field ActivityCrossOrgTraceID__c`. Vorab ein Probelauf mit je einem Datensatz je Owner (Task 40, Event 4, alle erfolgreich), weil die Objektrechte-Prüfung für Task und Event nicht aussagekräftig ist (keine eigenen Objektrechte). Ergebnis: Task 49.234 von 49.234, Event 49 von 49, 0 Fehler, alle Owner wie geplant (Task: 46.931 passender EU-User, 2.303 Fallback; Event: 6 und 43).
**Verknüpfungen `WhoId`/`WhatId`:** Neues Skript `scripts/activity_link_csv.py` (liest nur): bildet die US-Ids über die Trace-Felder der migrierten Objekte auf EU-Ids ab (Contact, Lead, Account, Case, Opportunity, Asset, Order, Quote). Pilot mit 200 Tasks (100 mit Case-Bezug): 200 von 200 korrekt, an den 99 betroffenen Cases änderte sich kein Feld (Status, Priority, Owner, `Last_Customer_Email__c`, `Last_JK_Touch__c`, `Waiting_On__c`), keine E-Mails durch den Lauf (zwei E-Mails am EU-eigenen Case 00094259 stammen von einem EU-User).
**Gesamtlauf:** Event 6 von 6. Task Durchgang 1: 44.438 von 47.638, 3.200 Fehler, alle `UNABLE_TO_LOCK_ROW` (mehrere Tasks am selben Parent). Durchgang 2 nur mit den fehlgeschlagenen: 3.200 von 3.200. **Abgleich:** Alle 47.638 erwarteten Verknüpfungen stimmen (0 Abweichungen). Who: Contact 26.595, Lead 4.541. What: Account 17.568, Case 16.547, Opportunity 6.087, Asset 114, Order 58, Quote 13.
**Nicht abbildbar (bleiben ohne Bezug):** 598 Tasks mit Bezug zu ListEmail (Praefix 0XB, nicht migriert), 3 zu Campaign (701), außerdem fehlt das Ziel bei 7 Contacts, 13 Leads (konvertierte Leads), 1 Account, 5 Cases und 4 Opportunities. In der EU haben 1.596 Tasks keine Verknüpfung (Quelle ohne Bezug oder nicht abbildbar).

## Quote-Owner-Nachlauf: zurückgestellt (2026-12-07, vorgemerkt)

**Stand:** Alle 1.513 Quotes hängen an einer Opportunity (0 ohne `OpportunityId`). Owner aktuell: 1.294 Quotes `Salesfive DevOps`, 219 Fallback-User "US Data Migration". Alle 10 Ziel-Owner haben inzwischen Lesezugriff auf Quote. Ein Probelauf (ein Datensatz je Owner) scheitert bei 9 von 10 mit `Can't change quote owner. Enable quotes without parent opportunities.` (FIELD_INTEGRITY_EXCEPTION), unabhängig davon, dass die Quotes an Opportunities hängen. Die Einstellung betrifft nach unserem Kenntnisstand nur die Schreibbarkeit von `OwnerId` am Quote (nicht aus der Salesforce-Dokumentation belegt, aber passend zu den Tests).
**Entscheidung:** Der Nachlauf wird vorgemerkt und jetzt **nicht** ausgeführt. Die Einstellung `enableQuotesWithoutOppEnabled` in der EU Prod wird nicht geändert; der Kundenverantwortliche (Ralf) möchte vor jeder Änderung gefragt werden.
**Zu klären (Projekt/Kunde):** Werden Quote-Owner fachlich gebraucht (Berichte, Listenansichten "Meine Quotes")? Wenn ja: Ralf schaltet `Enable Quotes Without Parent Opportunities` (Setup, Quote Settings) für wenige Minuten ein, wir führen den Bulk-Upsert mit der vorbereiteten CSV aus (`QuoteCrossOrgTraceID__c`, `OwnerId`, 1.513 Zeilen, erzeugt mit `scripts/lead_owner_csv.py --sobject Quote`), prüfen, Ralf schaltet wieder aus, wir prüfen per Metadaten-Abruf `Settings:Quote`. Wenn nein: als bewusste Abweichung zur Quelle stehen lassen.

## Order-Owner-Nachlauf (2026-12-07, Bulk-Upsert über `OrderCrossOrgTraceID__c`)

Erzeugt mit `scripts/lead_owner_csv.py --sobject Order --trace-field OrderCrossOrgTraceID__c`. Vorab geprüft: 38 von 40 Ziel-Owner haben Lesezugriff auf Order. **Zurückgestellt:** Sharon Futhey (1.381) und Phillip Lemons (89), zusammen **1.470 Orders** bleiben beim Migrationsuser, bis die beiden Lesezugriff auf Order erhalten (Liste im Scratchpad `order_owner_noread.csv`, nachträglich neu erzeugbar). Probelauf (ein Datensatz je Owner) 38 von 38.
**Lauf:** Durchgang 1 (146.587): 39.400 erfolgreich, 107.187 `UNABLE_TO_LOCK_ROW` (DLRS-Rollups). Wiederholung der Fehlgeschlagenen unsortiert blieb bei 70.000 Fehlern stecken, **sortiert nach `AccountId`** (Orders desselben Accounts landen im selben Batch) waren nach einem Durchgang 146.397 von 146.587 erledigt, die letzten 190 gingen einzeln durch. **Ergebnis (seitenweise Abfrage, weil die CLI 50.000 Zeilen begrenzt): 146.587 von 146.587 mit dem geplanten Owner, 0 Abweichungen.** Merke: Bei Massen-Updates mit DLRS-Sperren die CSV nach dem Parent sortieren.

## OrderItem 2026 und 2025: negative Mengen (2026-12-07, per `run.sh --export`, Filter `Quantity < 0`)

**Voraussetzung:** `enableNegativeQuantity` = `true` in der EU Prod (per Metadaten-Abruf `Settings:Order` geprüft). Die gespeicherten Configs `116`/`117` bleiben bei `Quantity >= 0`; die Läufe nutzten generierte Export-Dateien mit `Quantity < 0` (Entscheidung: per `--export`, nicht dauerhaft ändern).
**2025:** 1.596 Positionen, geladen **1.350** in einem Durchgang, **246** ohne Produkt/Preiseintrag (Produkte ohne EU-Gegenstück). Abgleich: 0 Abweichungen (Menge, Preis, Termine, Beschreibung, Total Cost, SAP-Felder, Item, Invoice, CreatedDate).
**2026:** 1.195 Positionen in der Quelle, geladen **1.083**, nicht geladen **112**: 100 ohne Produkt/Preiseintrag, 12 weil die Order in der EU fehlt (nach dem Order-Lauf in der US-Org angelegt, Delta). Durchgang 1: 275 Fehler (175 "Missing value for required field(s): Order", 100 Produkt), Durchgang 2: 165, Durchgang 3 und 4: 165 unverändert.
**Auffälligkeit bei 53 Positionen (28 Orders, alle Draft):** SFDMU meldete beim REST-Insert dauerhaft `REQUIRED_FIELD_MISSING: Missing value for required field(s): Order`, obwohl die Order existiert und der Migrationsuser Lese- und Schreibzugriff hat. Ein **direkter Einzel-Insert mit derselben Nutzlast** (inklusive `CreatedDate`, `CreatedById`) ging fehlerfrei durch. Die Ursache im SFDMU-REST-Insert ist nicht geklärt. Die 53 wurden daher per `sf data create record` mit der kompletten SFDMU-Nutzlast angelegt (50 mit allen Feldern und Audit-Feldern, 3 als Test), anschließend ein SFDMU-Durchgang zum Abgleich. **Zwei dieser Positionen** (`802VQ00000dZvmvYAC`, `802VQ00000dZvmwYAC`, zuerst ohne `CreatedDate`/`CreatedById` angelegt) haben `CreatedDate` vom 2026-12-07 statt vom 2026-11-12 und den Migrationsuser als Ersteller (nicht nachträglich änderbar); alle anderen Felder stimmen nach dem Abgleich. **Abgleich 2026:** 0 Abweichungen außer diesen 2 `CreatedDate`.
**Hinweis:** Die DLRS-Rollups überschreiben die Order-Summenfelder weiter, der Order-Lauf am Ende bleibt nötig.

## OrderItem 2025: Gesamtabgleich mit der Quelle (2026-12-07)

Alle Positionen mit `Order.EffectiveDate` 2025 (positive und negative Mengen), seitenweise abgefragt. **Quelle 92.117, EU mit Trace-Id 84.186, kein EU-Datensatz ohne Quelle.** Abgleich der Felder Menge, Preis, Start/Ende, Beschreibung, Total Cost, SAP-Order, Invoice, Item, SAP-Status, Item Category, Billing Type, Produktname und CreatedDate: **0 Abweichungen**. Davon 1.350 mit negativer Menge.
**Nicht geladen: 7.931**, bei allen ist das Produkt in der EU nicht vorhanden (Produkte ohne EU-Gegenstück, offene Produktentscheidung); es gibt keinen anderen Grund. Die Abweichung zur früheren Summe (7.671 + 246 = 7.917) von 14 Positionen kommt von neuen Positionen in der Quelle, die ebenfalls an nicht vorhandenen Produkten hängen. Damit ist 2025 bis auf die Produktentscheidung abgeschlossen.

## Order-Lauf für 2025 und 2026: Summenfelder wiederhergestellt (2026-12-07, per `run.sh --export`)

**Entscheidung:** Der Order-Lauf zur Wiederherstellung der Summenfelder erfolgt **für die Jahre, deren Positionen vollständig geladen sind (2025, 2026)**, nur für Orders aus der Quelle (Zuordnung über die Trace-Id, EU-eigene Orders ohne Trace-Id bleiben unberührt). Der Lauf für 2020 bis 2024 folgt **nach den OrderItem-Läufen 2020 bis 2024**, weil jeder Block die Summenfelder seiner Orders erneut überschreibt.
**Test der bisher ungetesteten Annahme (Pilot, 200 zufällige Orders, live):** Vorher wichen bei allen 200 die vier Summenfelder ab, nach dem Update 0 Abweichungen. Ein Update der Order setzt die DLRS-Summen **nicht** wieder auf 0.
**Lauf (Export mit `EffectiveDate` 2025 bis 2026):** 44.959 Orders aus der Quelle. Insert 119 (Orders, die nach dem ersten Order-Lauf in der US-Org entstanden sind; Delta), Update 44.840, 0 Fehler, zwei weitere Update-Durchgänge 44.959 ohne Fehler.
**Abgleich (2025 und 2026, seitenweise):** Quelle 44.959, EU mit Trace-Id 44.975 (16 EU-Orders mit Trace-Id liegen im Datumsbereich nicht mehr in der Quelle, `EffectiveDate` wurde dort offenbar geändert), 0 fehlende. **`Sales_Order_Amount__c`, `Effective_Total_Cost__c`, `Order_Level_Discount__c`, `Total_of_Discountable_Item__c`, `Total_Cost__c`, `PoNumber`, `EffectiveDate`: 0 Abweichungen.** `TotalAmount` weicht bei 3.372 Orders ab (erwartet: fehlende Positionen wegen Produkten ohne EU-Gegenstück und die 119 neuen Orders ohne Positionen; Ursache nicht einzeln geprüft). `Status` ist erwartungsgemäß überall `Draft`, in der Quelle teils anders (Orders werden nie aktiviert).
**Zu den 119 neuen Orders:** Sie gehören dem Migrationsuser (Owner-Nachlauf nötig) und haben noch keine Positionen (die OrderItem-Läufe für 2025 und 2026 haben sie nicht erfasst). Beim nächsten Delta-Lauf nachziehen.

## OrderItem 2020 bis 2024: Vorbereitung für Läufe in Studio (2026-12-07)

**Entscheidung:** Die Läufe 111 bis 115 werden vom Projektverantwortlichen in Studio gestartet. In den gespeicherten Configs wurde der Filter `AND Quantity >= 0` **entfernt**, damit die negativen Mengen mitgeladen werden (`enableNegativeQuantity` ist in der EU Prod an). `116` und `117` blieben unverändert (die negativen Mengen dort per `--export` geladen).
**Umfang (Quelle):** 2020: 64.737 (negativ 2.495), 2021: 61.880 (2.064), 2022: 78.335 (1.743), 2023: 87.274 (1.571), 2024: 88.045 (1.305), zusammen 380.271.
**Simulation 2024:** 88.045 Inserts, 0 Fehler, **10.197 Positionen mit fehlendem Produkt** (11,6 %, Produkte ohne EU-Gegenstück, kein anderer fehlender Parent). Ladbar daher etwa 77.800. Im Ziel stehen im Datumsbereich 56 EU-eigene Positionen, die nicht berührt werden.
**Hinweise für die Läufe:** Je Block mehrere Läufe wegen `UNABLE_TO_LOCK_ROW` (DLRS), bis "Successful" nicht mehr steigt. Studio zeigt "0 Fehler" auch bei fehlgeschlagenen Inserts (bei Case beobachtet), die Fehler stehen im Bulk-Job. Nach jedem Block Abgleich mit der Quelle. Danach `100_Order` für 2020 bis 2024 (Summenfelder), wie entschieden erst nach den Positionsläufen.

## OrderItem 2022, 2023, 2024: Läufe in Studio (2026-12-07/08) und Abgleich

Läufe aus den Bulk-Jobs rekonstruiert (jeder Studio-Lauf endet mit zwei Update-Jobs gleicher Größe; der Zuwachs passt zu den Insert-Zahlen). Abgleich je Jahr mit der Quelle (Menge, Preis, Start/Ende, Beschreibung, Total Cost, SAP-Order, Invoice, Item, SAP-Status, Item Category, Billing Type, Produktname, CreatedDate, `Product_Invoiced__c`).

| Jahr | Läufe | Quelle | EU | Fehlen | davon Produkt ohne EU-Gegenstück | Abweichungen |
|---|---|---|---|---|---|---|
| 2024 | 3 | 88.045 | 77.848 | 10.197 | 10.197 | 0 |
| 2023 | 3 | 87.274 | 72.644 | 14.630 | 14.630 | 0 |
| 2022 | 2 | 78.335 | 63.701 | 14.634 | 13.688 | 0 |
| 2021 | 0 | 61.880 | 0 | – | – | – |
| 2020 | 0 | 64.737 | 0 | – | – | – |

**2024 und 2023 sind abgeschlossen** (alle Fehlenden haben kein Produkt in der EU). **2022 braucht einen weiteren Lauf:** Im letzten Insert-Job scheiterten 964 Positionen an `UNABLE_TO_LOCK_ROW` (die übrigen 13.670 an fehlendem Produkt); 946 davon sind in der EU noch nicht vorhanden. In den Update-Durchgängen gab es einzelne Fehler (200 bis 1.000 je Job), der Abgleich zeigt aber keine fehlenden oder falschen `Product_Invoiced__c`. Nach 2020 bis 2024 folgt `100_Order` für diese Jahre.

## OrderItem 2022 und 2021: Läufe in Studio (2026-12-08) und Abgleich

**2022:** Ein weiterer Lauf (insgesamt 3): Insert 14.634, davon 946 geladen (die 964 Lock-Fehler aus Lauf 2 sind bis auf diese gelöst), 13.688 ohne Produkt. **EU 64.647 von 78.335** (davon 1.324 negativ), fehlen 13.688, **alle ohne Produkt in der EU**, 0 Abweichungen. In den Update-Durchgängen je 200 Fehler, der Abgleich zeigt keine fehlenden oder falschen `Product_Invoiced__c`. **2022 ist abgeschlossen.**
**2021:** 2 Läufe: Lauf 1 Insert 61.880 (33.520 geladen), Lauf 2 Insert 28.360 (18.813 geladen, 9.547 gescheitert). **EU 52.333 von 61.880** (davon 1.157 negativ), fehlen 9.547, **alle ohne Produkt in der EU**, 0 Abweichungen. **2021 ist abgeschlossen.**
**Offen:** 2020 (64.737 Positionen, 2.495 negativ). Danach `100_Order` für 2020 bis 2024.

## OrderItem 2020: Läufe in Studio (2026-12-08) und Abgleich; Gesamtstand OrderItem

**2020:** 2 Läufe: Lauf 1 Insert 64.737 (25.598 geladen), Lauf 2 Insert 39.139 (6.335 geladen, 32.804 gescheitert). **EU 31.933 von 64.737** (davon 1.371 negativ), fehlen 32.804 (50,7 %), **alle ohne Produkt in der EU** (450 verschiedene Produkte), kein anderer Grund, 0 Abweichungen bei allen verglichenen Feldern und bei `Product_Invoiced__c`. Ein dritter Lauf lädt nichts mehr nach. **2020 ist abgeschlossen** (bis auf die Produktentscheidung).
**Gesamtstand OrderItem 2020 bis 2026:** Alle Blöcke sind gelaufen. Nicht geladen sind rund **92.600 Positionen**, alle weil das Produkt in der EU fehlt (Produkte ohne EU-Gegenstück, Produktentscheidung offen), außer 12 Positionen 2026 ohne EU-Order (Delta). Je Jahr: 2020 32.804, 2021 9.547, 2022 13.688, 2023 14.630, 2024 10.197, 2025 7.931, 2026 etwa 3.800. Je höher die Zahl der Produktzuordnungen, desto mehr davon lässt sich mit einem weiteren Lauf nachladen (die Läufe laden nur die fehlenden).
**Offen:** `100_Order` für 2020 bis 2024 (Summenfelder), wie entschieden jetzt nach den Positionsläufen.

## Order-Lauf für 2020 bis 2024: Summenfelder wiederhergestellt (2026-12-08, per `run.sh --export`)

Export mit `EffectiveDate` 2020-01-01 bis 2024-12-31, nur Orders aus der Quelle (Zuordnung über die Trace-Id). **103.201 Orders, nur Updates (0 Inserts), 0 Fehler**, zwei weitere Update-Durchgänge ebenfalls 103.201 ohne Fehler.
**Abgleich (seitenweise):** Quelle 103.201, EU mit Trace-Id 103.201, 0 fehlende. **`Sales_Order_Amount__c`, `Effective_Total_Cost__c`, `Order_Level_Discount__c`, `Total_of_Discountable_Item__c`, `Total_Cost__c`, `PoNumber` und `EffectiveDate`: 0 Abweichungen.** `TotalAmount` weicht bei 13.175 Orders ab (12,8 %); das Standard-Rollup rechnet aus den vorhandenen Positionen, und für rund 92.600 Positionen fehlt das Produkt in der EU (erwartet, Ursache nicht je Order geprüft).
**Order insgesamt:** Die Summenfelder sind für alle Jahre 2020 bis 2026 wiederhergestellt. Das Ergebnis bleibt bestehen, solange keine weiteren Positionen geladen werden (insbesondere nach der Produktentscheidung: Wenn die fehlenden Produkte angelegt und die Positionen nachgeladen werden, muss `100_Order` für die betroffenen Jahre noch einmal laufen).

## Temporär aktivierte Preiseinträge: Rückbau (2026-12-08)

Die 142 für die Läufe (OLI, QLI, OrderItem) temporär aktivierten Preiseinträge wurden wieder **deaktiviert** (Bulk-Update `IsActive = false`, 142 von 142 erfolgreich, 0 Fehler). Vorab geprüft: alle 142 waren laut [Preiseintraege_temporaer_aktivieren_EU_Prod.csv](Preiseintraege_temporaer_aktivieren_EU_Prod.csv) vor unserer Änderung inaktiv (103 nicht-Standard, 36 Standard der 81 neuen Produkte, 3 SAP-Standard mit gesetzter Trace-Id) und waren aktuell alle aktiv. Nachgeprüft: danach alle 142 inaktiv. Die Spalte `Deaktiviert_am` der CSV ist gefüllt. Die übrigen 1.148 Einträge der Liste wurden nie aktiviert (692 SAP-Bestand, 456 Produkt fehlt). Das Pricebook "Special [NASH-2024] Equip. Price Book" war bereits am 2026-12-07 wieder deaktiviert.
**Folge:** Falls später Positionen für neue Produkte nachgeladen werden (Produktentscheidung), müssen die zugehörigen Preiseinträge dafür erneut aktiviert werden, soweit der Lauf sie braucht (OrderItem braucht keine aktiven Preiseinträge, OLI und QLI schon).
