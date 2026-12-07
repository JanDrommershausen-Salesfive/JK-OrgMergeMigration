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
