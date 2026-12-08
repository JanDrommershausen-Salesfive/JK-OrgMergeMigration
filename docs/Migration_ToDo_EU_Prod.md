# Migration To-Do: US → JK EU Prod

Stand: 2026-12-08. Ziel `JK EU Prod`, Quelle `us-prod`. Befunde und Details zu den einzelnen Objekten stehen in
[Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md](Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md).
(Nicht zu verwechseln mit dem Studio-Feature in [Feature_Migration_ToDo.md](Feature_Migration_ToDo.md).)

Legende: ✅ erledigt · 🟡 teilweise · ➡ **hier sind wir** · ⬜ offen · ⛔ blockiert · ➖ nicht im Auftrag

"EU mit Trace" zählt die Datensätze in der EU Prod, die über das Cross-Org-Trace-Feld aus der Migration stammen.

## Reihenfolge und Stand

| # | Ordner | Objekt | Quelle | EU mit Trace | Status | Voraussetzung / Hinweis |
|---|---|---|---|---|---|---|
| 1 | 010_Account | Account | 19.017 | 19.017 | ✅ | von Elnazar angelegt. Offen: Owner der 1.157 Accounts fehlender US-User prüfen (Config hat keinen Fallback-Transform) |
| 2 | 015_Lead | Lead | 4.471 | 3.397 | 🟡 | Owner gesetzt, `Industry` bereinigt. Offen: 1.073 konvertierte Leads, Dubletten (siehe unten) |
| 3 | 020_Contact | Contact | 11.260 | 11.260 | ✅ | von Elnazar angelegt |
| 4 | 030_Product2 | Product2 | 6.284 | 4.070 (zugeordnet) | 🟡 | **030 nicht laufen lassen** (würde SAP-Stammdaten überschreiben, Validierung blockiert). 4.070 US-Produkte sind über die Trace-ID auf bestehende EU-USD-Produkte gemappt. 2.213 US-Produkte sind nicht zugeordnet, Entscheidung offen (siehe unten) |
| 5 | 040_Pricebook2 | Pricebook2 | 24 | 24 (+ Standard) | ✅ | Live-Lauf 2026-12-06, 24 Pricebooks angelegt, 0 Fehler. Das EU-Standard-Pricebook trägt die US-Trace-ID. NASH-Pricebook wieder deaktiviert |
| 6 | 050_PricebookEntry | PricebookEntry | 27.453 | 24.854 (Stand 2026-12-08) | 🟡 | zwei Läufe, 0 Fehler außer **2.599 Einträge ohne Produkt** (1.592 Produkte, Produktentscheidung). Standard-Einträge per Trace-ID zugeordnet (2.880) und aus dem Upsert herausgenommen. Nach Produktentscheidung erneut laufen lassen |
| 7 | 060_Opportunity | Opportunity | 8.282 | 8.282 | ✅ | 3 Läufe, abgeschlossen. `SyncedQuoteId` bei 705 von 926, die übrigen 221 bewusst ohne Verknüpfung (40 inaktive Produkte, Aktivierung nicht anfragbar). Positionen, Beträge und Quote-Summen unverändert. NASH-Pricebook wieder deaktiviert |
| 8 | 070_OpportunityLineItem | OpportunityLineItem | 3.137 | 3.137 | ✅ | 3 Läufe, vollständig. Beträge der Opportunities und Positionsfelder stimmen mit der Quelle überein. Die 108 dafür aktivierten Pricebook-Einträge am Ende wieder deaktivieren |
| 9 | 080_Quote | Quote | 1.513 | 1.513 | 🟡 | 3 Läufe, vollständig und geprüft. Owner-Nachlauf: 219 gesetzt (Fallback), **1.294 offen, vorgemerkt (zurückgestellt, Entscheidung zu Quote-Ownern offen)** (die 9 Sales-User haben keinen Quote-Lesezugriff, `TRANSFER_REQUIRES_READ`) |
| 10 | 090_QuoteLineItem | QuoteLineItem | 3.450 | 3.450 | ✅ | Ein Lauf, 0 Fehler. Felder je Position und Quote-Summen stimmen mit der Quelle überein |
| 11 | 100_Order | Order | 148.057 | 148.176 (148.057 + 119 neue) | ✅ | Live-Lauf 2026-12-07 ohne Insert-Fehler, alle Felder verglichen (0 Abweichungen). Owner-Nachlauf erledigt (146.587, 1.470 Orders zurückgestellt: Leserecht Sharon Futhey und Phillip Lemons). Früher: **Owner-Nachlauf erst nach Zuweisung der Permission Sets** (Entscheidung 2026-12-07, siehe Querschnitt). Orders nie aktivieren (SAP-Versand beim Statuswechsel) |
| 12 | 111–117_OrderItem_2020–2026 | OrderItem | 550.648 (gesamt) | 458.141 | ✅ | **Alle Blöcke 2020 bis 2026 gelaufen und mit der Quelle abgeglichen** (0 Abweichungen, negative Mengen inklusive). Nicht geladen: rund 92.600 Positionen, alle ohne Produkt in der EU (Produktentscheidung), 12 ohne Order (Delta). `100_Order` für 2020 bis 2026 gelaufen, Summenfelder stimmen (0 Abweichungen). Nach dem Nachladen der Positionen mit neuen Produkten `100_Order` erneut |
| 13 | 120_Asset | Asset | 45.331 | 45.331 | 🟡 | 2 Läufe, alle 45.331 angelegt, Felder und Namen geprüft. **Nicht wiederholen:** Update-Durchgänge scheitern am Future-Limit des `SC_AssetTrigger`, bei kleinen Chunks würden sie `CHANGEDATA` ans produktive SAP senden (geprüft: bisher kein Aufruf von uns). Offen: 10.617 Assets ohne Produkt (nur per Update mit SAP-Integration-User oder Löschen und Neuanlegen), Adressen bei 975 durch den Insert-Trigger ersetzt |
| 14 | 130_Case | Case | 42.040 | 42.036 | 🟡 | Alle Cases geladen (geschlossene und offene), alle `Support_General`, Betreffs wiederhergestellt. 4 neue US-Cases für den Delta-Lauf. **Owner-Nachlauf erledigt (42.036, 0 Fehler; 8 Queues zugeordnet (2.971), 9.827 Cases der Queues Customer Support und Support Level 2 beim Fallback-User). **Offen:** Queue-Entscheidung für diese beiden, restricted Picklists nachladen, 3.467 Cases ohne Asset (Liste), fehlende Parents. Details im Ergebnisdokument |
| 15 | 140_Task | Task | 49.238 | 49.234 | ✅ | Lauf, Owner- und Verknüpfungs-Nachlauf abgeschlossen und geprüft (0 Abweichungen). 3 wiederkehrende Tasks bewusst ausgelassen, 1 neuer Task und 601 nicht abbildbare Bezüge (ListEmail, Campaign) siehe Ergebnisdokument |
| 16 | 150_Event | Event | 49 | 49 | ✅ | 49 von 49 geladen, Owner und Verknüpfungen gesetzt, 0 Abweichungen |
| 17 | 160_ContentVersion | ContentVersion | 1.117 | – | ➖ | nicht im Arbeitsauftrag |

## Nachläufe und querschnittliche Punkte (nicht vergessen)

- [ ] **Am Ende `100_Order` erneut laufen lassen** (nach allen OrderItem-Blöcken): Das Laden der Positionen setzt vier Summenfelder der Order auf 0 (`Sales_Order_Amount__c`, `Effective_Total_Cost__c`, `Order_Level_Discount__c`, `Total_of_Discountable_Item__c`, bei 18.930 der 2026-Orders). Das Order-Update stellt die Quellwerte wieder her. Danach erneut gegen die Quelle vergleichen.

- [ ] **Owner-Nachläufe nach Zuweisung der Permission Sets:** Order (148.057, 55 % der neuen Owner ohne Order-Lesezugriff, Stand 2026-12-07) und Quote (1.294 offen, Owner ohne Quote-Lesezugriff). Quote braucht dafür zusätzlich `enableQuotesWithoutOppEnabled` kurz aktiv. Vor dem Lauf Lesezugriff je Owner prüfen und die CSVs neu erzeugen.

- [x] **NASH-Pricebook** war kurz aktiv (Grund: 060 `SyncedQuoteId`) und wurde am 2026-12-07 wieder deaktiviert: [Pricebooks_temporaer_aktivieren_EU_Prod.csv](Pricebooks_temporaer_aktivieren_EU_Prod.csv).
- [x] **221 Opportunities ohne `SyncedQuoteId`** (40 inaktive Produkte, `B2B_Active`): Die Aktivierung wird nicht angefragt (Entscheidung 2026-12-07), die Opportunities bleiben bewusst ohne Verknüpfung. Quotes und Positionen sind vollständig migriert.
- [x] **Temporär aktivierte Pricebook-Einträge am Ende wieder deaktivieren:** Liste und Stand in [Preiseintraege_temporaer_aktivieren_EU_Prod.csv](Preiseintraege_temporaer_aktivieren_EU_Prod.csv) (1.290 Einträge, `Aktiviert_am`/`Deaktiviert_am` pflegen). Aktuell 116 aktiviert (OLI inklusive 3 SAP-Standard-Einträge, QLI 8). Vor 090 (QLI, 99 Einträge) und 100/11x (OrderItem, 1.187) jeweils aktivieren. Vorsicht: Ein erneuter 050-Lauf setzt `IsActive` zurück. **Erledigt am 2026-12-08: alle 142 deaktiviert (142 von 142, nachgeprüft), `Deaktiviert_am` in der CSV gepflegt.**
- [x] **3 SAP-Standard-Einträge** aktiviert (in der CSV vermerkt, am Ende deaktivieren). [x] Dritter 070-Lauf für die 5 Positionen erledigt. Am 2026-12-08 wieder deaktiviert.
- [x] **Währung:** Lauf-User `salesfive.devops@jk-group.net` steht auf USD (war EUR). Die 3.397 migrierten Leads wurden von EUR auf USD korrigiert. Nach jedem Lauf je Objekt die Währung nachzählen.
- [ ] **Am Ende: Standardwährung des Lauf-Users wieder auf EUR zurückstellen.**
- [x] **Standard-Pricebook:** Trace-ID `01sDn000005iM1XIAU` auf dem EU-Standard-Pricebook `01s7Q00000JZzeHQAT` gesetzt (wie in FullCopy).
- [x] **Produkt-Zuordnung (4.070):** Trace-IDs auf bestehenden EU-USD-Produkten geschrieben (Pilot 200, Rest 3.870 in einem Bulk-Job), Snapshot-Vergleich unauffällig.
- [x] **81 USD-Produkte für OLI/QLI angelegt** (Test 3, dann 78; 81 von 81, 0 Fehler). Standard-Pricebook-Einträge dieser Produkte tragen die Trace-ID der US-Einträge (81 von 81).
- [ ] **Weitere nicht zugeordnete Produkte** (2.213 gesamt, davon 81 erledigt) werden von OrderItem gebraucht (rund 1.626 betroffene Produkte) und von PricebookEntry (3.402 Zeilen). Entscheidung: neu anlegen, auf EUR-Variante mappen oder Zeilen weglassen.
- [ ] **SAP-Pricebook-Einträge mit Preis 1:** 81 automatisch erzeugte Einträge bleiben stehen, Klärung mit dem Kunden offen (behalten, löschen oder mit echtem Preis befüllen). Wirkt bei jedem weiteren neu angelegten Produkt (Product2-Automatisierung). Siehe `technical-documentation/Product2/`.
- [x] **`050_PricebookEntry` mit den 81 neuen Produkten:** Die vorbefüllten Standard-Einträge wurden aktualisiert (81 von 81, 0 Fehler), keine Duplikate.
- [x] **Standard-Einträge der EU (2.799)** per Trace-ID zugeordnet, Preise unverändert (2.730 weichen von den US-Preisen ab, bewusst nicht überschrieben). 050 schreibt keine Standard-Einträge mehr.
- [ ] **Neue Produkte später:** Der automatisch erzeugte Standard-Eintrag braucht vor 050 die Trace-ID des US-Eintrags, und 050 schreibt Standard-Einträge nicht mehr: Preis (bisher 1) manuell oder per Einzelschritt setzen.

- [ ] **060_Opportunity, zweiter Lauf nach 080_Quote:** `SyncedQuoteId` bei 926 Opportunities. Im ersten Lauf gibt es die Quotes noch nicht, die Verknüpfung bleibt leer.
- [ ] **Standard-Pricebook:** 36 Opportunities nutzen das US-Standard-Pricebook. Das EU-Standard-Pricebook hat keine Trace-ID, diese Opps würden ohne Pricebook ankommen. Entscheidung: Trace-ID auf dem EU-Standard-Pricebook setzen (Admin) oder so lassen.
- [ ] **Lead, konvertierte Leads (1.073):** weglassen (`WHERE IsConverted = false`) oder gesondert anlegen. Entscheidung offen.
- [ ] **Lead, Mapping `Industry` `Others → leer`** dauerhaft lösen (Transform), sonst schreibt ein weiterer Lauf `Others` wieder.
- [ ] **Lead, `Salutation`:** `Dr.` (5) und `Mrs.` (2) gibt es im Ziel nicht, die Werte wurden angelegt. So lassen oder mappen.
- [ ] **Task und Event:** `ActivityCrossOrgTraceID__c` auf beiden Objekten anlegen (Text 18, External ID, Unique) und ins Permission Set aufnehmen.
- [ ] **Fehlende historische User:** 55 von 120 US-Usern haben in der EU kein `old_US_SF_ID__c`. Der Fallback-Transform ist nur bei Lead, Contact, Case, Task, Event und Opportunity eingebaut. Account, Order, Quote und Asset haben keinen. Entscheiden, wie das geschlossen wird.
- [ ] **Dubletten gegenüber vorhandenen EU-Daten:** Leads (10.359 im Ziel) und Opportunities (259 im Ziel) werden nicht geprüft.
- [ ] **Opportunity, `LeadSource`:** kein ValueMapping, bewusst nicht übernommen (siehe Ergebnisse). Werte kommen unverändert an.
- [ ] **Quote-Owner-Nachlauf: 1.294 offen.** Einstellung `enableQuotesWithoutOppEnabled` wurde am 2026-12-07 für 38 Sekunden aktiviert und wieder deaktiviert (Audit Trail). 219 Quotes (Fallback-Owner) sind gesetzt. Die 9 Sales-User (`JK Sales User`) brauchen Lesezugriff auf Quote, sonst `TRANSFER_REQUIRES_READ`. Entscheidung offen: Quote-Lesen vorübergehend vergeben (und Einstellung nochmals kurz an), oder die Quotes beim Lauf-User lassen.
- [ ] **Lead-Owner-Nachlauf** gilt bei jedem erneuten Lead-Lauf: `scripts/lead_owner_csv.py`, dann `sf data upsert bulk`.
- [ ] **Am Ende:** Abgleich Quelle gegen Ziel je Objekt (Anzahl, Stichproben), offene Fehler aus den Läufen, Aufräumen der Testdaten.

## Historie der Läufe

Aus dem Lauf-Archiv (`runs/`, 106 Läufe) und den Befunden dieser Arbeit.

| Zeitraum | Ziel | Läufe | Inhalt |
|---|---|---|---|
| 2026-10-02 bis 2026-10-05 | CDEV5 | 4 live, 4 Simulation | erste Tests. Fast alle Inserts scheitern an `owner cannot be blank` (User-Mapping fehlt) |
| 2026-10-23 bis 2026-11-06 | cdev5 | 15 live, 14 Simulation | Config-Aufbau, u. a. 030 Product2 (5.233 angelegt), 050 PricebookEntry |
| 2026-11-04 bis 2026-11-26 | FullCopy | 61 live, 6 Simulation | Vollständiger Probelauf aller Objekte, Fehlerauswertung (siehe `Uebergabe_Import_Fehlerzusammenfassung.md`) |
| vor 2026-12-06 | JK EU Prod | – | Account (19.017) und Contact (11.260) von Elnazar angelegt |
| 2026-12-06 | JK EU Prod | 1 live, 1 Simulation | Lead: 3.397 von 4.470 angelegt (1.073 konvertierte Leads fehlgeschlagen), Owner-Nachlauf 3.397 von 3.397, `Industry`-Bereinigung bei 63 Leads |
| 2026-12-06 | JK EU Prod | Datenpflege (kein SFDMU-Lauf) | Lead-Währung auf USD (3.397), Lead-Owner-Nachlauf, `Industry`-Bereinigung (63), Standard-Pricebook-Trace-ID, Produkt-Trace-IDs (4.070) |
| 2026-12-06 | JK EU Prod | 1 live | `040_Pricebook2`: 24 Pricebooks angelegt, 0 Fehler |
| 2026-12-07 | JK EU Prod | 2 live | `050_PricebookEntry`: Lauf 1 19.461 angelegt (7.911 Fehler: 2.599 Produkt fehlt, 2.799 Duplikate Standard, 2.513 Sperrkonflikte), Trace-IDs auf 2.799 EU-Standard-Einträge, Lauf 2 nur nicht-Standard (1.675 nachgelegt, 1.007 Produkt fehlt) |
| 2026-12-07 | JK EU Prod | 1 live (Studio) | `060_Opportunity`: 8.282 angelegt, 0 Fehler, 926 `SyncedQuoteId` offen |
| 2026-12-07 | JK EU Prod | 2 live (eingeschränkte Query) | `030_Product2`: 81 USD-Produkte angelegt (Test mit 3, dann 78), Standard-PBE-Trace-IDs (81) |
| 2026-12-06 | JK EU Prod | Simulation (nicht im Archiv-Zähler) | Opportunity: 8.282 Datensätze, alle Owner aufgelöst, 2.405 Missing-Parent-Zeilen (Pricebook 1.479 Opps, `SyncedQuoteId` 926 Opps) |
