# Go-Live Runbook: Account und Contact (US-Prod → EU-Prod)

Stand: 2026-12-03 · Branch: `feature/ET-golive-account-contact` (von `origin/main` @ `ea5eca4`, enthält Account PR #11 und Contact PR #9)

Files (`160_ContentVersion`) sind nicht Teil dieses Laufs: Die Config dort ist nur ein Entwurf (Metadaten, kein `VersionData`, kein `ContentDocumentLink`), siehe To-Do T21/T22 in `Mappings/Migration_Procedure_Update_2026-11-20.xlsx`.

## 1. Stand der Jobs

| Job | Datei | Inhalt | Letzter Lauf (Fullcopy) |
|---|---|---|---|
| `010_Account` | `export.json`, `ValueMapping.csv` (174 Zeilen) | Upsert auf `AccountCrossOrgTraceID__c`, Owner/CreatedBy über `old_US_SF_ID__c`, Audit-Felder, Industry 0010/0030/0040/0120, State-Integration-Values (DB, PUE, JAL), `CurrencyIsoCode` = USD | 2026-11-11, 18.946/18.946 ohne Fehler |
| `020_Contact` | `export.json`, `ValueMapping.csv` (80 Zeilen) | Upsert auf `ContactCrossOrgTraceID__c`, Account über `AccountCrossOrgTraceID__c`, Owner/CreatedBy über `old_US_SF_ID__c` mit Fallback-User "US Data Migration" (`005Dn000008FyWS`), MailingState BS → BCS | 2026-11-11, 11.092/11.092 ohne Fehler |

`#N/A` in `ValueMapping.csv` (Industry Other/Others, Devoted_Price_List__c Level 1/2) ist der SFDMU-Nullwert, kein Excel-Fehler. Die Felder werden geleert.

Quelle heute: 19.011 Accounts, 11.240 Contacts.

## 2. Vorbereitung EU-Prod (vor dem ersten Live-Lauf)

Alles, was im Fullcopy vor dem fehlerfreien Lauf eingerichtet war, muss in Prod genauso stehen. `scripts/golive/preflight.py` prüft das lesend.

1. **Login** (Alias frei wählbar, hier `jk-eu-production`):
   `sf org login web --alias jk-eu-production --instance-url https://jk-group.my.salesforce.com`
   (Domain abgeleitet aus `jk-group--fullcopy`, bitte prüfen; sonst `https://login.salesforce.com`.) Alternativ in Migration Studio über "Neue Org anmelden" → Produktion.
2. **Migrationsuser in Prod** braucht: API Enabled, *Set Audit Fields upon Record Creation*, *Update Records with Inactive Owners*, Lesen/Bearbeiten auf alle Felder beider Jobs (im Fullcopy waren 22 Contact-Felder per FLS unsichtbar, gelöst über `Temp_FieldCheck_Read`).
3. **Org-Einstellungen**: "Enable Set Audit Fields upon Record Creation and Update Records with Inactive Owners" (Setup → User Interface).
4. **Users**: Alle US-Owner und -Ersteller brauchen in Prod einen User mit `old_US_SF_ID__c` (im Fullcopy 115 User, 9 aktiv), dazu der Fallback-User "US Data Migration".
5. **Duplicate Rules** `Standard_Account_Duplicate_Rule` und `Standard_Contact_Duplicate_Rule` für den Lauf deaktivieren. Der erste Fullcopy-Lauf scheiterte sonst mit 199 bzw. 1.846 `DUPLICATES_DETECTED`.
6. **State/Country Integration Values**: MX Jalisco = JAL, Puebla = PUE, Baja California Sur = BCS, IE Dublin = DB.
7. **Währung USD** aktiv.
8. **Automationen abstimmen** (mit Tech Lead/Kunde, vor allem Seiteneffekte in Prod): Flows `Account_assign_Entitlement_on_new_changed_Accounts`, `B2B_Account_AI_*` (Buyer Accounts/Buyer Groups), `SalesC_Account_Trigger`, `SalesC_Contact_SAPRelevantFalse`, Trigger `SC_ContactTrigger`. Klären, ob eine SAP-Schnittstelle auf neue Accounts reagiert.

Danach:

```
python3 scripts/golive/preflight.py --source jk-us-production --target jk-eu-production
```

Erwartung: 0 Fehler. Warnungen zu inaktiven Ownern sind ok, wenn die Rechte aus Schritt 2 vorhanden sind. Warnungen zu Ownership "Corporate"/"Franchise" sind ok (unrestricted Picklist, im Fullcopy genauso). "haben schon eine TraceID" muss in Prod 0 sein.

## 3. Migration Studio auf EU-Prod umstellen

Studio sperrt Produktivorgs als Ziel. Seit diesem Branch gibt es dafür eine bewusste Freigabe in `migration.project.json` (lokal, nicht im Git):

1. Org-ID holen: `sf org display -o jk-eu-production` → `Org Id`.
2. In `migration.project.json` von Hand ergänzen: `"allowedProductionTargetOrgIds": ["<EU-Prod-Org-ID>"]`. `protectedOrgIds` behält die US-Prod-ID `00DDn000006CppDMAS`.
3. `npm run studio`, dann "Orgs auswählen": Quelle `jk-us-production`, Ziel `jk-eu-production`. Nur genau diese Produktivorg ist als Ziel wählbar. Die Bestätigung zeigt einen roten Produktiv-Hinweis.
4. Optional `"name"` in `migration.project.json` auf "jk-us-production → jk-eu-production" ändern. Der alte Name nennt noch CDEV5.

Der Org Cleaner (Löschen) bleibt für Prod gesperrt. Ein Rollback geht nur von Hand, zum Beispiel per Bulk Delete auf `…CrossOrgTraceID__c != null`.

## 4. Ablauf am Go-Live

1. Branch `feature/ET-golive-account-contact` ausgecheckt, `git status` sauber in `sfdmu/010_Account` und `sfdmu/020_Contact`.
2. Preflight gegen Prod: 0 Fehler.
3. **010_Account**: Simulation, dann Live (Fullcopy ca. 10 Min.).
4. Prüfen: `SELECT COUNT() FROM Account WHERE AccountCrossOrgTraceID__c != null` ≈ Quellanzahl. Fehler-CSV im Ergebnis-Tab durchsehen.
5. **020_Contact** erst nach erfolgreichem Account-Lauf: Simulation, dann Live (ca. 6 Min.). Contacts ohne migrierten Account landen sonst in `MissingParentRecordsReport.csv`.
6. Prüfen: TraceID-Zählung Contact, Stichproben (Owner, CreatedDate, State/Country, Industry).
7. Duplicate Rules wieder aktivieren.
8. Ergebnis in `Mappings/Migration_Procedure_Update_*.xlsx` nachtragen.

## 5. Offene Punkte

- Freigabe Automationen/SAP-Seiteneffekte in Prod (Schritt 2.8).
- Delta: Zwischen Go-Live und Abschaltung der US-Org neu angelegte Datensätze. Die Jobs sind Upserts auf TraceID, ein zweiter Lauf ist also wiederholbar.
- Orphan-Contact Louis Mazzuca (T15) betrifft nur Fullcopy, nicht Prod.
