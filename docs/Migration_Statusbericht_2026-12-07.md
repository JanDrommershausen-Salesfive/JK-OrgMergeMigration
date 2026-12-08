Lead Migration Job is completed

Run #1:
Total: 4470
Successful: 3397
Failed: 1073 (converted Leads in JK US Prod – Salesforce does not allow creating a converted Lead without a converted Account)

Owners could not be set during the job (Lead Owner is polymorphic: User/Queue), so I set them in a follow-up step via Bulk API: 3397 of 3397 successful (2439 mapped to the matching EU user, 958 to the fallback user "US Data Migration").
Also corrected the Currency of the 3397 Leads from EUR to USD and cleaned up 63 Leads with Industry "Others" (value does not exist in JK EU Prod).

Pricebook Migration Job is completed

Total: 24 (non-standard Pricebooks)
Successful: 24
Failed: 0

The Standard Price Book in JK EU Prod now carries the trace ID of the US Standard Price Book.

Product Migration is completed

Product2 was not migrated with the Job (it would overwrite SAP master data). Instead:
- 4070 of 6284 US Products were mapped to the existing USD variants in JK EU Prod (match by Product Code and USD; only the trace ID was written, no other field changed, verified against a snapshot)
- 81 Products used in Opportunity/Quote Line Items were created as new USD Products (3 as a test, then 78): 81 of 81 successful
- 2133 US Products are not yet handled (not needed for the Opportunity Line Items, decision pending for the Order Items)

PricebookEntry Migration Job (partially completed)

Run #1:
Total: 27453
Successful: 19542
Failed: 7911 (2599 Product missing in EU, 2799 already existing SAP Standard entries, 2513 row lock conflicts)

For the 2799 existing SAP Standard entries I set only the trace ID (no price changed, checked 2799 of 2799 against a snapshot).

Run #2 (non-standard Pricebooks only):
Total: 2682
Successful: 1675
Failed: 1007 (Product missing in EU)

Opportunity Migration Job is completed

Total: 8282
Successful: 8282
Failed: 0

Amounts, close dates, names and owners match the source (checked per record). 926 Opportunities still need the Synced Quote link, this follows after the Quotes.

Opportunity Line Item Migration Job is completed 🎉

Run #1:
Total: 3137
Successful: 2632
Failed: 505 (Pricebook Entries that were already inactive in JK US Prod)

Run #2:
Total: 505
Successful: 500
Failed: 5 (3 inactive SAP Standard entries)

Run #3:
Total: 5
Successful: 5
Failed: 0

For the reruns I temporarily activated the affected Pricebook Entries (list in a CSV, they will be deactivated again at the end). All 3137 Line Items are migrated, Opportunity amounts match the source.

Open:
- Pricebook Entries: 838 US Standard entries (Product exists in EU) still need their trace ID, 2599 entries wait for the missing Products.
- Next: Quote, Quote Line Items, then the Synced Quote update for the Opportunities.
