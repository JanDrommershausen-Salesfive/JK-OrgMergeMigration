# Case: Automation bei Insert als Support_BeNeLux und Umstellung auf Support_General

Stand: 2026-12-07. Reine Auswertung des bereits abgerufenen Quelltexts und der Org-Abfragen unter [`retrieve/`](retrieve/) (Basis: [`Automatisierung_Auswertung.md`](Automatisierung_Auswertung.md)). Nichts deployed, nichts in Orgs geschrieben, kein neuer Retrieve nötig.
Lauf-User: `salesfive.devops@jk-group.net`, Profil "External System Administrator"; Standard-RT `Support_BeNeLux`, `Support_General` ist für ihn laut Describe **nicht verfügbar**.

Kennzeichnung: **Annahme** = nicht im Quelltext belegt (Salesforce-Standardverhalten oder Managed-Code), vor dem Lauf per Pilot prüfen.

## 1. Befund im Überblick

- Der RT steuert nur zwei Dinge: den Flow `SC_Benelux_Case_Trigger` (Filter `RecordType.DeveloperName = "Support_BeNeLux"`) und die Auswahl in `SC_Case_Trigger`/Auto-Response (je RT). Für `Support_General` existiert **keine** Automatisierung.
- Alles andere (Apex-Trigger `SC_CaseTrigger`, Entitlement-Prozesse, Validierungsregel, Email-Settings) ist **RT-unabhängig** und läuft bei Insert und bei jedem Update, also auch beim RT-Wechsel.
- RT-Definitionen `Support_BeNeLux` und `Support_General` sind bis auf Label, Beschreibung und `default` **identisch**: gleicher Business Process "BeNeLux" (gleiche Status-Werte) und gleiche Picklist-Werte für Origin, Priority, Reason, Type (`diff` der beiden Metadaten-Dateien).
- Der Flow läuft beim **Insert** (ISNEW) und verändert dabei Daten, die **nach dem Wechsel auf General bestehen bleiben** (Details unten). Das ist der eigentliche Nachteil der Zwei-Schritt-Methode, nicht Mails oder Callouts.

## 2. Tabelle je Szenario

Legende: ja = wird ausgelöst, nein = nicht, (A) = Annahme.

| Komponente | (a) Insert geschlossen, RT BeNeLux | (b) Insert offen, RT BeNeLux | (c) Update RT BeNeLux -> General |
|---|---|---|---|
| Flow `SC_Benelux_Case_Trigger` (After-Save, Create+Update, Filter RT = Support_BeNeLux, ohne Status-/IsClosed-Kriterium) | **ja.** Create-Pfad: `Global_Visibility__c = true` (wenn Account global sichtbar); Subject > 40 Zeichen: `SC_Original_Subject__c = Subject` (überschreibt migrierten Wert) und `Subject = LEFT(Subject,40)`; `Language__c` wird gesetzt, wenn leer (Kontaktsprache, sonst "English"). Owner/Type/`routeWork` nur, wenn Owner = Queue `Support_BeNeLux`. Mehrere `Update Records` auf `$Record` = Trigger-Re-Runs | **ja**, identisch wie (a) | **nein.** Der Filter wird gegen den neuen RT-Wert ausgewertet, `Support_General` passt nicht. Keine Daten werden zurückgesetzt |
| Flow `SC_Case_Trigger` (RT Support_DE_RoW) | nein | nein | nein |
| Flow `Case_SF_Support_Email_Notifications` (RT SF_Support, nur Update, Statuswechsel/Assignee) | nein | nein | nein (nur RT SF_Support) |
| Apex `SC_CaseTrigger` / `SC_CaseTriggerHandler.setEntitlement` (before insert + before update, RT-unabhängig) | **ja.** Setzt `EntitlementId`, wenn leer und Kontakt/Account ein Entitlement mit StartDate <= heute hat (erster Treffer). Kein Callout, kein DML, keine Mail | **ja**, identisch | **ja** (before update), setzt nur, wenn `EntitlementId` noch leer; sonst keine Wirkung |
| Entitlement-/Milestone-Prozesse (v2, v3, Premium, Benelux v2; Start `Case.CreatedDate`; hängen am Entitlement, **nicht am RT**) | Wenn `EntitlementId` gesetzt: Prozess startet mit historischem `CreatedDate`. Milestone "Kundenvorgang eskalieren" nur bei Status = New, also bei geschlossenen Cases nicht. Ob für Closed-Cases überhaupt Milestones angelegt werden: **nicht verifiziert, Pilot** | Milestone "Kundenvorgang eskalieren" (Status New): Zeitaktion setzt `Priority = High` (Field Update `ChangePriorityToHigh`, `notifyAssignee=false`). Nur Prozess "entitlement de - premium" (18 Entitlements): zusätzlich Alert `Send_Escalation_Email` an Gruppe `Support_DE_RoW_Management` (intern, Template `Milestone_Escalation_Notification_DE`) | **nein, kein Neustart** (RT ist kein Kriterium; Prozess läuft weiter bzw. ist schon beendet). Falls erst jetzt ein Entitlement gesetzt wird (siehe `setEntitlement`), startet ein Prozess jetzt |
| Workflow-Regeln / Outbound Messages | keine vorhanden. Workflow Field Update und Alert hängen nur an Milestone-Zeitaktionen (siehe oben) | wie links | keine |
| Assignment Rules / Escalation Rules (Case) | keine vorhanden (Dateien leer); `keepRecordTypeOnAssignmentRule=true` irrelevant | keine | keine |
| Auto-Response-Regel `Autoresponder` (8 Einträge, je RT BeNeLux/DE&RoW; Absender `noreply@jk-benelux.com`) | **Mail an Kunden möglich, falls ausgelöst.** Greift laut Salesforce-Standard nur bei Web/Email-to-Case oder DML-Option `triggerAutoResponseEmail` (A: SFDMU/Bulk API setzt sie nicht). Zwei "No Contact"-Einträge treffen alle BeNeLux-Cases | wie (a) | nein (läuft nur bei Case-**Erstellung**; General hat keine Einträge) |
| Email-to-Case, Owner-/Kommentar-Benachrichtigung | nein (nur eingehende Mails; `notifyOwnerOnCaseOwnerChange=false`) | nein | nein |
| E-Mail-Alerts an Kunden | keine im Quelltext | keine | keine |
| Callouts (SAP CPI, Zendesk o. ä.) | **keine** auf Case: `SC_CaseTriggerHandler` ohne Callout; `SC_CaseToCPI` ist nicht in `SC_CaseTrigger` eingebunden (nur der Asset-Trigger legt bei Adressänderung selbst Cases an). Zendesk-Felder sind nur Daten | keine | keine |
| Omni-Channel `routeWork` (Flow) | nur wenn Owner = Queue `Support_BeNeLux`; sonst nein (intern) | wie (a) | nein |
| Validierungsregel `Ensure_Asset_Belongs_To_Account` (aktiv, kein Bypass, Insert + Update, RT-unabhängig) | ja: Asset und Case-Account müssen übereinstimmen | ja | **ja**, läuft erneut auf dem gesamten Datensatz. Cases, die den Insert bestanden haben, bestehen sie auch hier, außer Asset/Account wurden zwischenzeitlich geändert |
| Validierungsregeln `Validate_Point_of_Contact`, `Prevent_Edit_When_SAP_Id_Set` | inaktiv | inaktiv | inaktiv |
| Managed/FSL/Aircall-Trigger auf Case | keine Case-Trigger gefunden (nur SC_CaseTrigger) | wie (a) | wie (a) |

## 3. Was bei der Zwei-Schritt-Methode verändert wird

Mail an Kunden oder externe Systeme: **nach Quelltext in keinem der drei Szenarien**. Einzige Restunsicherheit ist die Auto-Response-Regel (A: nicht ausgelöst bei Bulk API), die sich per Pilot beweisen lässt.

Daten-Überschreibungen im Insert-Schritt (Flow BeNeLux), die der Wechsel auf General **nicht** rückgängig macht:

1. `Subject` wird bei > 40 Zeichen auf 40 gekürzt, `SC_Original_Subject__c` wird mit dem langen Betreff überschrieben (Direkt-Insert als General würde das nicht tun).
2. `Language__c` wird, wenn leer, auf Kontaktsprache oder "English" gesetzt (bei General fiele der "English"-Fallback weg).
3. `Global_Visibility__c = true`, wenn der Account global sichtbar ist (Flow `SC_Case_Trigger` für DE&RoW macht dasselbe; für General entfiele es).
4. Owner, `Type` und Omni-Channel-Routing: nur, wenn Owner = Queue `Support_BeNeLux`. Mit Owner = Benutzer (Standard bei den Migrationsdaten) passiert nichts.
5. Entitlement (`setEntitlement`): wird in beiden Varianten gesetzt, RT-unabhängig.

Hinweis zur Case-Anzahl: 42.000 Cases = 42.000 zusätzliche Updates. Jeder Update-Lauf wertet Trigger/Flows/Validierung erneut aus und erzeugt zusätzliche Last. `UNABLE_TO_LOCK_ROW` bei parallelen Chargen auf demselben Account möglich (A), seriell und nach Account sortiert fahren.

## 4. Mögliche Fehler beim Wechsel Support_BeNeLux -> Support_General

| Risiko | Bewertung |
|---|---|
| **Verfügbarkeit des RT für den Lauf-User** | **Größtes Risiko.** Beim Describe ist `Support_General` für den User `available = false`. Die API erlaubt das Setzen eines für das Profil nicht verfügbaren RT in der Regel nicht (A: Fehler wie `INVALID_CROSS_REFERENCE_KEY`). Vor dem Lauf `Support_General` (und `Support_SunLync`) dem Profil/Permission Set des Lauf-Users zuweisen (Org-Änderung, nur mit Freigabe) oder Pilot mit 5 Cases |
| Pflichtfelder | Keine RT-abhängigen. Describe: einziges Pflichtfeld ist `BusinessHoursId` (kein Create-Default, wird beim Insert durch den Default gefüllt) und gilt für alle RT. Layout-Pflichtfelder wirken über die API nicht |
| Restricted Picklists / Werte-Listen je RT | Origin, Priority, Reason, Type: identische Wertelisten in BeNeLux und General. Status: gleicher Business Process "BeNeLux". RT-Picklist-Beschränkungen werden über die API ohnehin nicht erzwungen (A). Restricted Felder (`Language__c`, `Zendesk_Case_Origin__c`, SunLync/Service-Felder) prüfen den Wert gegen die Feld-Definition, nicht den RT: kein neues Risiko beim Wechsel, aber bestehende Wertprobleme (ca. 3.450 Cases laut Befund) scheitern schon beim Insert |
| Page-Layout | Zuordnung RT/Profil wirkt nicht in der API |
| Validierungsregeln | Nur `Ensure_Asset_Belongs_To_Account` aktiv und RT-unabhängig; kein RT-bezogenes Kriterium |
| Flows | `SC_Benelux_Case_Trigger` läuft nach dem Wechsel nicht mehr. Wird dadurch beim Update kein Fehler erzeugt |
| Business Process (Status) | gleicher Prozess, kein Statusproblem. `Support_SunLync` hat ebenfalls Business Process "BeNeLux"; Wechsel auf SunLync gleichfalls unkritisch |
| `ClosedDate` | Ist nur beim Insert setzbar; im RT-Update-Schritt nicht mitschicken |

## 5. Fazit und Empfehlung

- **Die Zwei-Schritt-Methode (BeNeLux, dann General) ist hinsichtlich Mail und externen Systemen nach Quelltext unkritisch**: kein Callout, keine Kundenmail, keine Assignment-/Escalation-Rule, keine Workflow-Mail beim Insert. Geschlossene Cases (a) sind noch unkritischer als offene (b) (kein Milestone "Kundenvorgang eskalieren", keine Prioritätsänderung).
- **Nachteil sind die ungewollten Datenänderungen durch `SC_Benelux_Case_Trigger`** (Subject-Kürzung und Überschreiben von `SC_Original_Subject__c`, `Language__c`-Fallback "English", `Global_Visibility__c`), die beim Direkt-Insert als General nicht entstünden. Außerdem 42.000 zusätzliche Updates mit Re-Runs.
- **Besser vermeiden, wenn möglich:** Den RT direkt beim Insert als `Support_General` (bzw. `Support_SunLync`) setzen. Voraussetzung ist, den RT für den Lauf-User verfügbar zu machen (Profil/Permission Set, Org-Änderung mit Freigabe). Das beseitigt die Zwei-Schritt-Update-Last und die Flow-Überschreibungen. Es müsste dann nur Entitlement-Zuweisung (RT-unabhängig) bedacht werden.
- **Wenn die Zwei-Schritt-Methode bleibt:** (1) Pilot mit ca. 200 Cases (Mix aus offen/geschlossen, mit Kontakt und Entitlement) und prüfen: E-Mail-Protokoll, `CaseMilestone`, Priority, Subject/`SC_Original_Subject__c`, `Language__c`; (2) Owner nie auf die Queue `Support_BeNeLux` setzen (sonst Owner-/Type-Änderung und `routeWork`); (3) beim RT-Update nur `Id` und `RecordTypeId` senden, damit nichts überschrieben wird; (4) Subject-Original nachträglich aus der Quelle korrigieren, wenn der Langtext erhalten bleiben soll (Update-Lauf auf `Support_General`, dort läuft kein Flow); (5) seriell, nach Account sortiert; (6) die 839 offenen Cases separat und nach den geschlossenen laden, weil bei Status New die Milestone-Priorisierung und (Premium-Entitlement) ein interner Alert greifen kann; (7) `Autoresponder` für die Dauer des Laufs deaktivieren lassen oder per Pilot belegen, dass er nicht greift.
- **Nicht belegt (Pilot nötig):** Auto-Response bei Bulk API, Milestone-Erzeugung bei Closed-Cases mit historischem `CreatedDate`, Verfügbarkeit von `Support_General` für den Lauf-User per API, E-Mail-Deliverability-Level der Org.
