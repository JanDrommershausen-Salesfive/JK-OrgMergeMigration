# Automatisierung auf Asset, Case, Task, Event in JK EU Prod

Stand: 2026-12-07. Org: sf-Alias "JK EU Prod" (nur lesend abgefragt, nichts deployed, keine Daten geändert).
Rohdaten: [`retrieve/`](retrieve/) (Quelltext unter `retrieve/force-app/main/default/`, aktive Flow-Versionen als Tooling-JSON unter `retrieve/active-versions/`, Describe-Ergebnisse unter `retrieve/describe/`, Abfrageergebnisse unter `retrieve/queries/`).

Kennzeichnung: Aussagen ohne Zusatz stammen aus dem abgeholten Quelltext oder aus Org-Abfragen. Was nicht im Quelltext zu sehen war, ist ausdrücklich als **Annahme** markiert.

## 1. Zusammenfassung

1. **Frage nach Nachrichten an Kunden oder Dritte:** Im sichtbaren Quelltext gibt es **keine** Automatisierung, die beim Insert oder Update (Lookups, OwnerId) von Case, Task, Event oder Asset eine E-Mail/SMS an Kunden oder Dritte versendet. Es gibt aber **eine Ausnahme mit Außenwirkung: Asset-Updates senden Callouts an das produktive SAP (CPI)**, siehe Punkt 2.
2. **Asset:** Insert ist machbar (Name <= 40 Zeichen zwingend, Adressfelder werden aus dem Account überschrieben). **Jedes Asset-Update** löst über `SC_AssetTrigger` (after update) pro Datensatz einen `@future(callout=true)`-Aufruf an `callout:SAP_Services` (Endpoint `jkgroup-is-prod...hana.ondemand.com`) aus. Der Bypass greift nur für Profil "SAP Integration" oder Nutzertyp AutomatedProcess, **nicht** für "External System Administrator". Bei 200er-Batches scheitert das an Future-/SOQL-Limits (blockiert), bei kleinen Batches gingen echte Calls an SAP.
3. **Case:** Keine ausgehende Mail im Quelltext bei API-Insert/-Update. Auto-Response-Regel "Autoresponder" ist aktiv (Annahme: wird bei Bulk-API-Insert nicht ausgelöst). Keine Assignment- und keine Escalation-Regel für Case. Risiken: Entitlement-Zuweisung per Trigger und Milestone-Prozesse mit historischem `CreatedDate`, Flows überschreiben Subject/Type/Language, Validierungsregel "Asset muss zum Account passen" ohne Bypass, viele restricted Picklists.
4. **Task:** Ein aktiver Flow (nur interne Custom Notification, nur wenn Owner eine Queue/Gruppe ist) und der **Managed-Trigger `aircall.TaskTrigger`, dessen Code nicht lesbar ist** (Annahme: Aircall-Sync, RemoteSite "Aircall_Bridge" existiert). Keine Validierungsregeln, kein RingCentral-/SMS-Flow aktiv.
5. **Event:** Ein Before-Save-Flow (setzt `Location`, läuft für das Lauf-User-Profil) und drei **Managed-Trigger `FSL.TR004_*`, Code nicht lesbar**. Keine Validierungsregeln.
6. Nicht gefunden: Workflow-Regeln (0), Outbound Messages (0), Duplicate Rules auf den vier Objekten (0), Approval Processes auf den vier Objekten (0), DLRS-Trigger auf den vier Objekten (0), aktive Flows mit "SMS"/"Ring" im Namen (0), Platform-Event-Publish im gelesenen Code (0).
7. **Bewertung (A Insert Audit/geschlossen, B Insert offen, C Lookup-Update, D OwnerId-Update):** Asset A kritisch, C und D **blockiert**; Case A kritisch, B kritisch, C kritisch, D unkritisch bis kritisch; Task A-D unkritisch mit Vorbehalt (Aircall); Event A, C, D unkritisch mit Vorbehalt (FSL), B nicht anwendbar.
8. **Wichtigste Maßnahmen:** Asset-Updates vermeiden oder mit SAP-Integration-Bypass fahren, Name-Länge vorab prüfen, Case-Entitlement-/Auto-Response-Verhalten vorab mit kleinem Pilotlauf prüfen, Aircall/FSL-Trigger-Verhalten mit Pilot (ca. 200 Task, 49 Event) absichern, alle Läufe seriell und mit kleiner Batchgröße.

## 2. Inventar

Lauf-User laut Org: `salesfive.devops@jk-group.net`, Profil "External System Administrator", Nutzertyp Standard. Zugewiesene Permission Sets u. a. `JK_Bypass_Validation_Rule` (Custom Permission `Bypass_Validation_Rule`), `Data_Migration`, `Create_Audit_Fields`, `Set_Audit_Fields_upon_Record_Creation` (alle drei Letzteren: Systemberechtigung `CreateAuditFields`). `SAP_Integration` ist nicht zugewiesen.

| # | Komponente | Typ | Objekt | Aktiv | Kontext | Entry-Kriterium |
|---|---|---|---|---|---|---|
| 1 | `SC_AssetTrigger` (-> `SC_AssetTriggerHandler`) | Apex Trigger | Asset | ja | before insert/update/delete, after insert/update/delete | keine Bedingung im Trigger; Handler nutzt nur `beforeInsert`, `beforeUpdate`, `afterUpdate` |
| 2 | `SC_Asset_Trigger` | Flow (RecordBeforeSave) | Asset | ja | nur Create | `{!$Record.Account.Global_Visibility__c} = true` |
| 3 | `Asset_Name_max_40_Chars` | Validierungsregel | Asset | ja | insert + update | `IF( LEN( Name )>40 , true, false)` |
| 4 | `SC_CaseTrigger` (-> `SC_CaseTriggerHandler`) | Apex Trigger | Case | ja | before insert/update/delete, after insert/update/delete | Handler nutzt nur `beforeInsert`, `beforeUpdate` (`setEntitlement`) |
| 5 | `SC_Case_Trigger` (aktive Version 15) | Flow (RecordAfterSave) | Case | ja | Create + Update | `{!$Record.RecordType.DeveloperName} = "Support_DE_RoW"` |
| 6 | `SC_Benelux_Case_Trigger` | Flow (RecordAfterSave) | Case | ja | Create + Update | `{!$Record.RecordType.DeveloperName} = "Support_BeNeLux"` |
| 7 | `Case_SF_Support_Email_Notifications` | Flow (RecordAfterSave) | Case | ja | nur Update | RecordTypeId = `012Ty00000hnAofIAE` (= `SF_Support`) |
| 8 | `Ensure_Asset_Belongs_To_Account` | Validierungsregel | Case | ja | insert + update | siehe Abschnitt 3.7 |
| 9 | `Validate_Point_of_Contact` | Validierungsregel | Case | **nein** | - | - |
| 10 | `Prevent_Edit_When_SAP_Id_Set` | Validierungsregel | Case | **nein** | - | - |
| 11 | `Autoresponder` | Auto-Response-Regel | Case | ja | Case-Erstellung, siehe 3.9 | je Eintrag RecordType/Kontakt-Sprache |
| 12 | Assignment Rules Case | Assignment Rules | Case | keine vorhanden | - | Datei leer; org-weit nur "Assign Leads" (Lead) |
| 13 | Escalation Rules Case | Escalation Rules | Case | keine vorhanden | - | Datei leer |
| 14 | Entitlement-Prozesse (Case): `entitlement de v2`, `entitlement de v3`, `entitlement benelux v2`, `entitlement de - premium` (verwendet), `entitlement de`, `entitlement benelux` (laut Abfrage keinem Entitlement zugeordnet) | EntitlementProcess | Case | ja (alle `active=true`) | Entry-Start `Case.CreatedDate` | Exit-Kriterium Case.`Last_Milestone_Achieved__c` = true (v2/v3/Premium) |
| 15 | Workflow Field Update `ChangePriorityToHigh` | Workflow Field Update | Case | ja | nur als Milestone-Zeitaktion | setzt Priority = High, `notifyAssignee=false` |
| 16 | Workflow Alert `Send_Escalation_Email` | Workflow Alert | Case | ja | nur Milestone-Zeitaktion im Prozess "entitlement de - premium" | Gruppe `Support_DE_RoW_Management`, Template `unfiled$public/Milestone_Escalation_Notification_DE` |
| 17 | 9 Flows `Entitlement_*_Milestone_Validation_*` | Flow (Milestone-Kriterien) | CaseMilestone/Case | ja | durch Milestone-Prozess aufgerufen | setzen Milestone-Abschluss; keine Aktionen außer Abschluss (0 `actionCalls`) |
| 18 | `TaskTrigger` (Namespace `aircall`) | Managed Apex Trigger | Task | ja | before/after insert, before/after update | Code nicht lesbar |
| 19 | `Task_Email_to_Queue_Members` | Flow (RecordAfterSave) | Task | ja | Create + Update, "nur wenn Kriterien neu erfüllt" | `OwnerId StartsWith "00G"` |
| 20 | `TR004_Event_BeforeInsert`, `TR004_Event_BeforeUpdate` (after update), `TR004_Event_BeforeDelete` (after delete), alle Namespace `FSL` | Managed Apex Trigger | Event | ja | before insert / after update / after delete | Code nicht lesbar |
| 21 | `Event_VisitReport_UpdateLocation` | Flow (RecordBeforeSave) | Event | ja | nur Create | siehe 3.13 |
| 22 | `SC_Case_Reopening` | Flow (RecordAfterSave) | EmailMessage (wirkt auf Case) | ja | Create | `Parent.Status = Closed` und `Incoming = true`; nicht auf den vier Objekten, aber Folgerisiko |
| 23 | `Case_SF_Support_Update_Case` | Flow (RecordAfterSave) | CaseComment (wirkt auf Case) | ja | Create | sendet E-Mail an Case-Assignee; nur relevant, falls CaseComments migriert werden |
| 24 | Validierungsregeln Task, Event | - | Task, Event | keine vorhanden | - | Abfrage lieferte 0 |
| 25 | Workflow-Regeln, Outbound Messages, Duplicate Rules, Approval Processes, DLRS | - | alle vier | keine vorhanden | - | Abfragen lieferten 0 |

Abgefragte, aber irrelevante Komponenten: Alle weiteren aktiven Flows der Org (329 aktive Flow-Definitionen) haben kein Trigger-Objekt Asset/Case/Task/Event. Es gibt keinen aktiven geplanten Flow auf diesen Objekten (einziger Scheduled-Flow: `runtime_industries_recurrence__Orch`, Paketflow). Geplante Apex-Jobs: keiner betrifft Asset/Case/Task/Event nach Name (`StockSync`, `Order_SCHED...`, Sitemap, Metalytics u. a.).

## 3. Detailauswertung

### 3.1 `SC_AssetTrigger` / `SC_AssetTriggerHandler` / `SC_AssetToCPI`

Quelle: `retrieve/force-app/main/default/triggers/SC_AssetTrigger.trigger`, `classes/SC_AssetTriggerHandler.cls`, `classes/SC_AssetToCPI.cls`, `classes/SC_SAPTransfer.cls`, `classes/SC_Utils.cls`, `classes/TriggerHandler.cls`.

- **beforeInsert:** `SC_AssetToCPI.processAccountIdChange(newRecords, null)`. Bei `oldAssMap == null` wird **für jedes Asset** `syncAssetAddress(account, asset)` aufgerufen: `Street`, `City`, `State`, `PostalCode`, `Country` werden mit `Account.ShippingStreet/-City/-State/-PostalCode/-Country` überschrieben. Ohne `AccountId` (oder Account nicht gefunden) werden die Felder **auf null** gesetzt (`assAcc?.ShippingStreet`). Mitgelieferte Adressen aus der US-Org gehen beim Insert verloren.
- **beforeUpdate:** `processAccountIdChange` (Adresse wird nur neu aus dem Account gesetzt, wenn sich `AccountId` ändert) und `processMeasuringPointTimeFrame` (setzt `MeasuringDateTime__c = System.now()`, wenn sich `SC_SAPMeasuringPointId__c` ändert oder `SC_OperatingHours__c` geändert und nicht null ist).
- **afterUpdate:** `if(!System.isFuture()) SC_AssetToCPI.processRequest(newRecords, oldRecordsMap)`. Es gibt **keinen** `afterInsert`-Handler, also keinen SAP-Aufruf beim Insert.
- **Bypass:** `processRequest` beginnt mit `if (SC_Utils.checkForIntegrationProfile()) return;`. Diese Methode liefert `true`, wenn das Profil `SAP Integration` heißt **oder** `UserInfo.getUserType() == 'AutomatedProcess'`. Der Lauf-User hat Profil "External System Administrator" und ist damit **nicht** ausgenommen. Es gibt keinen Custom-Setting-/Custom-Permission-/Migrations-Schalter. `TriggerHandler.bypass(handlerName)` existiert, ist aber nur eine statische In-Memory-Menge, die nur aus Apex gesetzt werden kann (nicht aus Bulk API).
- **Logik `processRequest` je Asset (Update):**
  - `accountChangeRequired` (AccountId alt <> neu, beide nicht null): zwei Callouts `DISMANTLETP` + `INSTALL`, danach `continue`.
  - sonst `operatingHoursChanged` (`SC_OperatingHours__c` geändert und nicht null): `CHANGEHOURS`-Callout nur, wenn `MeasuringDateTime__c`, `SC_SAPMeasuringPointId__c`, `SC_OperatingHours__c` gesetzt sind; danach `continue`.
  - sonst `parentChangeRequired` (`ParentId` alt <> neu, **auch null -> Wert**): zwei Callouts `DISMANTLEEQ` + `INSTALL`, danach `continue`.
  - sonst **immer** ein `CHANGEDATA`-Callout mit Name, SerialNumber, InstallDate, Status, Garantiefeldern, CabinNo. Das heißt: **jedes Update, auch ein reiner Lookup- oder OwnerId-Update, erzeugt mindestens einen SAP-Callout je Datensatz.**
  - Danach: wenn Adresse geändert und `AccountId` unverändert (`addressChangedManually`), wird ein Case "Manual Address change in SAP - ..." (RecordType `Support_DE_RoW` oder `Support_BeNeLux`, Owner = jeweilige Queue) angelegt. Hinweis: `ass.AccountId.equals(...)` wirft eine NullPointerException, wenn `AccountId` null ist und die Adresse geändert wurde.
- **Callout:** `SC_SAPTransfer.transferAsset(body, serialNo)` ist `@future (callout=true)`, Methode `PATCH` auf `callout:SAP_Services/http/sf/asset?EquipmentId=<SerialNumber>`. Bei `serialNo == null` kehrt die Methode ohne Callout zurück, der Future-Aufruf zählt aber trotzdem. Named Credential `SAP_Services` mit Parameter `Url = https://jkgroup-is-prod.it-cpi026-rt.cfapps.eu10-002.hana.ondemand.com` (also produktiver SAP-CPI-Endpunkt). Der API-Key-Header der Named Credential steht in den Rohdaten und wurde dort durch `***REDACTED***` ersetzt.
- **Authentifizierung (Annahme):** Der Zugriff auf den External Credential Principal `SAP_OAuth_Client_Credentials-SAP Client Credentials` wird in den abgeholten Permission Sets nur über `SAP_Integration` vergeben. Der Lauf-User hat dieses Permission Set nicht. Annahme: Der Future-Callout schlägt für den Lauf-User wegen fehlendem Principal-Zugriff asynchron fehl und sendet nichts. Das ist **nicht verifiziert** (Permission Set Groups wie `JK_Sales_PSG_*` konnten nicht abgerufen werden). Darauf sollte man sich nicht verlassen.
- **Governor-Limits (Bulk-Chunk bis 200 Datensätze):**
  - Future-Aufrufe: max. 50 je Transaktion. Bei `CHANGEDATA` 1 Aufruf/Asset, bei `INSTALL`/`DISMANTLE` 2 Aufrufe/Asset. Ab 51 (bzw. 26) Assets je Chunk: `LimitException: Too many future calls: 51`, der gesamte Chunk scheitert.
  - SOQL: je Asset bis zu vier Einzelabfragen in der Schleife (alter/neuer Account, altes/neues Parent-Asset) plus eine Abfrage in `checkForIntegrationProfile()`. Das 100er-Limit wird je nach Datenlage ab ca. 25-50 Assets je Chunk erreicht.
- **Folge Szenario C/D:** Blockiert bei 200er-Batches. Selbst bei Batchgröße <= 25 würden (sofern Principal-Zugriff doch besteht, siehe Annahme) echte PATCH-Calls an produktives SAP mit historischen Asset-Daten gesendet.

### 3.2 Flow `SC_Asset_Trigger`

Before-Save, nur Create. Filterformel `{!$Record.Account.Global_Visibility__c} = true`. Setzt `Global_Visibility__c = true` am Asset. Keine Nebenwirkung nach außen; überschreibt den Quellwert nur im Fall `true`.

### 3.3 Validierungsregel `Asset_Name_max_40_Chars`

- Formel (exakt): `IF( LEN( Name )>40 , true, false)`. Fehlermeldung: "The maximum allowed characters for the Asset Name are set to 40 due to SAP limitations. Please check the entered value and make sure it does not exceed the limit."
- **Bypass:** keiner. Die Formel enthält weder `$Permission`, `$Profile`, `$User` noch ein Custom Setting. Die Custom Permission `Bypass_Validation_Rule` (am Lauf-User über `JK_Bypass_Validation_Rule` vergeben) wird von dieser Regel (und den anderen drei Regeln auf Asset/Case) **nicht** ausgewertet.
- Das Feld `Asset.Name` ist 255 Zeichen lang; Datensätze mit Name > 40 Zeichen werden beim Insert abgelehnt (Zeilenfehler). Auch jedes spätere Update eines Assets mit langem Namen würde scheitern.

### 3.4 `SC_CaseTrigger` / `SC_CaseTriggerHandler`

Quelle: `triggers/SC_CaseTrigger.trigger`, `classes/SC_CaseTriggerHandler.cls`.

- Nutzt nur `beforeInsert` und `beforeUpdate`, beide rufen `setEntitlement()`. Keine Callouts, kein DML, keine Futures, keine E-Mails.
- Logik: Sammelt `ContactId`/`AccountId` der Cases. Fragt `EntitlementContact` (ContactId in Menge, `Entitlement.StartDate <= Today`) ab. Nur wenn **diese Liste insgesamt leer** ist, wird über `Entitlement` (AccountId in Menge, `StartDate <= Today`) gesucht. Gesetzt wird `EntitlementId` nur, wenn sie am Case leer ist (bei Contact-Treffern nur mit `ContactId`, sonst mit `AccountId`). Es wird jeweils der erste Treffer genommen (keine Sortierung, kein Status-/EndDate-/Typ-Filter).
- Folge: Auch bei vorbefülltem Case ohne `EntitlementId` wird beim Insert **oder** beim Lookup-Update (z. B. wenn `ContactId` erst im Update gesetzt wird) automatisch ein Entitlement vergeben. Dadurch starten Entitlement-/Milestone-Prozesse (siehe 3.8). Die Org hat 134.464 Entitlements, davon ca. 54.500 mit dem Work-Order-Prozess, ca. 54.400 mit `Entitlement DE v3`, ca. 22.900 mit `Entitlement DE v2`, ca. 2.600 mit `Entitlement BeNeLux v2`, 18 mit `Entitlement DE - Premium`. Die Auswahl "erster Treffer" kann also auch einen Work-Order-Entitlement erwischen.
- Limit-Risiko: SOQL ohne LIMIT; bei Konten mit sehr vielen Entitlements theoretisch Richtung 50.000-Zeilen-Limit (Annahme: eher unwahrscheinlich).

### 3.5 Flows `SC_Case_Trigger` (RecordType Support_DE_RoW) und `SC_Benelux_Case_Trigger` (RecordType Support_BeNeLux)

Quelle: `retrieve/active-versions/SC_Case_Trigger.json` (aktive Version 15; die per Retrieve gelieferte Datei `flows/SC_Case_Trigger.flow-meta.xml` hat Status Draft und darf nicht als aktive Fassung gelesen werden) und `active-versions/SC_Benelux_Case_Trigger.json`.

Beide After-Save-Flows (Create + Update) laufen für **jeden** Case des jeweiligen RecordTypes, ohne Status-/IsClosed-Bedingung. Ablauf (`SC_Case_Trigger`):

- Nur Create und `Origin` nicht leer: Wenn `Account.Count_of_Service_Partners__c >= 1` und `ContactId` gesetzt: `SC_Service_Partner_Contact__c` = `ContactId`, `Language__c` = `Contact.SC_Language__c`. Danach (nur Create) Global Visibility: `Global_Visibility__c = true`, wenn `Account.Global_Visibility__c = true`. (Benelux: Global-Visibility-Zweig nur bei Create, kein Service-Partner-Zweig.)
- Immer (Create und Update): **Subject-Kürzung:** wenn `LEN(Subject) > 40`, wird `SC_Original_Subject__c = Subject` und `Subject = LEFT(Subject, 40)` gesetzt. Das ändert alle migrierten Cases mit langem Betreff und überschreibt ein migriertes `SC_Original_Subject__c`.
- Immer: **Queue-Routing nur, wenn der Owner die Dispatch-Queue ist** (`Owner:Group.DeveloperName = Support_DE_RoW` bzw. `Support_BeNeLux`): Schlagwortsuche in `Description` entscheidet (commercial/technical/other), dann `OwnerId` = Sub-Queue (`Support_DE_Commercial/_Technical/_Other` bzw. `Support_Benelux_Commercial/_Technical/_Other`), `Type` = `Commercial`/`Technical Problem`/`Other` und Aufruf der Aktion `routeWork` (Omni-Channel, Service Channel `SC_Case`, QueueBased). Dies erzeugt Routing-Objekte (Annahme: `PendingServiceRouting`) und kann Agenten Arbeitsaufgaben zuteilen, also interne Wirkung, keine externe Nachricht.
- Immer: Wenn `Language__c` leer, wird sie gesetzt (`Contact.SC_Language__c`, bei Benelux Fallback "English"). Die Zielwerte (English/German/Dutch/French) passen zur restricted Picklist `Case.Language__c`.
- Keine `emailSimple`-, `customNotificationAction`- oder Apex-Aktion im Flow. Der Flow ändert den Case mehrfach per `Update Records` auf `$Record`; jeder dieser Updates löst die Case-Trigger (before update, `setEntitlement`) erneut aus.

### 3.6 Flow `Case_SF_Support_Email_Notifications`

After-Save, **nur Update**, nur RecordType `SF_Support` (Id `012Ty00000hnAofIAE`). Verzweigung:
- `$Record__Prior.Status = "New"` und `Status` geändert: `Case_Assignee__c` wird auf den Lauf-User gesetzt.
- `Case_Assignee__c` geändert und Assignee <> Lauf-User: E-Mail "Support Ticket has been assigned to you" an `Case_Assignee__r.Email` (Absender: aktueller User).
- `Status` geändert und Owner (User) <> Lauf-User: E-Mail "Status of Support Ticket changed" an `Owner:User.Email`.

Empfänger sind interne Mitarbeitende, keine Kunden. Wird nur bei **Statusänderung** oder **Assignee-Änderung** ausgelöst. Lookup- oder OwnerId-Updates ohne Statuswechsel lösen nichts aus. Existierende SF_Support-Cases: 118 (alle Status).

### 3.7 Validierungsregel `Ensure_Asset_Belongs_To_Account` (Case)

- Aktiv. Formel (exakt):

```
AND(
    NOT(ISBLANK(AssetId)), 
    NOT(ISBLANK(AccountId)),
    Asset.AccountId <> AccountId
)
```

- Fehlerfeld `AssetId`; Meldung: "The selected Asset must be related to the specified Account. Please choose an Asset that belongs to the selected Account."
- Kein Bypass (kein `$Permission`/`$Profile`/`$User`). Greift bei Insert und bei jedem Update, auch beim Lookup-Update-Durchgang, in dem `AssetId` gesetzt wird.
- Folge: Das Asset muss zu diesem Zeitpunkt schon mit demselben `AccountId` existieren. Hat ein Asset keinen Account (Annahme: `Asset.AccountId <> AccountId` wird bei leerem Asset-Account als wahr ausgewertet) oder einen anderen Account, scheitert der Case. Reihenfolge: Assets zuerst mit `AccountId` laden, Cases danach.
- Inaktiv: `Validate_Point_of_Contact` (nur RecordType `Support_DE_RoW`, `$Profile.Name = "System Administrator"` ausgenommen) und `Prevent_Edit_When_SAP_Id_Set` (nur `$Profile.Name <> "System Administrator"`). Beide wirken nicht, solange sie inaktiv bleiben.

### 3.8 Entitlement-Prozesse, Milestones, Workflow-Aktionen

Quelle: `entitlementProcesses/*.xml`, `workflows/Case.workflow-meta.xml`, `milestoneTypes/*`, `settings/Entitlement.settings-meta.xml`.

- Alle Case-Prozesse starten mit `Case.CreatedDate` (`entryStartDateField`). Mit auditgesetztem, historischem `CreatedDate` liegen alle Fristen in der Vergangenheit. Annahme: Salesforce wertet das beim Anlegen sofort als überfällig aus und führt Zeitaktionen aus. Ob für bereits geschlossene Cases überhaupt Milestones erzeugt werden, ist aus dem Quelltext nicht ableitbar (**nicht verifiziert, Pilot nötig**).
- Der Milestone "Kundenvorgang eskalieren" hat in v2/v3/Premium das Eintrittskriterium `Case.Status = New`, hängt also nur an **offenen** neuen Cases. Zeitaktion bei `-1 Minute`: Field Update `ChangePriorityToHigh` (Priority = High, `notifyAssignee=false`).
- **Einziger E-Mail-Bezug:** Im Prozess `entitlement de - premium` hängt am gleichen Milestone zusätzlich der Alert `Send_Escalation_Email` (Gruppe `Support_DE_RoW_Management`, aktuell 2 Mitglieder; Template `Milestone_Escalation_Notification_DE`). Betrifft nur Cases, deren Entitlement diesen Prozess nutzt (18 Entitlements) und die Status "New" haben, also nur Szenario B. Empfänger sind intern.
- `entitlement benelux` / `entitlement de` (v1) haben `Case.IsClosed = true` als Exit-Kriterium; laut Abfrage ist ihnen kein Entitlement zugeordnet.
- `enableMilestoneFeedItem = true`: Milestone-Ereignisse erscheinen im Case-Feed (intern).
- Die 9 Milestone-Validierungs-Flows enthalten keine Aktionen (`actionCalls` = 0), sie werten nur Kriterien aus bzw. schließen den Milestone.

### 3.9 Auto-Response-Regel `Autoresponder`

Aktiv, 8 Regeleinträge (Case-RecordType `Support DE & RoW` bzw. `Support BeNeLux`, je nach `Contact.SC_Language__c` German/English/Dutch/French), Absender `noreply@jk-globalservice.de` bzw. `noreply@jk-benelux.com`, Templates `JKEmailTemplates/Autoresponder_*`. Zwei Einträge ("No Contact") greifen über `Case.CaseNumber notEqual <leer>` auf **alle** Cases des RecordTypes. Die DE-&-RoW-Einträge enthalten zusätzlich `EmailMessage.FromAddress <> no-reply@jkamerica.com`.
- **Annahme (Salesforce-Standardverhalten, nicht im Quelltext der Org sichtbar):** Auto-Response-Regeln laufen bei Email-to-Case/Web-to-Case oder wenn per DML-Option `triggerAutoResponseEmail` gesetzt ist. Ein Bulk-API-Insert über SFDMU setzt diese Option nach meinem Kenntnisstand nicht. Dann würde keine Auto-Response-Mail ausgelöst. Falls doch, gingen E-Mails an die Kontakt-/Web-E-Mail echter Kunden: das wäre **kritisch**. Vor dem Lauf mit einem Piloten prüfen.

### 3.10 Case-Einstellungen, Email-to-Case, Assignment/Escalation

Quelle: `settings/Case.settings-meta.xml`, `settings/EmailAdministration.settings-meta.xml`, `assignmentRules/Case...`, `escalationRules/Case...`.
- Email-to-Case aktiv mit zwei Routing-Adressen (`service@jk-benelux.com` -> Queue `Support_BeNeLux`, RecordType `Support_BeNeLux`; `service@jk-globalservice.de` -> Queue `Support_DE_RoW`, RecordType `Support_DE_RoW`). Wirkt nur auf eingehende Mails, nicht auf API-Inserts.
- `notifyOwnerOnCaseOwnerChange = false`: Kein Hinweis-E-Mail beim Owner-Wechsel (Szenario D). `notifyOwnerOnNewCaseEmail = true`: nur für eingehende Mails. `notifyOwnerOnCaseComment = true` und `notifyContactOnCaseComment = false`: Kommentar-Benachrichtigung geht an den Owner (relevant erst, wenn CaseComments migriert werden).
- `caseAssignRuleCommunity = false`; es gibt keine Case-Assignment-Rule (Metadatendatei leer, Abfrage der Assignment Rules liefert nur "Assign Leads" für Lead) und keine Escalation Rule (Datei leer). `defaultCaseOwner = service_case` (Queue).
- E-Mail-Deliverability-Level (Org-weit "Alle E-Mails" oder "Nur Systemmails") ist über die abgerufenen Metadaten nicht ersichtlich. **Nicht geprüft.**

### 3.11 Restricted Picklists, Status-/Wertelisten (aus Describe, aktive Werte)

**Case** (Describe als CLI-User; RecordType-Beschränkungen siehe unten):
- Standard-Picklists nicht als restricted gekennzeichnet: `Status`: New, Definition, Working, Waiting on Customer, Reopened, Escalated, Dev intern (Gitlab), Dev extern (Jira), Testing, Closed (nur `Closed` ist `closed=true`). `Origin`: Email, Phone, Web. `Priority`: High, Medium, Low. `Type`: Commercial, Internal, Technical Consulting, Technical Problem, Training. `Reason`: User didn't attend training, Complex functionality, Existing problem, Instructions not clear, New problem. Annahme: Standardfelder wie `Status` lehnen unbekannte Werte trotz fehlendem Restricted-Flag in der Praxis ab; Wertemapping vorab prüfen.
- Restricted (Auszug der Felder mit relevanten Quellwerten): `Language` (en_US, de, fr, nl_NL), `Language__c` (English, German, Dutch, French), `CurrencyIsoCode` (EUR, USD), `SC_ProblemCode__c` (01-15, 9997), `Issue_Type__c` (Bug, Request, Idea), `Problem_Source__c` (Salesforce, SAP, BTP Interface), `Zendesk_Case_Origin__c` (Email, Phone, JK Equip., JK Shop, JK Service, Web, Spam), `CS_Ticket_Status__c`, `Resolution_Status__c`, `Closed_Status__c`, `Service_Case_Type__c`, `Service_Case_Reason__c`, `Service_Case_Resolution__c`, `SunLync_*` und `SL*`-Felder, `Waiting_On__c`, `Warranty_Status__c`, `Error_Code__c` u. a. (insgesamt rund 50 restricted Felder; vollständige Werte in `retrieve/describe/Case.json`, Feld `picklistValues`/`restrictedPicklist`). Werte aus der US-Org, die nicht in diesen Listen stehen, führen zu Zeilenfehlern.
- RecordTypes (alle aktiv): `SF_Support`, `Support_BeNeLux` (Standard), `Support_DE_RoW`, `Support_General`, `Support_SunLync`, `Master`. In allen fünf RecordTypes sind Origin, Priority, Reason und Type auf die oben genannten Werte beschränkt (RecordType-Picklistenbeschränkungen werden über die API nicht erzwungen, Annahme). Flows existieren nur für `Support_DE_RoW`, `Support_BeNeLux` und `SF_Support`; `Support_General`, `Support_SunLync` und `Master` haben keine Flow-Automatisierung.
- Pflichtfeld laut Describe: `BusinessHoursId` (nicht nullable, kein Create-Default). Aktive Geschäftszeiten: `BeNeLux`, `JK DE & RoW` (Standard).
- `CreatedDate`, `CreatedById`, `LastModifiedDate`, `LastModifiedById` sind für den Describe-User setzbar; `ClosedDate` ist beim Insert setzbar, nicht beim Update.

**Task:** `Status`: Not Started, In Progress, Completed, Waiting on someone else, Deferred (`Completed` ist `IsClosed`). `Priority`: High, Normal, Low. `Type`: Call, Meeting, Other. Restricted: `CallType` (Internal, Inbound, Outbound), `TaskSubtype` (Task, Email, ListEmail, Cadence, Call, LinkedIn), `CurrencyIsoCode`, Recurrence-Felder, `aircall__Missed_Call_Reason__c`. Keine Pflichtfelder. `CompletedDateTime` ist nicht setzbar (wird vom System gesetzt, Annahme: Zeitpunkt des Inserts).

**Event:** `Type`: Email, Meeting, Other, Call. Restricted: `ShowAs`, `EventSubtype` (nur "Event"), `GroupEventType`, Recurrence-Felder, `CurrencyIsoCode`, `aircall__Missed_Call_Reason__c`. Keine Pflichtfelder.

**Asset:** `Status` nicht restricted (Purchased, Shipped, Installed, Registered, Obsolete); restricted: `CurrencyIsoCode`, `GeocodeAccuracy`, `StateCode`/`CountryCode`. Nur RecordType `Master`. Beim Describe-User ist `CreatedDate` am Asset **nicht** setzbar; für den Lauf-User (Berechtigung `CreateAuditFields` über Permission Set) nicht geprüft, siehe offene Fragen.

### 3.12 Task: `TaskTrigger` (aircall) und Flow `Task_Email_to_Queue_Members`

- **`aircall.TaskTrigger`** (Managed Package, API 65, before/after insert und update): Der Quelltext ist im Paket verborgen und nicht abrufbar. Org-Befund: Klassen `aircall.TaskTriggerHandler`, `aircall.OmnichannelSyncWebhook`, `aircall.AircallLogTriggerHandler`, Remote Site `Aircall_Bridge` (`https://integrations-salesforce.aircall.io`), Objekte `aircall__Aircall_AI__c`, Task-Feld `aircall__Missed_Call_Reason__c`. **Annahme (unbelegt):** Der Trigger synchronisiert Telefon-Tasks mit Aircall und kann dabei Callouts auslösen oder Aircall-Felder auswerten. Ob ein Insert historischer Tasks ohne Aircall-Felder wirkungslos ist, ist nicht verifiziert.
- **Flow `Task_Email_to_Queue_Members`** (Create + Update, `doesRequireRecordChangedToMeetCriteria = true`, Filter `OwnerId StartsWith 00G`): Liest die Mitglieder der Owner-Gruppe, sammelt User und ruft **eine** Aktion `customNotificationAction` (Custom Notification Type `0MLTy000001e7i9OAA`, Titel "eine neue Aufgabe") für diese User auf. Die Beschreibung sagt "send an email", der Flow enthält aber **keine** E-Mail-Aktion (die Variable `emailcollection` wird befüllt, nie verwendet). Wirkung: In-App-/Mobile-Benachrichtigung an interne Queue-Mitglieder. Kein Kunden-/Drittbezug. Greift nur, wenn der Task-Owner eine Gruppe/Queue (Id-Präfix `00G`) ist. Das Task-Feld `OwnerId` verweist laut Describe auf `Group` und `User`.
- Kein Flow und kein Trigger im Quelltext sendet SMS oder RingCentral-Nachrichten. RemoteSites `RingCentral_Platform` und `RingCentral_Webinar_*` existieren, es gibt aber **keinen** aktiven Flow mit "Ring"/"SMS" im API-Namen oder Label und keinen RingCentral-Trigger auf Task.
- **WhoId/WhatId:** Kein Flow und kein lesbarer Trigger reagiert auf Lead, Contact oder Case als `WhoId`/`WhatId` eines Tasks. Eine Statusänderung am Case durch den Task ist im Quelltext nicht vorhanden.

### 3.13 Event: `FSL.TR004_*` und Flow `Event_VisitReport_UpdateLocation`

- **`FSL.TR004_Event_BeforeInsert/BeforeUpdate/BeforeDelete`** (Managed Package Field Service, API 66): Code nicht abrufbar. Aktiv als before insert, after update, after delete. Annahme (unbelegt): Prüfungen/Synchronisation für Field-Service-Termine; Außenwirkung unbekannt.
- **Flow `Event_VisitReport_UpdateLocation`** (Before-Save, nur Create), Filterformel:

```
AND(
   ISBLANK({!$Record.Location}),
    OR(
        CONTAINS({!$Profile.Name}, "JK Sales"),
        CONTAINS({!$Profile.Name}, "JK Marketing"),
        CONTAINS({!$Profile.Name}, "System Admin")
    )
)
```

  Für den Lauf-User (Profil "External System Administrator" enthält "System Admin") ist der Teil wahr. Ist `Location` leer, wird sie aus `BillingCity` des verknüpften Accounts (`WhatId` = 001), der Opportunity/ihres Accounts (006) oder der Kontakt-/Lead-Daten (`WhoId` = 003/00Q, nur wenn `WhatId` leer) befüllt. Reine Datenänderung vor dem Speichern, keine Nachricht.
- Termine in der Vergangenheit lösen keine Erinnerungen aus (Annahme: Standardverhalten). Einladungen entstehen im Standard über Teilnehmer-Datensätze (`EventRelation`); werden nur Event-Datensätze angelegt, sind keine Teilnehmer vorhanden (Annahme). Für `EventRelation`-Migration wäre das separat zu prüfen.

## 4. Nebenwirkungen und Risiken

### 4.1 Antwort auf die Kernfrage: Nachrichten an Kunden/Dritte

| Kanal | Asset | Case | Task | Event |
|---|---|---|---|---|
| E-Mail an Kunden | nein | nein im Quelltext (Auto-Response: Annahme nicht ausgelöst, siehe 3.9) | nein | nein |
| E-Mail intern | nein | ja bedingt: `SF_Support`-Flow bei Status-/Assignee-Änderung; Premium-Milestone-Alert (nur Status New, 18 Entitlements) | nein | nein |
| SMS / RingCentral / Slack / Teams | nein | nein | nein (kein Flow/Trigger gefunden) | nein |
| Callout an Dritte | **ja: SAP CPI (prod) bei jedem Asset-Update** (Annahme: ohne Principal-Zugriff asynchron fehlschlagend) | nein | unbekannt (aircall Managed Trigger, nicht lesbar) | unbekannt (FSL Managed Trigger, nicht lesbar) |
| Platform Events | nein gefunden | nein gefunden | nein gefunden | nein gefunden |
| In-App-Benachrichtigung | nein | Omni-Channel-Routing nur bei Owner = Dispatch-Queue | Custom Notification nur bei Owner = Gruppe | nein |

### 4.2 Bewertung nach Szenario

Skala: unkritisch / kritisch (Lauf nur mit Maßnahmen) / blockiert (Lauf scheitert oder hat unvertretbare Außenwirkung).

| Objekt | A Insert mit Audit-Feldern, überwiegend geschlossen | B Insert offen | C Update nur Lookups | D Update OwnerId (Bulk) |
|---|---|---|---|---|
| **Asset** | **kritisch.** Kein SAP-Call beim Insert. Name > 40 Zeichen wird abgelehnt, Adressfelder werden aus dem Account überschrieben/genullt, Global_Visibility wird ggf. gesetzt. Empfehlung: Name vorab prüfen/kürzen, Adressverlust akzeptieren oder nach dem Lauf anders korrigieren. | n/a (Asset kennt keinen offen/geschlossen-Status; `Status` ist frei) | **blockiert.** Future-Limit/SOQL-Limit bei Chunks > ca. 25-50, außerdem SAP-PATCH an Produktiv-CPI (Annahme: ohne Principal-Zugriff asynchron fehlgeschlagen). Empfehlung: Lookups (`AccountId`, ggf. `ParentId`) schon beim Insert setzen und Updates vermeiden, sonst Lauf unter einem User mit Profil "SAP Integration" (dann kein Callout) oder mit abgestimmtem Bypass. | **blockiert** (gleiche Ursache, jedes Update erzeugt `CHANGEDATA`-Callouts). Empfehlung: OwnerId ebenfalls schon beim Insert setzen. |
| **Case** | **kritisch.** Keine Nachricht im Quelltext. Offene Punkte: Entitlement-/Milestone-Start mit historischem `CreatedDate`, Auto-Response (Annahme nicht ausgelöst), Flows überschreiben Subject (> 40 Zeichen), `Language__c`, `Type` (bei Owner = Dispatch-Queue), Validierungsregel Asset/Account, restricted Picklists. Empfehlung: Pilot mit 200 Cases inkl. Kontrolle von EmailMessageLog/Case-Feed/Milestones, Owner nie auf `Support_DE_RoW`/`Support_BeNeLux` setzen, Wertemapping für restricted Picklists, Asset-Account-Abgleich vorab. | **kritisch (höher).** Zusätzlich: Milestone "Kundenvorgang eskalieren" (Status New) setzt Priority auf High, im Prozess Premium Alert-Mail an `Support_DE_RoW_Management`; `SF_Support`: keine Mails beim Insert (nur Update). Empfehlung: nach Möglichkeit offene Cases erst nach Piloten laden, Entitlement ggf. beim Insert bewusst leer lassen ist per Trigger nicht möglich (Trigger füllt automatisch). | **kritisch.** Keine Nachricht. Risiken: Validierungsregel Asset/Account, `setEntitlement` vergibt jetzt Entitlement (wenn `ContactId` erst im Update kommt), Flows laufen erneut. Empfehlung: `ContactId`/`AccountId`/`AssetId` möglichst beim Insert setzen, Assets vor Cases migrieren, Status im Update nicht ändern (sonst `SF_Support`-Mails). | **unkritisch bis kritisch.** Owner = User: keine Nachricht (`notifyOwnerOnCaseOwnerChange=false`), keine Flow-Reaktion. Owner = Dispatch-Queue: Flow ändert Owner/Type und startet `routeWork`. Empfehlung: Ziel-Owner nur Benutzer oder Sub-Queues. |
| **Task** | **unkritisch mit Vorbehalt.** Kein Flow/Trigger mit Kundennachricht lesbar; `aircall.TaskTrigger` nicht prüfbar. Empfehlung: Pilot (200 Tasks) und danach Prüfung auf Aircall-Fehler/Calls. | **unkritisch mit Vorbehalt** (offene Tasks mit Reminder in der Zukunft würden Erinnerungen an Owner auslösen: Annahme Standardverhalten; Empfehlung `IsReminderSet=false` für Migration). | **unkritisch mit Vorbehalt** (Trigger läuft erneut; Flow nur bei neu erfüllten Kriterien). | **unkritisch.** Owner User: Flow greift nicht. Owner Gruppe: interne Custom Notification. |
| **Event** | **unkritisch mit Vorbehalt** (FSL-Managed-Trigger nicht prüfbar; Flow ändert nur `Location`). Empfehlung: 49 Datensätze, Pilot mit 5. | n/a (Events haben keinen Status) | **unkritisch mit Vorbehalt.** | **unkritisch** (Owner Calendar/User; kein Flow auf Update). |

### 4.3 Technische Risiken (Limits, Locks, Validierung)

- **Asset:** Future-Limit (50) und SOQL-Limit (100) in `SC_AssetToCPI.processRequest` bei jedem Update; `Too many future calls: 51`, `Too many SOQL queries: 101`. Insert ist limit-unkritisch (nur eine SOQL je Trigger-Lauf).
- **Case:** Jeder Flow-`Update Records` auf `$Record` löst die Case-Trigger erneut aus (bis zu vier Re-Runs je Datensatz bei `SC_Case_Trigger`); `setEntitlement` fragt dabei jeweils 1-2 mal ab. Bei 200er-Chunks unkritisch für SOQL, aber CPU-intensiv. Case-Anlage verändert Parent-/Account-Sharing und Entitlement/Milestone-Daten: `UNABLE_TO_LOCK_ROW` bei parallelen Batches auf demselben Account (Annahme, Erfahrungswert): serieller Modus, Datensätze nach Account sortieren.
- **Task/Event:** Keine Limitrisiken im lesbaren Code. Managed-Trigger-Limits (Aircall/FSL) sind nicht bewertbar; Managed-Code verbraucht nach Salesforce-Regeln eigene Namespace-Limits für SOQL/DML, nicht aber für Future/Callouts (Annahme).
- **Bypass-Möglichkeiten (Befund):** Keine der vier Validierungsregeln und kein Flow/Trigger wertet `$Permission.Bypass_Validation_Rule`, ein Custom Setting oder einen Migrationsschalter aus. Der einzige Code-Bypass ist das Profil "SAP Integration" bzw. Nutzertyp AutomatedProcess (nur Asset-SAP-Callouts). Custom Metadata `ProcessFlowMigration` und `EmailMessageMigration` existieren in der Org (EntityDefinition), werden in den gelesenen Flows/Klassen aber nicht verwendet.

### 4.4 Folgerisiko bei später migrierten verwandten Objekten

- `EmailMessage`-Insert: Flow `SC_Case_Reopening` setzt bei eingehender Mail auf einen Case mit Status `Closed` den Status auf `Reopened` (ändert dann auch die Entitlement-/Flow-Logik; `SF_Support`-Mail an Owner bei Statuswechsel). Zusätzlich existiert `SC_EmailMessageTrigger` (nicht ausgewertet).
- `CaseComment`-Insert: Flow `Case_SF_Support_Update_Case` sendet E-Mail an Case-Assignee; Einstellung `notifyOwnerOnCaseComment=true` sendet Mail an Case-Owner.

## 5. Empfehlungen

1. **Asset-Updates vermeiden.** `AccountId` und, soweit möglich, `OwnerId` schon im Insert setzen. Nur `ParentId` (Selbstreferenz) braucht einen Update-Durchgang. Dafür entweder (a) Bypass für `SC_AssetToCPI.processRequest` einführen (z. B. Custom Permission, nur mit Freigabe der Prod-Änderung) oder (b) Update-Lauf mit einem User des Profils "SAP Integration" fahren (dann kein Callout) oder (c) Trigger für das Zeitfenster abstimmen. Ohne eine dieser Maßnahmen Asset-Update-Läufe **nicht starten**.
2. **Asset-Insert:** Name-Länge der ca. 45.000 Datensätze vorab im Quell-Export prüfen (`LEN(Name) > 40`), betroffene Zeilen kürzen. Adressfelder: Verlust beim Insert einplanen. Das Validierungsskript `validate-vr` kann die Regeln gegen die CSV prüfen.
3. **Case-Pilot:** 200 Cases (Mix aus RecordTypes, mit `ContactId`) in einer Prod-Pilotrunde mit internem Test-Kontakt oder Sandbox mit gleicher Konfiguration laden. Prüfen: versendete E-Mails (Setup > E-Mail-Protokoll), `CaseMilestone`, Priority-Änderungen, Subject-Kürzung, Owner-/Type-Änderungen. Wenn eine Sandbox mit gleicher Konfiguration existiert, dort zuerst.
4. **Auto-Response-Regel** (`Autoresponder`) für die Dauer des Laufs deaktivieren lassen oder per Pilot beweisen, dass sie nicht greift. Dasselbe prüfen für Entitlement-Prozess "entitlement de - premium" (nur 18 Entitlements).
5. **Owner:** Case-Owner niemals auf Queue `Support_DE_RoW` oder `Support_BeNeLux` setzen; Ziel-Owner Benutzer oder Sub-Queues.
6. **Case-Werte:** Mapping der US-Werte auf aktive Werte der restricted Picklists und auf `Status`/`Origin`/`Priority`/`Type` anlegen; `Language__c` leer lassen oder nur mit English/German/Dutch/French befüllen.
7. **Assets vor Cases:** Reihenfolge Account -> Contact -> Asset (mit `AccountId`) -> Case (mit `AccountId`, `ContactId`, `AssetId`, wo möglich im Insert). `AssetId.AccountId` muss `Case.AccountId` entsprechen; Zeilen vorab filtern.
8. **Task:** `IsReminderSet = false` für Migrationsdaten (bei offenen Tasks), Owner möglichst User statt Gruppe. Pilot mit 200 Tasks und Kontrolle auf Aircall-Fehler/Callouts (Setup > Apex Jobs, Debug nicht nötig).
9. **Event:** 49 Events mit Pilot (5 Stück), anschließend Rest. Keine `EventRelation`-Datensätze ohne separate Prüfung.
10. **SFDMU-Parameter:** serieller Modus und kleine Batchgröße, wo Updates unvermeidlich sind (Annahme: Parameter wie `bulkApiV1BatchSize`/`concurrencyMode` in `export.json`; bitte gegen die SFDMU-Dokumentation prüfen). Datensätze nach `AccountId` sortieren, um Locks zu verringern.
11. **Status nicht nachträglich ändern:** Case direkt im Endstatus (`Closed`) laden. Statuswechsel im Update lösen `SF_Support`-E-Mails und Flow-Neuberechnungen aus.

## 6. Offene Fragen

1. Was tut der Managed-Trigger `aircall.TaskTrigger` bei Insert/Update (Callouts an `integrations-salesforce.aircall.io`)? Bitte Aircall-Dokumentation/Support oder Pilot mit Apex-Job-Kontrolle.
2. Was tun die Managed-Trigger `FSL.TR004_Event_*`? Bitte FSL-Dokumentation/Pilot.
3. Erzeugt ein Case-Insert im Status Closed Milestones? Löst ein historisches `CreatedDate` Zeitaktionen sofort aus? (Nur per Pilot belegbar.)
4. Setzt SFDMU/Bulk API `triggerAutoResponseEmail` oder `triggerUserEmail`? Annahme nein; per Pilot prüfen.
5. Org-Deliverability-Level (E-Mail-Versand) in Setup prüfen. Falls "Nur Systemmails" oder "Kein Zugriff" wäre die Mailgefahr zusätzlich reduziert; nicht abgefragt.
6. Hat der Lauf-User (über Permission Set Groups wie `JK_Sales_PSG_*`) Zugriff auf den External Credential Principal `SAP_OAuth_Client_Credentials-SAP Client Credentials`? Wenn ja, gehen Asset-Update-Calls tatsächlich an Produktiv-SAP.
7. Ist `CreatedDate`/`CreatedById` auf Asset für den Lauf-User setzbar (Describe als CLI-User: nein)? Vor dem Lauf mit dem Lauf-User prüfen.
8. Welche Case-RecordTypes sollen migriert werden? Je nach RecordType gelten andere Flows (Support_DE_RoW, Support_BeNeLux, SF_Support) oder keine (Support_General, Support_SunLync, Master).
9. Werden `EmailMessage`, `CaseComment`, `EventRelation` später migriert? Dann gelten die Folgerisiken in 4.4.
10. Wird die Zahl der Assets mit Name > 40 Zeichen und der Cases mit Subject > 40 Zeichen vorab ausgewertet?
