Quote Migration Job is completed

Run #1:
Total: 1513
Successful: 1507
Failed: 6 (invalid State values on the Quote address: Chihuahua (Mexico), "Jal." and spelled-out "Wisconsin"/"Ohio")

Run #2:
Total: 6
Successful: 3
Failed: 3 (State value for Chihuahua (Mexico) was not accepted)

Run #3:
Total: 3
Successful: 3
Failed: 0

The address fixes from JOM-125 (126 Quotes with invalid Country/State) were applied during the migration, JK US Prod was not changed. The State of Chihuahua has to be sent as "CHI" (the integration value of the State picklist in JK EU Prod).
All 1513 Quotes are migrated, Quote totals match the source. 219 Quotes were set to the fallback owner "US Data Migration". The owners of the remaining 1294 Quotes will be set after the permission sets are assigned (the new owners need read access to Quote). For this I enabled "Enable Quotes Without Parent Opportunities" for 38 seconds and set it back to off (verified).

Quote Line Item Migration Job is completed

Run #1:
Total: 3450
Successful: 3450
Failed: 0

Pricebook Entries that were inactive were activated before the run (will be deactivated again after DM on Opp / Quote / Order Line items). All 3450 Quote Line Items match the source (quantity, price, discount, description).

Opportunity - Synced Quote update (done after the Quote Line Items)

Run #1:
Total: 926
Successful: 695
Failed: 231 (199 Quotes with inactive products, 32 Quotes on the inactive Pricebook "Special [NASH-2024] Equip. Price Book")

Run #2 (Pricebook activated temporarily):
Total: 231
Successful: 10
Failed: 221 (inactive products on the Quote Line Items)

Opportunity Line Items, Opportunity amounts and Quote totals did not change. The remaining 221 Opportunities stay without the Synced Quote link, because product (de)activation is only allowed for SAP (validation rule B2B_Active). All Quotes and Line Items are migrated. The Pricebook was deactivated again.

Order Migration Job is completed

Run #1:
Total: 148057
Successful: 148057
Failed: 0

All Orders are migrated with Status "Draft" (Orders are never activated, that would trigger the SAP transfer). Currency USD, Standard Price Book, creators and all checked fields (dates, PO number, SAP order number, totals) match the source. The owners will be set after the permission sets are assigned (for 55% of the Orders the new owner has no read access to Order yet), until then all Orders belong to the migration user.

Order Line Item Migration Job 2026 is completed

Run #1:
Total: 77183
Successful: 27201
Failed: 49982 (47832 row lock conflicts, 2150 Product / Pricebook Entry missing)

Run #2:
Total: 49982
Successful: 36379
Failed: 13603 (10366 row lock conflicts, 3237 Product / Pricebook Entry missing)

Run #3:
Total: 13603
Successful: 9887
Failed: 3716 (Product missing in JK EU Prod)

Order Line Item Migration Job 2025 is completed

Run #1:
Total: 90507
Successful: 30357
Failed: 60150 (55594 row lock conflicts, 4556 Product / Pricebook Entry missing)

Run #2:
Total: 60150
Successful: 33066
Failed: 27084 (20598 row lock conflicts, 6486 Product / Pricebook Entry missing)

Run #3:
Total: 27084
Successful: 19413
Failed: 7671 (Product missing in JK EU Prod)

Result for the two blocks: 156303 Order Line Items migrated (2026: 73467, 2025: 82836), all values match the source. The row lock conflicts come from the rollup summaries on Order Line Item and are solved by running the block several times. Line Items on inactive Pricebook Entries did not need an activation.
Not migrated yet: 11957 Line Items with a negative quantity in total over all years (2026: 1183, 2025: 1596), because "Enable Negative Quantities" is off in JK EU Prod. The blocks 2020 to 2024 (380179 Line Items) follow next.
The rollup summaries overwrite the summary fields on the Order (Sales Order Amount, Effective Total Cost, Order Level Discount, Total of Discountable Item). The Order job will be repeated at the end to restore them.

Open:
- Products: 2133 US products are not in JK EU Prod yet (decision pending), this causes the 3716 + 7671 Line Items without product and 2599 missing Pricebook Entries.
- Owners of Quotes (1294) and Orders (148057) after the permission set assignment.
- Order Line Items 2020 to 2024, negative quantities after the setting is switched on, then the Order job once more.
- Asset (ready to start), Case (record type and picklist decisions open), Task and Event (waiting for the deployment of the trace field).
- At the end: deactivate the temporarily activated Pricebook Entries (142) and reset the currency of the migration user.
