Case Migration Job is completed

Run #1:
Total: 42025
Successful: 35494
Failed: 6531 (3108 Assets do not belong to the Account of the Case, 3423 picklist values that do not exist in JK EU Prod)

Pilot with the corrected settings (200 closed Cases):
Total: 200
Successful: 200
Failed: 0

Run #2 (remaining closed Cases):
Total: 6146
Successful: 6143
Failed: 3 (Error Code value is not valid in combination with the Service Case Reason)

The 3 Cases were loaded afterwards with an empty Error Code. The 196 open Cases were loaded separately (pilot with 20, then 176): 196 of 196 successful.

All Cases are migrated except 4 that were created in JK US Prod after the job (42036 of 42040). All Cases have the Record Type "Support General", the Subjects are identical to JK US Prod, the Owners are set (20547 mapped to the matching user, 8691 to the fallback user "US Data Migration", 2971 to the matching queues, 9827 queue Cases to the fallback user).

Notes:
- 3467 Cases are loaded without Asset, because the Asset does not belong to the Account of the Case (validation rule). List: Cases_ohne_Asset_wegen_Account_Abweichung.csv.
- Picklist values that do not exist in JK EU Prod were left empty (decision: reload later).
- The Record Type cannot be set by the migration tool. The Cases were created with the default Record Type and changed to "Support General" in a follow-up step (41637 + 196 + 200 + 3 Cases, 0 failed).
- The Case flow shortens Subjects to 40 characters on insert. 7823 Subjects were restored from JK US Prod.
- No emails, entitlements or milestones were created by the job.

Open:
- Picklist values to reload (decision list is ready, EU values still to be defined).
- Cases of the queues "Customer Support" (9826) and "Support Level 2" (1) have no queue in JK EU Prod, they belong to the fallback user.
- 610 empty lookups (mainly Customer Support Agent), 4 new Cases (delta run).

Task Migration Job is completed (this was by far the most time-consuming object of the three)

Preparation: 2329 Tasks had a creator without a counterpart in JK EU Prod, the fallback list had to be extended and the job simulated again. Pilot with 200 Tasks, then the main job, then two follow-up steps for Owner and for the links to Accounts, Contacts, Leads, Cases and other records. The Task job needed the most time and effort because of its size (49238 records), the follow-up steps and the row lock conflicts.

Pilot (200 Tasks):
Total: 200
Successful: 200
Failed: 0

Run #1:
Total: 49037
Successful: 49034
Failed: 3 (recurring Tasks cannot be created, duplicate trace value)

Follow-up Owner:
Total: 49234
Successful: 49234
Failed: 0

Follow-up links (Who/What), Pass 1:
Total: 47638
Successful: 44438
Failed: 3200 (row lock conflicts)

Follow-up links (Who/What), Pass 2 (only the failed ones):
Total: 3200
Successful: 3200
Failed: 0

49234 of 49238 Tasks are migrated (the 3 recurring Tasks were left out as decided, 1 Task was created in JK US Prod after the job). All checked fields (Subject, Due Date, Status, Priority, Description, Type, Call data, Reminder, Subtype, Creator) match JK US Prod. All 47638 links are set as in JK US Prod.

Notes:
- 598 Tasks are linked to List Emails and 3 to Campaigns in JK US Prod. These records are not migrated, so these Tasks stay without link. 30 more links could not be set because the target record does not exist in JK EU Prod (for example converted Leads).
- 2328 Tasks have the fallback user "US Data Migration" as creator.

Open:
- 1 new Task (delta run).

Event Migration Job is completed

Run #1:
Total: 49
Successful: 49
Failed: 0

Follow-up Owner: 49 of 49 successful. Follow-up links (Who/What): 6 of 6 successful.

All 49 Events are migrated, all checked fields match JK US Prod (Subject, Location, Start, End, Duration, Description, Type, Private, Show As). The creators are the original users.

Order Line Item Migration Job 2024 is completed

Run #1:
Total: 88045
Successful: 31485
Failed: 56560 (row lock conflicts and products missing)

Run #2:
Total: 56560
Successful: 34450
Failed: 22110 (row lock conflicts and products missing)

Run #3:
Total: 22110
Successful: 11913
Failed: 10197 (Product missing in JK EU Prod)

Order Line Item Migration Job 2023 is completed

Run #1:
Total: 87274
Successful: 33433
Failed: 53841 (row lock conflicts and products missing)

Run #2:
Total: 53841
Successful: 33471
Failed: 20370 (row lock conflicts and products missing)

Run #3:
Total: 20370
Successful: 5740
Failed: 14630 (Product missing in JK EU Prod)

Order Line Item Migration Job 2022 is completed

Run #1:
Total: 78335
Successful: 35382
Failed: 42953 (row lock conflicts and products missing)

Run #2:
Total: 42953
Successful: 28319
Failed: 14634 (row lock conflicts and products missing)

Run #3:
Total: 14634
Successful: 946
Failed: 13688 (Product missing in JK EU Prod)

Order Line Item Migration Job 2021 is completed

Run #1:
Total: 61880
Successful: 33520
Failed: 28360 (row lock conflicts and products missing)

Run #2:
Total: 28360
Successful: 18813
Failed: 9547 (Product missing in JK EU Prod)

Order Line Item Migration Job 2020 is completed

Run #1:
Total: 64737
Successful: 25598
Failed: 39139 (row lock conflicts and products missing)

Run #2:
Total: 39139
Successful: 6335
Failed: 32804 (Product missing in JK EU Prod)

Result for the five blocks: 299405 Order Line Items migrated (2024: 77848, 2023: 72644, 2022: 64647, 2021: 52333, 2020: 31933), including 6268 with a negative quantity. All values match JK US Prod (quantity, price, dates, description, SAP fields, invoiced product). 80866 Line Items are not migrated because the Product is not in JK EU Prod yet (2024: 10197, 2023: 14630, 2022: 13688, 2021: 9547, 2020: 32804, where 450 products are missing). The row lock conflicts come from the rollup summaries on Order Line Item and are solved by running the blocks several times.

After the Line Items, the Order job was run for 2020 to 2024 (103201 Orders, 0 failed) to restore the summary fields on the Order (Sales Order Amount, Effective Total Cost, Order Level Discount, Total of Discountable Item). All four fields match JK US Prod. The Total Amount differs on 13175 Orders because of the missing Line Items.

Open:
- Products: 2133 US products are not in JK EU Prod yet (decision pending). They cause the missing Line Items of all years. After the decision the missing Line Items can be loaded with one more run per year and the Order job has to be repeated for the affected years.
