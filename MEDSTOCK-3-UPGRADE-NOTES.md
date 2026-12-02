# MEDSTOCK 3.0 — Upgrade notes

This branch is an additive upgrade of the existing MEDSTOCK1009 project.

## Included in this first upgrade layer

- Preserves the existing pharmacy setup, inventory, billing, supplier quotes, customers, medicine references and reports.
- Displays the saved pharmacy name in the sidebar and dashboard greeting.
- Adds an expiry rescue centre with 30/90-day views, expired-stock visibility, low-stock signals and a local quarantine flag that prevents flagged items appearing in the bill selector.
- Adds a free, rule-based pharmacy intelligence centre. Answers are calculated from the workspace's saved records; this is not a paid generative-AI integration.
- Adds a delivery command view using existing customer delivery records, click-to-call links and map links.
- Adds finance summaries from recorded invoices and current purchase prices. Gross profit is labelled incomplete if historical cost data cannot be matched.
- Adds an additive Supabase schema migration for the next authenticated, multi-portal phase.

## Important: current application and next backend phase

The existing live app stores its workspace in the legacy `medstock_workspace` JSONB table and currently uses Supabase anonymous authentication. This upgrade layer keeps that storage path working so existing records are not silently discarded.

The new normalized schema is in:

`supabase/migrations/202612020001_medstock3_core.sql`

**Do not run the migration until you have made a Supabase backup and reviewed the SQL in the Supabase SQL Editor.** It is additive and does not drop the legacy workspace table, but it creates the foundation for pharmacies, staff roles, branches, medicines, batches, stock movements, customers, invoices, orders, deliveries, notifications and audit logs.

The migration is not automatically executed by GitHub Pages. The frontend still needs the authenticated portal integration, data migration from the legacy JSONB workspace, and end-to-end verification before the customer and driver portals can be considered production-ready.

## Verification performed on this branch

- JavaScript syntax compilation check passed.
- Static HTML ID references used by the JavaScript were checked; no missing static IDs were found.
- Migration text was checked for expected tables, role-based policies, the transactional sale RPC and absence of a destructive legacy-table drop.

A live browser test and execution of the migration against the user's Supabase project have not yet been performed.

## Free-service limitations

GitHub Pages serves the static frontend. Supabase free-tier quotas apply to authentication, database, storage and realtime. Map tiles and routing services have fair-use limits. Automated SMS and WhatsApp delivery are not included; use user-initiated phone and WhatsApp links unless a provider is separately configured.
