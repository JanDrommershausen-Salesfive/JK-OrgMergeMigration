Asset Migration Job is completed

Run #1:
Total: 45331
Successful: 45331
Failed: 0

Run #2:
Nothing left to insert (all 45331 Assets already exist), only the update pass of the job was repeated. It failed again as described below, no data was changed.

All 45331 Assets are migrated (currency USD, Owner, Account and Contact as in JK US Prod). Serial number, install/purchase date, quantity, price and status match the source.

Notes:
- Asset Names longer than 40 characters (9888 Assets) are not allowed in JK EU Prod (validation rule, SAP limit). They were shortened to 40 characters and the full name was added to the Description ("Originalname: ...").
- 10617 Assets are migrated without Product, because 397 products are not in JK EU Prod yet (decision pending).
- The existing Asset trigger replaces the address of about 975 Assets with the shipping address of the Account on insert.
- The update pass of the job failed for all Assets with "Too many future calls: 51". The Asset trigger sends a CHANGEDATA message to SAP on every Asset update, so the whole update was rolled back. I checked the Apex jobs: the migration user did not send anything to SAP (the three SAP transfers in that time frame were triggered by field service users). To be safe the Asset job must not be run again, and Assets should only be changed by an user with the SAP Integration profile.

Open:
- Product link for the 10617 Assets (needs an update by a SAP Integration user, or re-creating these Assets after the product decision).
