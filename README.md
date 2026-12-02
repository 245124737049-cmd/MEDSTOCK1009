# MEDSTOCK — Pharmacy workspace and MEDSTOCK 3.0 portal development

## Existing pharmacy workspace

The existing pharmacy workspace remains at `index.html`. It retains the current pharmacy setup, inventory, billing, supplier comparison, customer records, medicine references, reports, expiry rescue, rule-based intelligence, dispatch summary and finance views.

- The setup screen asks for the pharmacy name and whether home delivery is offered.
- The pharmacy name is also editable on each invoice and is printed on that invoice.
- The existing workspace uses Supabase anonymous authentication and the legacy `medstock_workspace` JSONB record.
- Anonymous workspace access is tied to the browser's Supabase anonymous user. It is not a recoverable staff login.

## New portal pages on this development branch

- `admin.html`: pharmacy staff magic-link sign-in, pharmacy creation/settings, medicine batch entry, customer order review, driver membership/assignment, delivery location controls and OTP issuance.
- `customer.html`: email magic-link sign-in, participating pharmacy directory, safe public medicine catalogue, order requests and customer order status.
- `driver.html`: email magic-link sign-in for provisioned driver accounts, assigned delivery list, controlled status updates, optional one-time location sharing and OTP completion.
- `portals.css`, `customer.js`, `driver.js`: portal presentation and browser logic.

The portals require the normalized Supabase schema and are not enabled by the legacy JSON workspace alone. They are a development layer, not yet a production-ready pharmacy/customer/driver deployment.

## Safe deployment approach

1. Keep the current GitHub Pages site and its `main` branch unchanged while reviewing this development branch.
2. Back up the Supabase project before applying any SQL.
3. Review and apply, in order, using Supabase Dashboard → SQL Editor:
   - `supabase/migrations/202612020001_medstock3_core.sql`
   - `supabase/migrations/202612020002_medstock3_portal_rpcs.sql`
   - `supabase/migrations/202612020003_medstock3_table_grants.sql`
   - `supabase/migrations/202612020004_atomic_customer_orders.sql`
   - `supabase/migrations/202612020005_public_pickup_directory.sql`
   - `supabase/migrations/202612020006_pharmacy_operations_rpcs.sql`
   - `supabase/migrations/202612020007_pharmacy_settings.sql`
   - `supabase/migrations/202612020008_security_and_pos_hardening.sql`
   - `supabase/migrations/202612020009_rpc_only_write_grants.sql`
   - `supabase/migrations/202612020010_delivery_privacy_fixes.sql`
   - `supabase/migrations/202612020011_advanced_operations_schema.sql`
   - `supabase/migrations/202612020012_advanced_operations_rpcs.sql`
4. Configure Supabase Authentication email sign-in and the allowed redirect URLs for the deployed `customer.html` and `driver.html` pages.
5. Create the pharmacy row, owner membership, branches and normalized medicine/batch records. The existing anonymous JSON workspace is not automatically migrated into these tables.
6. Mark a pharmacy public only after its owner approves customer ordering. Public directory/catalogue functions intentionally return only limited fields and never batch purchase prices.
7. Create staff/driver Auth users, then use `admin.html` to add drivers to the pharmacy, review customer requests, assign deliveries, control location sharing and issue customer OTPs. A driver cannot see unassigned deliveries.
8. Run end-to-end tests with test accounts and non-production records before merging or changing GitHub Pages deployment.

## Critical notes

- The migrations are additive and do not drop the legacy `medstock_workspace` table. Nevertheless, take a backup and review SQL before execution.
- Do not paste a Supabase service-role/secret key into browser code or chat. The frontend must use only the publishable key.
- Driver location is shared only when the driver presses the one-time location button. It is not continuous live GPS tracking.
- The new `admin.html` provides the pharmacy-side workflow for pharmacy setup, medicine batch intake, order review, driver membership/assignment, location-sharing control and OTP issuance. Driver accounts still need to be created in Supabase Auth first.
- Normalized database writes are restricted to role-checked transactional RPCs. The pharmacy workspace at `index.html` still uses the separate legacy JSONB model; it is not yet migrated to these normalized tables, so the two workspaces must not be represented as one synchronized dataset.
- Delivery completion requires a six-digit OTP generated and securely given to the customer by an authorised pharmacy workflow. That admin OTP issuance screen is not yet implemented.
- Customer orders are requests, not confirmed prescriptions or fulfilled sales. Pharmacy review is required.
- No automated SMS/WhatsApp provider is configured. Email magic links require Supabase email authentication and redirect configuration.
- Customer order requests are submitted through a database transaction. The server validates pharmacy eligibility, medicine ownership, available non-expired batch quantity and current selling price; client-submitted prices are ignored. Requests do not reserve stock or create a sale until pharmacy staff accept and process them.
- Public pharmacy discovery includes pickup-only pharmacies; home-delivery selection is disabled where the pharmacy has not enabled delivery.
- The customer portal currently displays medicines from normalized batch records; it does not read the legacy JSON workspace.
- A live browser test, Supabase migration execution, normalized-data migration, and production security review have not been performed.

## Verification

- GitHub Actions runs JavaScript syntax checks, PostgreSQL SQL parsing for all migrations, and a frontend secret-marker check.
- `tests/MEDSTOCK-3-ACCEPTANCE-TESTS.md` contains 36 required database/browser acceptance scenarios, including advanced operations. These have not been executed against your Supabase project; do not treat the checklist as passing test results.

## Local preview

Use VS Code Live Server or another HTTPS-capable static host. Open `index.html`, `admin.html`, `customer.html` or `driver.html` as needed. Browser geolocation requires HTTPS or localhost.

## Free-service limitations

GitHub Pages serves static files. Supabase quotas apply to authentication, database, storage and realtime. Map links use OpenStreetMap; tile and routing providers have fair-use policies. No paid AI, SMS or WhatsApp service is required by this development layer.
