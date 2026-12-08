# Product2 – Automatisierung in JK EU Prod: Auswertung für die SFDMU-Migration

Stand: 2026-12-06. Org: sf-Alias "JK EU Prod" (Produktivorg, nur lesend untersucht, nichts geändert/deployt). Ausführender User: `salesfive.devops@jk-group.net`.
Rohdaten: `retrieve/force-app/main/default/…` (Trigger, Klassen, Flows, Validierungsregeln); aktive Versionen dreier Flows als JSON unter `retrieve/active-versions/`.

## 1. Zusammenfassung

- **Szenario A (nur ProductCrossOrgTraceID__c updaten): unkritisch.** Keine Validierungsregel greift, keine Kind-Datensätze werden angelegt/gelöscht; nur ein wirkungsloser Selbst-Update durch `B2B_Product_Filter_flow` pro Datensatz und ggf. Folge-Updates an Ersatzprodukten (Substitution). Empfohlen: Serial-Modus, Pilotlauf.
- **Szenario B (Insert neuer Product2 mit den 11 Feldern): kritisch, aber nicht blockiert.** Pro Produkt werden PricebookEntries (Standard + "SAP Pricebook", UnitPrice 1) angelegt, die fünf Kategorie-Felder auf `OO` gesetzt und wahrscheinlich Produkt-Kategorie-Zuordnungen im Katalog "Consumables Shop DE Catalog" erzeugt (SalesOrg/Channel = null).
- **Szenario C (Update aller 11 Felder, wie SFDMU-Upsert): blockiert bzw. unzulässig.** Weicht `Name` oder `IsActive` ab, schlägt die Validierung fehl (User ist weder "System Administrator" noch hat er `SAP_Integration`). Selbst bei Erfolg würden SAP-Stammdaten (ProductCode, SKU, Family, ExternalId …) überschrieben.
- Kein Bypass-Mechanismus für den User vorhanden (nur `TriggerHandler.bypass()` per Apex-Code; die Custom Permission `Bypass_Validation_Rule` wird von den Product2-Regeln nicht ausgewertet).
- Keine Duplicate Rules, keine Workflow-Regeln, keine Platform-Event-/CDC-Abos auf Product2 gefunden.

## 2. Inventar

| Komponente | Typ | Aktiv | Kontext / Trigger | Entry-Kriterium |
|---|---|---|---|---|
| ProductTrigger | ApexTrigger (→ ProductTriggerHandler) | Ja | before/after insert, before/after update | keines (Handler prüft intern) |
| B2B_Active | Validierungsregel | Ja | Insert/Update | `ISCHANGED(IsActive)` und User weder Profil "System Administrator"/"Systemadministrator" noch Permission `SAP_Integration` |
| B2B_ProductName | Validierungsregel | Ja | Insert/Update | `ISCHANGED(Name)` und gleiche Ausnahme wie oben |
| Product_Assign_Display_Values | Flow, Before-Save, Create+Update | Ja (v aktiv = neueste) | Create/Update | ODER-Logik: `Id EqualTo (kein Wert)`, Name/B2B_WebShopName__c/Description/B2B_WebShopDescription__c `IsChanged` |
| B2B_Product_Filter_flow | Flow, After-Save, Create+Update | Ja | Create/Update | keines (läuft immer) |
| B2B_Products | Flow, After-Save, Create+Update | Ja | Create/Update | `B2B_WebShopDescription__c IsChanged` |
| B2B_Product_AI_AU_UsStore_CreateEntitlementProducts | Flow, After-Save, Create+Update | Ja | Create/Update | Formel: `(ISNEW() oder ISCHANGED(B2B_CustomerGroup__c) oder ISCHANGED(B2B_Measured_and_weighed__c))` UND SalesOrg__c ∈ {0500, 0067} UND DistributionChannel__c = 01 |
| B2B_Product_AI_SparepartStore_CreateEntitlementProducts | Flow, After-Save, nur Create, Async-Pfad (AsyncAfterCommit) | Ja | Create | `SalesOrg__c = 0067` UND `DistributionChannel__c = 01` |
| Product_AU_new_Price_Book_Entry | Flow, After-Save, nur Update | Ja (v2) | Update | `ParentProduct__c` nicht leer UND `IsActive = true` UND `IsActive IsChanged` UND `Sales_Area__c` nicht leer |
| Product_Level2Product | Flow, After-Save, nur Update, Async-Pfad | Ja (v3, aktiv) | Update | (eines der 20 Lampen-/Kategorie-/Kundengruppen-Felder `IsChanged`) UND `ParentProduct__c` leer |
| Product_Level_2_on_Insert_Lamp_Info_Retrieval | Flow, After-Save, nur Create | Ja (v4, aktiv) | Create | `ParentProduct__c` nicht leer |
| Product_Remove_product_quantity_rule_by_integration | Flow, After-Save, nur Update | Ja | Update | Startbedingung keine; erste Entscheidung: `$Permission.SAP_Integration = true` |
| Clone_product_with_all_field_Subflow | Subflow (von Product_Level2Product) | Ja (v4) | Aufruf | – |
| ProductTriggerHandler / TriggerHandler | Apex (without sharing) | – | Dispatcher | – |
| B2B_ProductCategoryAssignmentService | Apex | – | before/after insert und update | `shouldRun`: Insert immer; Update nur wenn eines von 5 Kategorie-Feldern abweicht |
| ProductService.assignToPriceBooks | Apex | – | after insert | immer |
| B2B_ProductSubstitutionService.updateSubstitutedProducts | Apex | – | after update | Datensätze mit `SAP_SubstituteProduct__c` ≠ null (nicht nur geänderte) |
| Product_FallbackImageController.handleShopFlagTransition | Apex (without sharing) | – | after insert/update | `Is_Sent_On_The_Shop__c` false→true (bzw. true bei Insert) |
| B2B_RemoveHtmlMarkup, MultiSelectUtils | Invocable Apex | – | aus Flows | – |

Ausgeschlossen/Negativbefunde (per Tooling-/REST-Abfrage):
- ApexTrigger auf Product2: nur `ProductTrigger`. Kein Trigger auf `Product2ChangeEvent`.
- Validierungsregeln auf Product2: nur die zwei genannten (beide aktiv).
- WorkflowRule auf Product2: 0 Treffer. DuplicateRule: nur Contact/Lead/Account (keine auf Product2/PricebookEntry).
- PlatformEventChannelMember: keine Product2-Einträge. PlatformEventChannel: keine.
- Aktive Record-Triggered-Flows auf Product2 laut `FlowDefinitionView`: genau die 9 oben genannten.
- Trigger auf PricebookEntry: keiner gefunden. Auf `ProductCategoryProduct`, `ProductMedia`, `CommerceEntitlementProduct` existiert je ein Trigger (siehe Abschnitt 4).

Hinweis zu Flow-Versionen: Für `Product_Level2Product` (abgeholt: v4 Draft), `Product_Level_2_on_Insert_Lamp_Info_Retrieval` (abgeholt: v5 Draft) und `Clone_product_with_all_field_Subflow` (abgeholt: neueste, nicht aktiv) entspricht die per `sf project retrieve` gelieferte XML **nicht** der aktiven Version. Die Auswertung stützt sich für diese drei auf die aktiven Versionen (v3 / v4 / v4), abgelegt unter `retrieve/active-versions/*.active.json`. Die übrigen sieben Flows: aktive Version = neueste Version (laut `FlowDefinition`; bei `Product_AU_new_Price_Book_Entry` ist v2 aktiv und neueste).

## 3. Detailauswertung je Komponente

### 3.1 ProductTrigger / ProductTriggerHandler
`trigger ProductTrigger on Product2 (before insert, after insert, before update, after update)` ruft `new ProductTriggerHandler().run()`. Der Handler leitet an vier Services weiter:
- beforeInsert: `assignDefaultCategoryIfNeeded(records)`
- afterInsert: `ProductService.assignToPriceBooks`, `manageCategoryAssignments`, `handleShopFlagTransition(…, null, true)`
- beforeUpdate: `assignDefaultCategoryIfNeeded(records, oldMap)`
- afterUpdate: `updateSubstitutedProducts`, `manageCategoryAssignments(…, oldMap)`, `handleShopFlagTransition(…, oldMap, false)`

`TriggerHandler` bietet nur `TriggerHandler.bypass('ProductTriggerHandler')` als statische Methode (nur innerhalb derselben Apex-Transaktion wirksam). Es gibt keine Custom-Setting-/Custom-Permission-Prüfung. Ein Grep über alle abgeholten Klassen nach `bypass|getInstance|FeatureManagement|checkPermission|IsIntegration` fand außerhalb von `TriggerHandler` nichts. Ein Bypass von außen (Bulk API/SFDMU) ist daher **nicht möglich**.

### 3.2 B2B_ProductCategoryAssignmentService
- `shouldRun`: Insert (oldMap leer) → immer `true`. Update → nur wenn bei **irgendeinem** Datensatz des Chunks einer der Felder `B2B_Sparepart_Product_Category__c`, `…_US__c`, `B2B_Accessories_Product_Category__c`, `B2B_Marketing_Materials_Product_Category__c`, `B2B_Lamp_Brand__c` abweicht.
- beforeInsert/-Update (`assignDefaultCategoryIfNeeded`): für alle nicht-Shipping-Produkte (`IsShippingProduct__c` false) werden alle fünf Felder neu geschrieben; fehlt ein aktiver Wert, wird `OO` ergänzt (`DEFAULT_CATEGORY = 'OO'`).
- afterInsert/-Update (`manageCategoryAssignments`): Katalog wird über `SalesOrg__c + '-' + DistributionChannel__c` aus `ProductCatalog` bestimmt; zugehörige `ProductCategory` (Feld `B2B_Field_Name__c`) → es werden `ProductCategoryProduct`-Datensätze eingefügt/gelöscht (DML insert/delete).
- Bei Insert ohne SalesOrg__c/DistributionChannel__c ergibt sich der Schlüssel `null-null`. In der Org existiert der Katalog "Consumables Shop DE Catalog" (`0ZSTy0000001ENVOA2`) mit SalesOrg__c = null und DistributionChannel__c = null. Die Abfrage `WHERE SalesOrg__c IN :salesOrgs AND DistributionChannel__c IN :distributionChannels` mit einem Set, das `null` enthält, trifft Datensätze mit leerem Wert. **Annahme:** Katalog wird daher gefunden, und sofern dort ProductCategory-Datensätze mit `B2B_ProductCategory__c = 'OO'` existieren (nicht geprüft), werden `ProductCategoryProduct`-Zeilen (Kategorie "Unassigned") angelegt.
- Der Trigger `ProductCategoryProductTrigger` (after insert/update/delete/undelete) stellt pro Trigger-Aufruf einen Queueable `EvaluateAndMarkProductsJob` ein; dieser setzt `Is_Sent_On_The_Shop__c` nur für SalesOrg 0321 (mit Kategorie+Entitlement), 0067 und 0500. Bei SalesOrg = null ergibt sich `false` = Defaultwert, also kein Update. Der Queueable-Quelltext wurde nicht abgeholt (Klassenname `EvaluateAndMarkProductsJob` nur aus dem Trigger bekannt), die Logik oben stammt aus `Product_FallbackImageController.evaluateAndMarkProducts`; **Annahme:** der Job ruft diese Methode auf.

### 3.3 ProductService.assignToPriceBooks (after insert)
Liest alle aktiven Pricebook2 mit `IsStandard = true` oder `Name = 'SAP Pricebook'` und legt für jedes neue Produkt und jedes dieser Pricebooks einen `PricebookEntry` an (`UnitPrice = 1`, `IsActive = true`, **ohne** CurrencyIsoCode). Org-Befund: "Standard Price Book" (`01s7Q00000JZzeHQAT`) und "SAP Pricebook" (`01sJz000000fbMzIAI`), beide aktiv. Bei 200 Produkten sind das 400 PricebookEntry-Zeilen in einem DML (innerhalb des 10.000er-Limits). Währung der Einträge: **Annahme** USD (Default der User-Währung; `DefaultCurrencyIsoCode` des Users = USD, `CurrencyIsoCode` des Users = EUR – siehe offene Fragen). Fehler beim `insert` (z. B. fehlender Standardpreis in der Währung) werden nicht abgefangen und lassen den Insert des Produkts scheitern. Die SOQL hat kein `ORDER BY`; ob Standard vor "SAP Pricebook" eingefügt wird, ist im Code nicht sichergestellt (Annahme: im Alltag funktioniert es, da SAP-Anlagen denselben Weg nehmen).
Ein Trigger/Flow auf PricebookEntry wurde nicht gefunden.

### 3.4 B2B_ProductSubstitutionService.updateSubstitutedProducts (after update)
Für **alle** Datensätze des Chunks mit `SAP_SubstituteProduct__c ≠ null` (unabhängig davon, ob sich das Feld geändert hat) wird das Ersatzprodukt geladen und dessen `B2B_SubstitutedProducts__c` (Komma-Liste von ProductCodes) neu berechnet; nur wenn der String abweicht, wird das Ersatzprodukt per `update` geschrieben. Folgen: zusätzliche Updates auf anderen Product2 (löst deren Trigger/Flows erneut aus), potenzielles Row-Locking bei paralleler Bulk-Verarbeitung, wenn mehrere Chunks dasselbe Ersatzprodukt berühren. Nach dem ersten Lauf sollte der Vorgang idempotent sein (Annahme; Reihenfolge der Codes wird aus einem Set gebildet).

### 3.5 Product_FallbackImageController.handleShopFlagTransition
Nur aktiv bei `Is_Sent_On_The_Shop__c` false→true (Update) bzw. true bei Insert. Feld-Default ist `false`, und es steht nicht in der Migrationsfeldliste → läuft in A/B/C nicht. (Wird aber indirekt durch den Queueable aus 3.2 beeinflusst; bei SalesOrg = null kein Wechsel.) Bei Aktivierung: legt `ProductMedia` an (mit `without sharing`).

### 3.6 Validierungsregeln
- `B2B_Active`: `AND(ISCHANGED(IsActive), NOT(OR($Profile.Name = "System Administrator", $Profile.Name = "Systemadministrator", $Permission.SAP_Integration)))`, Meldung "Product Activation/Deactivation is only allowed by SAP!".
- `B2B_ProductName`: gleiche Struktur mit `ISCHANGED(Name)`, Meldung "SAP Master fields should not get changed." (Fehleranzeige am Feld IsActive).
- Der User `salesfive.devops@jk-group.net` hat das Profil **External System Administrator** (nicht "System Administrator"). Die Custom Permission `SAP_Integration` (`0CPJz0000000pDpOAI`) ist laut `SetupEntityAccess` nur dem Profil "SAP Integration" zugewiesen; der User hat sie nicht (sein Profil ist `00eJz00000ANU4TIAX`, seine 12 Permission Sets enthalten sie laut Abfrage nicht). Ausnahmekriterium trifft somit **nicht** zu.
- Das dem User zugewiesene Permission Set "JK Bypass Validation Rule" enthält die Custom Permission `Bypass_Validation_Rule`; **keine der beiden Product2-Regeln verwendet sie** (siehe Formeln) → nutzlos hier.
- Bei Insert ist `ISCHANGED` immer false → beide Regeln greifen bei Neuanlage nicht (Standardverhalten von Salesforce, keine Org-Besonderheit). `IsActive` hat Default `false`; Insert mit `IsActive = true` ist daher zulässig.

### 3.7 Flows
- **Product_Assign_Display_Values** (Before-Save): setzt `B2B_DisplayName__c = BLANKVALUE(B2B_WebShopName__c, Name)` und `B2B_DisplayDescription__c = WebShopDescription (falls nicht leer) sonst Description`. Eintrittsbedingung 1 ist `Id EqualTo` ohne Wert; **Annahme:** das ist bei Insert wahr (Id leer), bei Update nicht. Bei Update läuft er nur, wenn Name/WebShopName/Description/WebShopDescription abweichen. Nebenwirkung: Überschreiben der Display-Felder (kein DML auf andere Objekte).
- **B2B_Product_Filter_flow** (After-Save, ohne Entry-Kriterium): wählt Filterwerte aus `B2B_Lamp_Length__c` bzw. `B2B_Wattage__c`. Sind beide Felder unverändert (Vergleich mit `$Record__Prior`), werden die Zuweisungen "…Assign The Same" durchlaufen und anschließend `Update_lamp_wattage_filter` ausgeführt: ein `Update Records` auf `$Record` mit den unveränderten Werten von `B2B_Length_Filter__c` und `B2B_Wattage_Filter__c`. Das ist ein DML-Update pro Datensatz (zusätzlicher Trigger-/Flow-Durchlauf in derselben Transaktion), aber ohne Wertänderung. Bei Insert (Prior null) und leeren Lampenfeldern ergibt sich derselbe Pfad mit leeren Werten.
- **B2B_Products** (After-Save): nur wenn `B2B_WebShopDescription__c` geändert; schreibt `B2B_WebShopDescriptionclone__c` (HTML-Bereinigung via `B2B_RemoveHtmlMarkup`). Nicht relevant für A/B/C.
- **B2B_Product_AI_AU_UsStore_CreateEntitlementProducts**: Entry-Formel verlangt `SalesOrg__c` 0500/0067 und `DistributionChannel__c = 01`. Beim Erreichen: Lookups auf ProductCatalog/SalesStoreCatalog/Buyer Groups, Anlage/Löschung von `CommerceEntitlementProduct` (Löschen bei `B2B_Measured_and_weighed__c = false` und SalesOrg 0500). Nicht relevant, solange SalesOrg__c nicht geschrieben wird.
- **B2B_Product_AI_SparepartStore_CreateEntitlementProducts**: nur Create, SalesOrg 0067/Channel 01; legt `CommerceEntitlementProduct` an (Async-Pfad). Nicht relevant, solange SalesOrg__c nicht gesetzt ist.
- **Product_AU_new_Price_Book_Entry**: Update mit `IsActive` geändert auf true, `ParentProduct__c` und `Sales_Area__c` gesetzt → legt PricebookEntry (UnitPrice 0) an. In C nur über IsActive-Änderung erreichbar, die aber an `B2B_Active` scheitert.
- **Product_Level2Product** (aktive v3): Update von Produkten ohne `ParentProduct__c`, wenn Lampen-/Kategorie-/Kundengruppenfelder (Liste in den Active-Versions-JSON) geändert wurden; async → kopiert Daten auf Level-2-Produkte (Subflow-Update auf Product2). In A/B/C nicht betroffen (keine der 11 Felder steht in der Liste).
- **Product_Level_2_on_Insert_Lamp_Info_Retrieval** (aktive v4): Create mit `ParentProduct__c` ≠ null; legt PricebookEntries an und kopiert Felder vom Parent. In B nicht betroffen (`ParentProduct__c` nicht in der Feldliste).
- **Product_Remove_product_quantity_rule_by_integration**: Update, **ohne Entry-Kriterium**; erste Entscheidung `$Permission.SAP_Integration = true`; nur dann wird die `ProductQuantityRule` des Produkts gelöscht ("it will be recreated by sap integration"). Für den devops-User: Default-Pfad = Ende, keine Wirkung. **Wichtig:** Würde die Migration mit einem User/Profil mit `SAP_Integration` laufen, würden bei jedem Update die Mengenregeln gelöscht (Org: 119 `ProductQuantityRule`).

## 4. Nebenwirkungen und Risiken pro Szenario

Szenario-Matrix (ja/nein/bedingt je Komponente):

| Komponente | A: nur Trace-ID updaten | B: Insert (11 Felder) | C: Update aller 11 Felder |
|---|---|---|---|
| ProductTrigger – Category before | nein (`shouldRun` false, wenn kein Kategoriefeld abweicht; **bedingt**: läuft für den ganzen Chunk, wenn irgendein Datensatz abweicht) | **ja** – setzt 5 Kategoriefelder auf `OO` | wie A |
| ProductTrigger – Category after | nein (wie oben) | **ja/bedingt** – ggf. ProductCategoryProduct im null-Katalog (Annahme) | wie A |
| ProductService.assignToPriceBooks | nein (nur after insert) | **ja** – 2 PricebookEntries pro Produkt | nein |
| Substitution (after update) | **bedingt** – für Produkte mit `SAP_SubstituteProduct__c`; Update der Ersatzprodukte nur bei abweichendem String | nein (nur after update; aber ProductCategoryProduct/PBE lösen nichts aus) | bedingt wie A |
| FallbackImage | nein | nein (`Is_Sent_On_The_Shop__c` Default false) | nein |
| B2B_Active | nein (`IsActive` unverändert) | nein (`ISCHANGED` bei Insert false) | **bedingt/blockiert** bei abweichendem IsActive |
| B2B_ProductName | nein | nein | **bedingt/blockiert** bei abweichendem Name |
| Assign_Display_Values | nein (Name/Description unverändert; Id-Bedingung nur Insert, Annahme) | ja (setzt Display-Felder) | bedingt (bei geändertem Name/Description) |
| Filter_flow | **ja** – Selbst-Update ohne Wertänderung | ja – Selbst-Update | ja |
| B2B_Products | nein | nein (WebShopDescription nicht befüllt) | nein |
| UsStore-/Sparepart-Entitlement | nein | nein (SalesOrg__c nicht gesetzt) | nein |
| AU_new_Price_Book_Entry | nein | nein (nur Update) | nur bei IsActive-Änderung (bereits durch VR blockiert) |
| Level2Product / Lamp_Info | nein | nein | nein |
| Remove_product_quantity_rule | nein (User ohne `SAP_Integration`) | nein (nur Update) | nein (gleiche Begründung) |

### Szenario A – unkritisch
- Keine Validierung betroffen, keine Neuanlage/Löschung von Kind-Objekten für Produkte ohne Ersatzprodukt.
- Nebenwirkungen: (1) Filter-Flow-Selbst-Update pro Datensatz (zusätzlicher Update-Durchlauf von Trigger und Flows; wertneutral). (2) Bei Produkten mit `SAP_SubstituteProduct__c` Neuberechnung/Update von `B2B_SubstitutedProducts__c` am Ersatzprodukt (nur bei Abweichung; kann Folge-Updates auslösen).
- Governor-Limits bei 200er-Chunks: Flows sind gebündelt; im Trigger je Chunk max. wenige SOQL/DML. Kein Callout, keine E-Mail, kein Platform Event im Quelltext gesehen.
- SAP-Rückmeldung: Ein SAP-Integrations-Trigger o. ä. auf Product2 wurde nicht gefunden (Outbound-Messages/Workflow: keine). Anderes SAP-Interface außerhalb der Org nicht prüfbar.
- Risiko Row-Lock: paralleles Bulk-Laden und gemeinsame Ersatzprodukte → `UNABLE_TO_LOCK_ROW`.

### Szenario B – kritisch (nicht blockiert)
- Validierungsregeln greifen bei Insert nicht.
- Sicher: je Produkt 2 PricebookEntries (Standard + SAP Pricebook, UnitPrice 1), fünf Kategoriefelder werden auf `OO` gesetzt, Display-Felder werden gesetzt.
- Wahrscheinlich: Zuordnung zu den "Unassigned"-Kategorien des Katalogs "Consumables Shop DE Catalog" (Katalog mit SalesOrg/Channel null), plus je Trigger-Aufruf ein Queueable. Folge: Produkte erscheinen evtl. unbeabsichtigt im DE-Consumables-Shop (Annahme; Kategorien/Entitlements nicht geprüft).
- Entitlement-Flows laufen nicht, da `SalesOrg__c`/`DistributionChannel__c` nicht gesetzt werden; Produkte erhalten also keine Shop-Freigabe über Entitlements. Falls `SalesOrg__c` 0500/0067 doch mitgeschrieben würde, würden Entitlements und `Is_Sent_On_The_Shop__c`-Logik anspringen.
- Die PricebookEntries mit `UnitPrice = 1` können später mit SAP-Preisen kollidieren (SAP legt PBEs ggf. ebenfalls an; Duplikate/Fehler möglich – nicht prüfbar).
- Governor: 200 Produkte → 400 PricebookEntries + ProductCategory-Abfragen; unkritisch.

### Szenario C – blockiert (bzw. nicht zulässig)
- Weicht `Name` oder `IsActive` in der Quelle von EU ab, schlägt der Datensatz mit "SAP Master fields should not get changed." bzw. "Product Activation/Deactivation is only allowed by SAP!" fehl (User hat weder Systemadmin-Profil noch `SAP_Integration`). Nur bei identischen Werten greift `ISCHANGED` nicht.
- Auch ohne VR-Fehler würden `Description`, `ProductCode`, `StockKeepingUnit`, `Family`, `ExternalId`, `DisplayUrl`, `QuantityUnitOfMeasure`, `Product_Reference__c` auf EU-Produkten überschrieben (SAP-gepflegt laut Aufgabenstellung); `Description` löst zudem das Überschreiben von `B2B_DisplayDescription__c` aus. Dazu die Nebenwirkungen aus A.
- Kein Bypass vorhanden.

## 5. Empfehlungen

1. **Szenario A durchführen, nur `ProductCrossOrgTraceID__c` schreiben** (Update, Match über bestehenden Schlüssel – nicht Bestandteil dieser Analyse). In der SFDMU-Config alle anderen Felder aus dem Update entfernen bzw. `update`-Operation statt Upsert; keine Neuanlage.
2. Bulk API im **Serial-Modus** (Concurrency Mode Serial), Batchgröße 200 reicht; zuvor Pilot mit ca. 200 Datensätzen (idealerweise Produkte mit und ohne `SAP_SubstituteProduct__c`) und danach Stichprobenprüfung von `B2B_SubstitutedProducts__c`.
3. Ausführung **außerhalb von SAP-Replikationsfenstern** (Zeitplan der SAP-Integration ist im Quelltext nicht ersichtlich – mit Betrieb abstimmen), um Row-Locks zu vermeiden.
4. **Nicht** mit einem User mit `SAP_Integration` laufen (löscht sonst `ProductQuantityRule`).
5. Szenario C nicht fahren. Die SFDMU-Config darf nicht als Upsert mit allen Feldern laufen.
6. Szenario B (spätere Neuanlage): vorher klären, ob die Produkte ohne `SalesOrg__c`/`DistributionChannel__c` angelegt werden sollen. Empfehlung: Sales-Org/Channel entsprechend Zielshop mitgeben (dann greifen Katalog- und Entitlement-Logik gezielt) oder bewusst auf "Consumables Shop DE Catalog" prüfen; PricebookEntries `UnitPrice = 1` nachbearbeiten; Batchgröße 200 oder 100; Pilot mit 10–20 Produkten; Prüfung der angelegten ProductCategoryProduct/PricebookEntry-Zeilen.
7. Ein Bypass lässt sich nur durch Codeänderung/Deployment schaffen (z. B. Custom-Permission-Check in `TriggerHandler`). Nicht empfohlen für diese Migration, da A ohne Bypass unkritisch ist.

## 6. Offene Fragen

- Welche Währung erhalten die vom Handler angelegten PricebookEntries? Der User hat `CurrencyIsoCode = EUR`, `DefaultCurrencyIsoCode = USD`; im Code ist keine Währung gesetzt (Annahme: Default USD).
- Existieren im Katalog "Consumables Shop DE Catalog" ProductCategory-Datensätze mit `B2B_ProductCategory__c = 'OO'` und passendem `B2B_Field_Name__c`? (Entscheidet, ob B ProductCategoryProduct anlegt.)
- Inhalt von `EvaluateAndMarkProductsJob`, `ProductMediaTrigger`, `EntitlementProductTrigger` und deren Handlern nicht abgeholt/ausgewertet.
- Matching-Schlüssel der SFDMU-Läufe auf EU-Produkte (ExternalId/ProductCode/Trace-ID) – nicht Gegenstand dieser Analyse.
- Verhalten von `Product_Assign_Display_Values` Bedingung `Id EqualTo` (ohne Wert) ist aus dem XML nicht eindeutig; Annahme: Insert-Trigger.
- Es wurde nicht getestet, ob Flow-Selbst-Updates des Filter-Flows Trigger-Durchläufe tatsächlich wertneutral auslösen (aus Quelltext abgeleitet).
- Externe SAP-Schnittstellen (Middleware, Polling auf Product2 per API) sind aus der Org nicht einsehbar.
- Nicht geprüft: Apex-Testabdeckung, Limits der Org außerhalb des Quelltexts, weitere Objekte mit Triggern (z. B. `ProductQuantityRule`, `PricebookEntry` auf Flows – Abfrage ergab nichts, Flow-Labelsuche war aber auf "Product/Pricebook/Price Book" begrenzt).
