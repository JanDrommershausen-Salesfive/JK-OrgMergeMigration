# Order und OrderItem: Automatisierung in JK EU Prod (Auswertung)

Stand: 2026-12-07. Quelle: Lesender Abruf aus der Org mit Alias "JK EU Prod" (Tooling-API, FlowDefinitionView, `sf project retrieve start`). Es wurde nichts in der Org geändert. Rohdateien liegen unter `retrieve/force-app/main/default/` (Trigger, Klassen, Flow, Validierungsregeln, `settings/Order.settings-meta.xml`, `customMetadata/dlrs__*`).

## 1. Zusammenfassung

- **SAP-Frage:** Insert und Update der Orders und OrderItems im geplanten Umfang senden nichts an SAP, keine E-Mails, keine Platform Events. Der SAP-Versand (`B2B_SapOrderService`, Queueable mit Callout `callout:SAP_Services`) läuft nur im Order-Update, wenn `Status` wechselt (Activated bei gesetzter `PoNumber`, sonst Payment Received) und `SalesStoreId` gefüllt ist. Bei Status 'Draft' ohne Statuswechsel passiert das nicht.
- **A) Insert Order (Draft):** unkritisch. Der Trigger macht beim Insert nur `SAP_SelectedShippingAddress__c` aus `SAP_SelectedShippingAddressId__c` (1 SOQL pro Batch). Keine Callouts, kein Versand, keine aktive Flow-Automatisierung.
- **B) Update Order (Lookups, OwnerId, Status Draft):** unkritisch, mit Einschränkung. Der Update-Pfad läuft komplett durch den Handler (3 Hilfsmethoden, 1 SOQL auf PaymentGroup), triggert aber keinen SAP-Versand. Wichtig: `Status` darf in diesen Läufen nicht verändert werden.
- **C) Insert OrderItem:** kritisch (nicht wegen SAP). Zwei Gründe: (1) Die Einstellung `enableNegativeQuantity=false` (und `enableZeroQuantity=false`) steht in der Org. Zeilen mit negativer Menge werden voraussichtlich abgelehnt (Verhalten der Plattform bei dieser Einstellung, siehe Abschnitt 5, Annahme). Dieser Teil ist **blockiert**, solange die Einstellung nicht geändert wird. (2) 5 aktive Realtime-DLRS-Rollups auf OrderItem schreiben bei jedem Insert zurück auf die Order: Sperrkonflikte und Laufzeit bei 550.000 Positionen.
- **D) Update OrderItem (Lookups):** unkritisch bis kritisch. Dieselben DLRS-Trigger laufen auch beim Update (Annahme: nur wenn für die Rollups relevante Felder sich ändern, DLRS-Code ist nicht einsehbar). Keine SAP-Wirkung.
- Es gibt keinen Bypass (Custom Permission, Custom Setting) für `OrderTrigger`. `TriggerHandler.bypass()` wirkt nur innerhalb einer Transaktion.
- Nicht prüfbar: Inhalt des DLRS-Pakets, Sharing/OWD der Order, Duplicate Rules (Objekt `DuplicateRule` per Tooling-API nicht abfragbar), Eigenschaften der Felder (Pflicht, Länge).

## 2. Inventar

| Komponente | Typ | Objekt | Aktiv | Kontext | Entry-Kriterium |
|---|---|---|---|---|---|
| `OrderTrigger` | ApexTrigger | Order | Active | before insert/update/delete, after insert/update/delete | keines im Trigger; `new OrderTriggerHandler().run()` |
| `OrderTriggerHandler` | ApexClass (without sharing) | Order | ja (über Trigger) | beforeInsert, beforeUpdate, afterUpdate | siehe Detail |
| `B2B_SapOrderService` | ApexClass | Order | ja (aus afterUpdate) | after update | `SAP_TransmissionStatus__c` wird 'Pending' und war es vorher nicht, `SalesStoreId` gefüllt, `SAP_Id__c` leer |
| `dlrs_OrderItemTrigger` | ApexTrigger (DLRS) | OrderItem | Active | before/after insert, update, delete, undelete | keines im Trigger; `dlrs.RollupService.triggerHandler(OrderItem.SObjectType)` |
| DLRS-Rollups (5 aktiv, Realtime, auf OrderItem) | CustomMetadata `dlrs__LookupRollupSummary2` | OrderItem -> Order | Active=true | Realtime | je nach Rollup Kriterium (Abschnitt 3.5) |
| DLRS `Last_Invoice_Date` | CustomMetadata | OrderItem -> Product2 | Active=true | Scheduled | Gruppierung über `Product_Invoiced__c` |
| DLRS `First_ECommerce_Order_Date` | CustomMetadata | Order -> Account | Active=true | Calculation Mode "Process Builder" | `SAP_Created_by__c = 'SYS_BTP'` |
| `Avoid_Payment_Received_Cancelation` | Validierungsregel | Order | true | Insert/Update (Formel mit ISCHANGED) | `ISCHANGED(Status)` und Vorwert 'Payment Received' und neu 'Order Cancelled' und Grund 'Payment Not Received' |
| `Validate_CompleteDeliveryOption` | Validierungsregel | Order | true | Insert/Update | `SAP_CompleteDeliveryOption__c` nicht leer und weder "0" noch "1" |
| `Order_SCHED_Mark_Payment_Not_Received` | Flow (geplant) | Order | Active | täglich 03:00 UTC | `Status = 'Waiting for Payment Confirmation'` |
| `B2B_Order_AU_SchedulePaymentConfirmation` | Flow (Record-Triggered after update) | Order | nein (Status Obsolete) | Update | nicht ausgewertet |
| `B2B_Order_Stop_Debug` | Flow (Record-Triggered before save) | Order | nein (Status Obsolete) | Create/Update | nicht ausgewertet |
| `RingCentral_SMS_Order_SMS_on_Activation` | Flow | Order | nein (laut FlowDefinitionView `IsActive=false`; Retrieve per Name schlug fehl) | - | nicht ausgewertet |
| `B2B_Order_Receipt_and_Order_Cancellation_Email`, `B2B_Order_Summary_BI_Sync_Order_Status` | Flows | OrderSummary (nicht Order) | ja | after/before save | nicht Teil dieses Scopes, OrderSummary wird nicht migriert (Annahme) |
| Settings `Order` | OrderSettings | Org | - | - | `enableNegativeQuantity=false`, `enableZeroQuantity=false`, `enableReductionOrders=false`, `enableOrderEvents=false`, `enableOptionalPricebook=true`, `enableOrderWithMultiplePriceBooks=false`, `enableEnhancedCommerceOrders=true`, `enableOrders=true` |

Nicht gefunden: Apex-Trigger auf OrderItem außer DLRS; aktive Record-Triggered Flows auf Order oder OrderItem (FlowDefinitionView: einziger aktiver Flow mit Trigger-Objekt "Order" ist der geplante Flow); Workflow-Regeln auf Order/OrderItem (Abfrage lieferte keine Zeile); Process Builder (wären Flows, keine gefunden). Duplicate Rules: Abfrage per Tooling-API nicht möglich (Objekt nicht unterstützt), daher nicht geprüft.

## 3. Detailauswertung

### 3.1 OrderTrigger / OrderTriggerHandler

Der Trigger ruft `new OrderTriggerHandler().run()` für alle Kontexte auf. `TriggerHandler.run()` prüft nur `bypassedHandlers` (statische Menge, nur innerhalb einer Transaktion setzbar). Es gibt keinen Bypass über Custom Permission oder Custom Setting.

- `beforeInsert`: `checkAndAssignSelectedShippingAddress()`. Liest `SAP_SelectedShippingAddressId__c` (Text, wird als `Id` gecastet), fragt `ContactPointAddress` ab und setzt `SAP_SelectedShippingAddress__c`, wenn die Adresse existiert. Risiko: Ist der Wert nicht leer, aber keine gültige Id, bricht der Cast die Zeile (Annahme: Ausnahme im Trigger lässt den ganzen Batch scheitern). Wenn das Feld migriert wird, müssen die Ids gültig im EU-System sein, sonst bleibt das Lookup leer (Zeile mit nicht vorhandener Adresse wird einfach nicht gesetzt).
- `beforeUpdate`: dieselbe Adressmethode, dazu
  - `checkOrderPaymentStatus()`: betrifft nur Orders mit Statuswechsel Draft -> Activated oder Status 'Waiting for Payment Confirmation'. Die SOQL auf `PaymentGroup` läuft aber immer (auch mit leerer Id-Menge). Bei Draft ohne Wechsel: keine Wirkung.
  - `mapSapStatusToOrderStatusCompleteProccessedAndCancelled()`: wirkt nur, wenn sich `SAP_OrderStatus__c` ändert. Bei reinen Lookup-Updates keine Wirkung. **Achtung:** Würde ein Lauf `SAP_OrderStatus__c` ändern (z. B. Nachladen von Statuswerten), setzt der Trigger `Status` auf Processing, Complete oder 'Order cancelled' (je nach Wert). Das überschreibt 'Draft'.
  - `initiateSapTransmission()`: setzt `SAP_TransmissionStatus__c = 'Pending'`, wenn `shouldSendOrderToSap` wahr ist. Bedingung im Code: `Status` hat sich geändert, `SAP_TransmissionStatus__c != 'Stop'`, `SalesStoreId` nicht leer; bei gefüllter `PoNumber` muss der neue Status 'Activated' sein, sonst 'Payment Received'.
- `afterUpdate`: `B2B_SapOrderService.filterAndSendToSap(...)` und `filterAndSyncOrderSummaryStatus(...)`. Letzteres sammelt Orders mit geändertem Status (in 'Waiting for Payment Confirmation', 'Payment Received', 'Order cancelled') oder geändertem `SAP_OrderStatus__c`, fragt `OrderSummary` ab und führt `update orderSummaries` aus (auch bei leerer Liste, ohne Wirkung).
- Es gibt keine `afterInsert`-Methode. Beim Insert wird nie an SAP gesendet (Quelltext: `afterInsert` nicht überschrieben).

### 3.2 B2B_SapOrderService (SAP-Versand)

Voraussetzungen für den Versand (alle im Quelltext gesehen): after update, `SAP_TransmissionStatus__c` ist 'Pending' und war vorher nicht 'Pending', `SalesStoreId` nicht leer, `SAP_Id__c` leer. Dann `System.enqueueJob(new SendOrdersQueueable(recordIds))`; die Queueable (`Database.AllowsCallouts`) ruft `SapApi_SendOrder.send` auf (Endpoint `callout:SAP_Services` + `/http/sf/salesorder`) und schreibt Ergebnis zurück (`SAP_Id__c`, `SAP_TransmissionStatus__c`, `SAP_TransmissionDate__c`).

Eine Order im Zustand 'Pending' kann auch direkt durch den Insert entstehen: Wenn die Quelle `SAP_TransmissionStatus__c = 'Pending'` mitbringt, passiert beim Insert nichts (kein afterInsert). Ein späteres Update, das den Wert von 'Pending' auf einen anderen Wert und zurück ändert, wäre nötig. Bei den geplanten Updates (Lookups, OwnerId) wird `SAP_TransmissionStatus__c` nicht verändert, daher kein Versand.

Der Versand würde zudem `SalesStoreId` voraussetzen. Ob die Migration `SalesStoreId` setzt, ist nicht in der Aufgabenbeschreibung genannt (offene Frage).

Zur Außenwirkung bei Statuswechsel auf 'Activated': siehe Abschnitt 5.

### 3.3 Validierungsregeln auf Order

- `Avoid_Payment_Received_Cancelation` (aktiv): feuert nur bei `ISCHANGED(Status)` von 'Payment Received' nach 'Order Cancelled' mit Grund 'Payment Not Received'. Bei Draft-Orders nicht relevant.
- `Validate_CompleteDeliveryOption` (aktiv): `SAP_CompleteDeliveryOption__c` muss leer, "0" oder "1" sein. Feldwerte aus der US-Org müssen diesem Muster entsprechen, sonst Zeilenfehler.
- Eine Umgehung für den Lauf-User (z. B. `$Permission` oder `$User`) enthalten beide Regeln nicht.
- Auf OrderItem gibt es keine Validierungsregeln (Abfrage lieferte nur Order-Regeln).

### 3.4 Flows

- `Order_SCHED_Mark_Payment_Not_Received` (aktiv, geplant täglich 03:00 UTC, Startdatum 2026-02-09): wählt Orders mit `Status = 'Waiting for Payment Confirmation'`, prüft `B2B_PaymentSession__c`, setzt bei fehlender Session `Status = 'Order cancelled'` und `Cancellation_Reason__c = 'Payment Not Received'` und schreibt einen Log-Eintrag. Draft-Orders werden nicht berührt. Relevant nur, falls die Migration Orders mit diesem Status anlegt (laut Aufgabe immer Draft).
- Die drei Order-Flows `B2B_Order_AU_SchedulePaymentConfirmation`, `B2B_Order_Stop_Debug` (beide Status Obsolete) und `RingCentral_SMS_Order_SMS_on_Activation` (laut FlowDefinitionView nicht aktiv) laufen nicht.
- Weitere aktive Record-Triggered Flows gibt es für Account, Product, Work Order usw., nicht für Order oder OrderItem.

### 3.5 DLRS auf OrderItem (`dlrs_OrderItemTrigger`)

Alle folgenden Rollups sind `Active=true`, Mode Realtime, Kind OrderItem, Eltern Order, Beziehungsfeld `OrderId`:

| Rollup | Operation | Aggregiertes Feld | Ergebnisfeld an Order | Kriterium |
|---|---|---|---|---|
| Order_Total_Cost | Sum | `Total_Cost__c` | `Total_Cost__c` | keines |
| Order_Effective_Total_Cost | Sum | `Total_Cost__c` | `Effective_Total_Cost__c` | `Profit_Calculation__c= true` |
| Order_Sales_Order_Amount | Sum | `TotalPrice` | `Sales_Order_Amount__c` | `Profit_Calculation__c= true` |
| Order_Order_Level_Discount | Sum | `Discount_Value_from_List_Price__c` | `Order_Level_Discount__c` | `Discountable_Item__c= true` |
| Order_Total_of_Discountable_Item | Sum | `ListPrice` | `Total_of_Discountable_Item__c` | `Discountable_Item__c= true` |

Zusätzlich aktiv: `Last_Invoice_Date` (Max von `Invoice_Date__c`, Eltern Product2 über `Product_Invoiced__c`, Mode Scheduled, also kein Echtzeit-Update) und `First_ECommerce_Order_Date` (Child Order, Eltern Account, Min von `EffectiveDate`, Mode "Process Builder", Kriterium `SAP_Created_by__c = 'SYS_BTP'`). Für letztere gibt es keinen DLRS-Trigger auf Order im Org-Bestand (nur `dlrs_OrderItemTrigger` und `dlrs_QuoteLineItemTrigger`); ein aktiver Flow, der DLRS aufruft, wurde auf Order nicht gefunden. Der Rollup läuft daher bei Order-DML voraussichtlich nicht (Annahme, DLRS-Aufruf aus anderen Flows nicht geprüft).

Wirkung bei OrderItem-DML: Pro Batch ermittelt DLRS die betroffenen Order-Ids, führt Aggregat-SOQL aus und aktualisiert die Orders (DML auf Order). Dieses Update löst wiederum `OrderTrigger` (before/after update) aus. Weil `Status` sich dabei nicht ändert, entsteht kein SAP-Versand, aber der Handler läuft (SOQL auf `ContactPointAddress`, `PaymentGroup`, `OrderSummary`) zusätzlich im selben Batch. Die DLRS-Interna (Realtime-Verhalten, Änderungsprüfung) sind im Paket kompiliert, nicht eingesehen: Annahme.

## 4. Nebenwirkungen und Risiken pro Szenario

| Szenario | Ergebnis | Begründung |
|---|---|---|
| A) Insert Order (Draft) | unkritisch | Nur `beforeInsert` mit 1 SOQL. Validierungsregel `Validate_CompleteDeliveryOption` prüft das Feld, sonst keine Hürde. Kein afterInsert, kein Flow, keine DLRS-Wirkung auf Order. Keine SAP-Wirkung. |
| B) Update Order (Lookups, OwnerId, Status Draft) | unkritisch | Handler läuft, aber `shouldSendOrderToSap` ist falsch (Status unverändert). Ausnahmen, die zu beachten sind: `Status` und `SAP_OrderStatus__c` und `SAP_TransmissionStatus__c` nicht verändern. OwnerId-Wechsel verursacht in der Plattform Sharing-Berechnung (Annahme, OWD nicht geprüft). |
| C) Insert OrderItem | kritisch; negative Mengen blockiert | `enableNegativeQuantity=false`: Zeilen mit negativer Menge scheitern voraussichtlich (Annahme zur Plattform-Fehlermeldung). Realtime-DLRS erzeugt je Batch ein Order-Update pro betroffener Order. |
| D) Update OrderItem (Lookups) | unkritisch bis kritisch | DLRS-Trigger läuft bei jedem Update. Keine SAP-Wirkung. |

Rollup und Sperren (Frage Summenfelder): OrderItem ist im Standard-Datenmodell Detail der Order (Master-Detail, Annahme aus Standardobjekt). Parallele Batches mit Positionen derselben Order sperren die Order (`UNABLE_TO_LOCK_ROW`). Zusätzlich aktualisiert DLRS die Order nach jedem Batch: 550.000 Positionen erzeugen mindestens ebenso viele Rollup-Berechnungen, jeweils mit 5 Aggregat-SOQL (je Rollup eine) pro Batch. Die Sperrgefahr ist also real. Auf Account gibt es nach dem Quelltext keinen Realtime-Rollup aus Order-Daten (der Account-Rollup `First_ECommerce_Order_Date` hängt am Order-Objekt im Modus Process Builder, siehe oben).

Handler-SOQL pro Batch mit 200 Datensätzen (Order-Update): 1 (ContactPointAddress) + 1 (PaymentGroup) + 1 (OrderSummary) pro Trigger-Durchlauf, dazu das Rollup-Update mit einem zweiten Durchlauf. Das bleibt deutlich unter 100 SOQL pro Transaktion, solange keine weiteren Trigger dazukommen (Annahme: andere Org-Automatisierung auf Order existiert nicht).

## 5. Beantwortung der Fragen

- **Wird eine Order beim Anlegen an SAP gesendet?** Nein. Es gibt keinen afterInsert. Auch `SAP_Order__c` löst beim Insert nichts aus (Feld im Trigger-Code nicht verwendet; gesucht in `OrderTriggerHandler` und `B2B_SapOrderService`).
- **Beim Ändern?** Nur bei Statuswechsel (siehe 3.1, 3.2). Lookup- und Owner-Updates bei Status Draft lösen nichts aus.
- **Was passiert bei Status-Wechsel auf 'Activated'?** Im `beforeUpdate` wird, wenn `SalesStoreId` gesetzt ist und `PoNumber` gefüllt, `SAP_TransmissionStatus__c = 'Pending'` gesetzt, danach im `afterUpdate` ein Queueable mit HTTP-Callout an SAP eingereiht. Zusätzlich ändert `checkOrderPaymentStatus` den Status je nach PaymentGroup auf 'Payment Received' oder 'Waiting for Payment Confirmation'. Ohne `PoNumber` wird erst bei 'Payment Received' gesendet. Ein Aktivieren der migrierten Orders ist daher nicht unbedenklich, solange `SalesStoreId` gefüllt ist.
- **Platform Events / E-Mails:** In den gelesenen Komponenten (OrderTriggerHandler, B2B_SapOrderService, Order-Flows) kein Platform-Event-Publish und kein E-Mail-Versand. `enableOrderEvents=false`. E-Mail-Flows (`B2B_Order_Receipt_and_Order_Cancellation_Email`) hängen an OrderSummary, nicht an Order. Der Ausdruck "keine" gilt nur für die abgerufenen Komponenten; nicht abrufbar waren Benachrichtigungen über Workflow-Regeln (Abfrage lieferte keine) und Apex im DLRS-Paket.
- **Settings:** `enableNegativeQuantity=false` und `enableZeroQuantity=false`: Positionen mit negativer oder Menge 0 sind laut Plattform-Verhalten nicht zulässig (Annahme; Fehlermeldung nicht getestet, kein Test in Prod). `enableReductionOrders=false`: Reduction Orders (Rückgabe-Orders) sind nicht aktiviert. `enableOrderWithMultiplePriceBooks=false` und `enableOptionalPricebook=true`: Pricebook2Id an der Order und `PricebookEntry` der Position müssen zum selben Preisbuch gehören (Annahme zum Plattformverhalten).

## 6. Empfehlungen

1. Negative Mengen: Entscheidung vor dem OrderItem-Lauf nötig. Entweder `enableNegativeQuantity` in der Zielorg aktivieren (Änderung außerhalb dieser Analyse, Org-Einstellung für alle Nutzer, mit Admin und Kunde klären) oder die negativen Zeilen separat behandeln. Zuerst in einer Sandbox mit denselben Settings testen.
2. Order-Insert: Reihenfolge und Status wie geplant. `SalesStoreId`, `SAP_TransmissionStatus__c`, `SAP_OrderStatus__c`, `SAP_Id__c` nicht oder nur mit bewusstem Wert mitliefern. Insbesondere `SAP_TransmissionStatus__c` nicht auf 'Pending' setzen.
3. Order-Updates (B): nur die genannten Lookup-Felder und OwnerId senden, `Status` nicht in der CSV führen (SFDMU schreibt sonst den Quellwert zurück).
4. OrderItem-Insert (C): nach `OrderId` sortieren, damit Positionen derselben Order im selben Batch landen. Bulk-API im seriellen Modus oder wenige parallele Jobs, um `UNABLE_TO_LOCK_ROW` zu vermeiden. Batchgröße 200 oder kleiner halten.
5. DLRS-Realtime-Rollups: Option für die Entscheidung, nicht Teil dieser Analyse: während des Ladens die fünf Rollups deaktivieren und anschließend per DLRS-"Calculate" einmalig berechnen. Das ist eine Änderung an der Produktivorg (Admin-Freigabe nötig).
6. Quelldaten: `SAP_CompleteDeliveryOption__c` nur leer/"0"/"1"; `SAP_SelectedShippingAddressId__c` nur gültige Ids oder leer.
7. Nach dem Lauf Stichproben: `SAP_TransmissionStatus__c` leer/unverändert, kein Eintrag im Logger für `B2B_SapOrderService`.

## 7. Offene Fragen

1. Wird `SalesStoreId` migriert oder gesetzt? Dies ist die Voraussetzung für jeden SAP-Versand.
2. Werden `SAP_TransmissionStatus__c`, `SAP_OrderStatus__c`, `SAP_Id__c` migriert (Werte der US-Org)?
3. Sollen die Orders später aktiviert werden (Statuswechsel auf Activated)? Dann Vorgehen separat klären (Abschnitt 5).
4. Sind die Zielfelder der DLRS-Rollups (`Total_Cost__c`, `Sales_Order_Amount__c` usw. auf Order) Teil der Migration? Sie werden durch Realtime-Rollups überschrieben.
5. Order-Sharing (OWD) und Rollen: Auswirkung des OwnerId-Updates mit 148.000 Datensätzen nicht geprüft.
6. DLRS-Paketverhalten bei Update ohne relevante Feldänderung nicht einsehbar.
7. Duplicate Rules auf Order: nicht abfragbar, bitte manuell prüfen.
8. `Order_Entry` (Flow, nicht aktiv) und ein eventueller Aufruf von DLRS für `First_ECommerce_Order_Date` aus anderen Flows wurden nicht ausgewertet.
