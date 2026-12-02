# MEDSTOCK 3.0 — Development setup

This is a development branch for the full MEDSTOCK 3.0 build. It does **not** replace the current live pharmacy workspace and does not change the GitHub Pages publishing branch.

## Application entry points

- `index.html` — existing pharmacy workspace. It still uses the legacy anonymous-user `medstock_workspace` JSONB model.
- `admin.html` — new normalized pharmacy operations portal: pharmacy setup, public/delivery settings, batch intake, customer order review, driver membership/assignment, location-sharing control and OTP issuance.
- `customer.html` — public pharmacy discovery, catalogue, pickup/delivery selection, customer order request and order tracking.
- `driver.html` — assigned delivery jobs, validated status transitions, explicit GPS sharing and OTP completion.

The old pharmacy workspace and the new normalized portal data are not yet migrated or synchronized. They must be treated as separate datasets until a tested migration is delivered.

## Supabase setup — development project only

1. Create or select a **separate development Supabase project**. Do not experiment on the production database.
2. Back up the project before applying any migration.
3. In Supabase SQL Editor, review and run these migrations in numeric order. Do not skip or reorder them:
   - `202612020001_medstock3_core.sql`
   - `202612020002_medstock3_portal_rpcs.sql`
   - `202612020003_medstock3_table_grants.sql`
   - `202612020004_atomic_customer_orders.sql`
   - `202612020005_public_pickup_directory.sql`
   - `202612020006_pharmacy_operations_rpcs.sql`
   - `202612020007_pharmacy_settings.sql`
   - `202612020008_security_and_pos_hardening.sql`
   - `202612020009_rpc_only_write_grants.sql`
   - `202612020010_delivery_privacy_fixes.sql`
   - `202612020011_advanced_operations_schema.sql`
   - `202612020012_advanced_operations_rpcs.sql`
4. In Supabase Authentication, enable Email OTP / magic links.
5. Add the exact deployed portal URLs to Authentication → URL Configuration → Redirect URLs:
   - `https://245124737049-cmd.github.io/MEDSTOCK1009/admin.html`
   - `https://245124737049-cmd.github.io/MEDSTOCK1009/customer.html`
   - `https://245124737049-cmd.github.io/MEDSTOCK1009/driver.html`
   For local testing, add the local HTTPS/localhost URLs you actually use.
6. Open `admin.html`, sign in with a staff Auth account, and create the pharmacy. The initial pharmacy is private.
7. Add medicine batches. Check medicine name, batch, expiry, quantity, purchase cost and selling price carefully.
8. Enable public listing only after confirming the catalogue. Enable home delivery only if the pharmacy provides it.
9. Create driver Auth accounts in Supabase Authentication. Copy each driver's Auth user UUID, then add that driver from the pharmacy admin portal.
10. Test customer ordering, order review, driver assignment, location sharing and OTP delivery with disposable accounts and stock.

## Important data and security rules

- The browser uses only the Supabase project URL and publishable/anon key. Never put a service-role or secret key in HTML, JavaScript, GitHub, or ChatGPT.
- Normalized pharmacy data is written through role-checked transactional database functions. Do not add direct browser writes to stock, orders, invoices, deliveries or audit records.
- Customer order prices are recalculated by the database; a customer request does not reserve stock or become a completed sale until pharmacy staff process it.
- Expired, recalled and quarantined batches must not be sold.
- Driver GPS is shared only through explicit driver action and can be stopped by authorised pharmacy staff. Continuous background tracking is not implemented.
- The medicine reference area is informational only; the system must not prescribe or calculate patient-specific dosage.
- The current live site remains on `main`. This branch is not deployed until the owner reviews and approves the PR.

## Advanced database foundations

The advanced operations migrations add backend schema and RPC foundations for purchase orders/receiving, branch stock transfers, batch recalls, sales returns/refunds, expenses, loyalty points, staff attendance and reminders. Their complete user-interface screens and end-to-end workflows are still being built and tested.

## Verification status

GitHub Actions checks JavaScript syntax, parses SQL migrations and scans frontend files for service-role/secret markers. These static checks do not execute SQL against Supabase and do not replace browser end-to-end tests. See `tests/MEDSTOCK-3-ACCEPTANCE-TESTS.md` for the acceptance checklist.

## Free-tier and integration limits

GitHub Pages and Supabase free-tier quotas apply. OpenStreetMap-compatible map links have provider fair-use limits. Automated SMS, WhatsApp, payment gateway, external supplier, prescription validation, GST filing, continuous background GPS and paid AI integrations are not configured by this branch. Do not represent an unconfigured integration as live.
