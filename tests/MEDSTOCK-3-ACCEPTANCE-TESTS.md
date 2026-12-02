# MEDSTOCK 3.0 acceptance test checklist

Run these tests only against a separate Supabase development project with disposable accounts and sample stock. Record the tester, date, result, and evidence for every case. A passing static CI check is not a substitute for these browser/database tests.

| # | Scenario | Expected result |
|---:|---|---|
| 1 | Create pharmacy from the staff portal | Pharmacy, owner membership and main branch are created in one transaction. |
| 2 | Configure pharmacy visibility and delivery | Public listing and home-delivery setting are saved only by owner/admin. |
| 3 | Add medicine with multiple batches | Each batch retains its own expiry, quantity, purchase and selling prices. |
| 4 | Record opening stock | Batch and matching purchase stock movement are committed together. |
| 5 | Add an expired batch | Batch is quarantined and is not shown in public catalogue or sellable. |
| 6 | Search public pharmacy catalogue | Only public pharmacy medicines with available, non-expired stock are shown. |
| 7 | Submit customer order | Server creates customer, order and items atomically; client prices are ignored. |
| 8 | Retry same order request key | Existing order is returned; duplicate order lines are not created. |
| 9 | Request delivery from pickup-only pharmacy | Request is rejected server-side; pickup remains available. |
| 10 | Accept/reject customer order | Only allowed status transitions are accepted and audited. |
| 11 | Assign a driver from another pharmacy | Assignment is rejected. |
| 12 | Assign an active pharmacy driver | Delivery is created/assigned and appears only in that driver's portal. |
| 13 | Driver attempts arbitrary status transition | Database rejects the transition. |
| 14 | Driver shares location while not assigned | Database rejects the location write. |
| 15 | Customer checks another customer's order | No order or location information is returned. |
| 16 | Enable and stop delivery location sharing | Only authorised manager roles can change the flag; stop takes effect immediately. |
| 17 | Complete delivery with wrong OTP | Delivery remains open. |
| 18 | Complete delivery with correct OTP | Delivery/order are marked delivered and location sharing stops. |
| 19 | Reassign delivery to another driver | Customer tracking never shows the previous driver's last location. |
| 20 | Complete POS sale with valid batch | Invoice, payment, invoice items and stock movement commit together. |
| 21 | Repeat POS sale with same idempotency key | Existing invoice is returned and stock is not deducted twice. |
| 22 | Sell expired/quarantined/insufficient stock | Transaction is rejected without partial stock deduction. |
| 23 | Submit cross-pharmacy branch/customer/batch IDs | Database rejects the transaction. |
| 24 | Sign in with each pharmacy role | RLS limits records and actions to that role and pharmacy. |
| 25 | Test mobile layout, logout and auth redirects | Portals remain usable on mobile; sign-out clears the session; redirects return to the correct portal. |

## Not yet verified

The repository branch has not yet been run against a Supabase development database or browser automation environment. These cases are acceptance criteria, not claims that the tests have passed.

## Additional advanced-operations scenarios

| # | Scenario | Expected result |
|---:|---|---|
| 26 | Create purchase order for a pharmacy-owned supplier and medicine | Order and all lines are created atomically; cross-pharmacy IDs are rejected. |
| 27 | Partially receive a purchase order | Only received quantities increase; batch and purchase movement are recorded; order remains partially received. |
| 28 | Receive a repeated batch number with different expiry or prices | Receipt is rejected; no quantity or purchase movement is changed. |
| 29 | Transfer stock between two branches | Source and destination quantities plus paired transfer movements commit together. |
| 30 | Transfer expired, recalled or insufficient stock | Transfer is rejected without changing either branch. |
| 31 | Create a batch recall | Matching batches become recalled and disappear from sale/catalogue eligibility. |
| 32 | Create and complete a sales return | Return quantity cannot exceed quantity sold; refund is capped at actual payment; restock is recorded only when approved and safe. |
| 33 | Award/redeem loyalty points | Ledger and balance update atomically; redemption cannot make balance negative. |
| 34 | Clock in twice or clock out without an open shift | Duplicate open shift and invalid clock-out are rejected. |
| 35 | Assign and complete a staff reminder | Only the assigned staff member or pharmacy owner/admin can complete it. |
| 36 | Record expense as billing/inventory role | Database rejects the action; only owner/admin can record expenses. |
