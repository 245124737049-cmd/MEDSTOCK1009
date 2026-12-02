-- MEDSTOCK 3.0 advanced operations data model: procurement, transfers, recalls,
-- returns, expenses, loyalty, attendance and reminders.
create table if not exists public.purchase_orders (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 branch_id uuid references public.branches(id) on delete set null,
 supplier_id uuid not null references public.suppliers(id) on delete restrict,
 po_number text not null,
 status text not null default 'draft' check(status in ('draft','submitted','partially_received','received','cancelled')),
 expected_date date,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(pharmacy_id,po_number)
);
create table if not exists public.purchase_order_items (
 id uuid primary key default gen_random_uuid(),
 purchase_order_id uuid not null references public.purchase_orders(id) on delete cascade,
 medicine_id uuid not null references public.medicines(id) on delete restrict,
 ordered_quantity integer not null check(ordered_quantity>0),
 received_quantity integer not null default 0 check(received_quantity>=0 and received_quantity<=ordered_quantity),
 unit_cost numeric(12,2) not null check(unit_cost>=0),
 selling_price numeric(12,2) not null check(selling_price>=0)
);
create table if not exists public.stock_transfers (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 transfer_number text not null,
 from_branch_id uuid not null references public.branches(id) on delete restrict,
 to_branch_id uuid not null references public.branches(id) on delete restrict,
 status text not null default 'completed' check(status in ('completed','cancelled')),
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 check(from_branch_id<>to_branch_id),
 unique(pharmacy_id,transfer_number)
);
create table if not exists public.stock_transfer_items (
 id uuid primary key default gen_random_uuid(),
 transfer_id uuid not null references public.stock_transfers(id) on delete cascade,
 source_batch_id uuid not null references public.medicine_batches(id) on delete restrict,
 destination_batch_id uuid not null references public.medicine_batches(id) on delete restrict,
 quantity integer not null check(quantity>0)
);
create table if not exists public.medicine_recalls (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 medicine_id uuid not null references public.medicines(id) on delete restrict,
 batch_number text not null,
 recall_reference text,
 reason text not null,
 status text not null default 'active' check(status in ('active','resolved')),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 resolved_at timestamptz
);
create table if not exists public.sales_returns (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 branch_id uuid references public.branches(id) on delete set null,
 invoice_id uuid not null references public.invoices(id) on delete restrict,
 return_number text not null,
 reason text not null,
 status text not null default 'pending' check(status in ('pending','approved','rejected','completed')),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 completed_at timestamptz,
 unique(pharmacy_id,return_number)
);
create table if not exists public.sales_return_items (
 id uuid primary key default gen_random_uuid(),
 return_id uuid not null references public.sales_returns(id) on delete cascade,
 invoice_item_id uuid not null references public.invoice_items(id) on delete restrict,
 batch_id uuid not null references public.medicine_batches(id) on delete restrict,
 quantity integer not null check(quantity>0),
 refund_amount numeric(12,2) not null check(refund_amount>=0),
 restocked boolean not null default false
);
create table if not exists public.refunds (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 return_id uuid not null unique references public.sales_returns(id) on delete restrict,
 method text not null check(method in ('cash','upi','card','credit','other')),
 amount numeric(12,2) not null check(amount>=0),
 reference text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);
create table if not exists public.expenses (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 branch_id uuid references public.branches(id) on delete set null,
 category text not null,
 description text,
 amount numeric(12,2) not null check(amount>0),
 expense_date date not null default current_date,
 reference text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);
create table if not exists public.loyalty_accounts (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 customer_id uuid not null references public.customers(id) on delete cascade,
 points_balance bigint not null default 0 check(points_balance>=0),
 lifetime_earned bigint not null default 0 check(lifetime_earned>=0),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(pharmacy_id,customer_id)
);
create table if not exists public.loyalty_ledger (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 loyalty_account_id uuid not null references public.loyalty_accounts(id) on delete restrict,
 points_delta integer not null check(points_delta<>0),
 reason text not null,
 reference_type text,
 reference_id uuid,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);
create table if not exists public.staff_attendance (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 branch_id uuid references public.branches(id) on delete set null,
 user_id uuid not null references auth.users(id) on delete cascade,
 clock_in timestamptz not null default now(),
 clock_out timestamptz,
 note text,
 check(clock_out is null or clock_out>=clock_in)
);
create unique index if not exists staff_one_open_shift_uq on public.staff_attendance(pharmacy_id,user_id) where clock_out is null;
create table if not exists public.reminders (
 id uuid primary key default gen_random_uuid(),
 pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
 assigned_to uuid references auth.users(id) on delete set null,
 title text not null,
 description text,
 due_at timestamptz,
 status text not null default 'open' check(status in ('open','completed','cancelled')),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 completed_at timestamptz
);

create index if not exists idx_po_pharmacy_status on public.purchase_orders(pharmacy_id,status,created_at desc);
create index if not exists idx_transfer_pharmacy_date on public.stock_transfers(pharmacy_id,created_at desc);
create index if not exists idx_recalls_pharmacy_status on public.medicine_recalls(pharmacy_id,status,created_at desc);
create index if not exists idx_returns_pharmacy_status on public.sales_returns(pharmacy_id,status,created_at desc);
create index if not exists idx_expenses_pharmacy_date on public.expenses(pharmacy_id,expense_date desc);
create index if not exists idx_loyalty_customer on public.loyalty_accounts(customer_id);
create index if not exists idx_attendance_user_date on public.staff_attendance(pharmacy_id,user_id,clock_in desc);
create index if not exists idx_reminders_due on public.reminders(pharmacy_id,status,due_at);

alter table public.purchase_orders enable row level security;
alter table public.purchase_order_items enable row level security;
alter table public.stock_transfers enable row level security;
alter table public.stock_transfer_items enable row level security;
alter table public.medicine_recalls enable row level security;
alter table public.sales_returns enable row level security;
alter table public.sales_return_items enable row level security;
alter table public.refunds enable row level security;
alter table public.expenses enable row level security;
alter table public.loyalty_accounts enable row level security;
alter table public.loyalty_ledger enable row level security;
alter table public.staff_attendance enable row level security;
alter table public.reminders enable row level security;

create policy po_staff_read on public.purchase_orders for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','inventory']));
create policy po_items_staff_read on public.purchase_order_items for select to authenticated using(exists(select 1 from public.purchase_orders p where p.id=purchase_order_id and public.has_pharmacy_role(p.pharmacy_id,array['owner','admin','inventory'])));
create policy transfers_staff_read on public.stock_transfers for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','inventory','delivery_manager']));
create policy transfer_items_staff_read on public.stock_transfer_items for select to authenticated using(exists(select 1 from public.stock_transfers t where t.id=transfer_id and public.has_pharmacy_role(t.pharmacy_id,array['owner','admin','inventory','delivery_manager'])));
create policy recalls_staff_read on public.medicine_recalls for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory']));
create policy returns_staff_read on public.sales_returns for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','billing']));
create policy return_items_staff_read on public.sales_return_items for select to authenticated using(exists(select 1 from public.sales_returns r where r.id=return_id and public.has_pharmacy_role(r.pharmacy_id,array['owner','admin','pharmacist','billing'])));
create policy refunds_staff_read on public.refunds for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','billing']));
create policy expenses_admin_read on public.expenses for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin']));
create policy loyalty_staff_read on public.loyalty_accounts for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','billing']));
create policy loyalty_ledger_staff_read on public.loyalty_ledger for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','billing']));
create policy attendance_staff_read on public.staff_attendance for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin']) or user_id=auth.uid());
create policy reminders_staff_read on public.reminders for select to authenticated using(public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory','billing','delivery_manager']) or assigned_to=auth.uid());

grant select on public.purchase_orders,public.purchase_order_items,public.stock_transfers,public.stock_transfer_items,
 public.medicine_recalls,public.sales_returns,public.sales_return_items,public.refunds,public.expenses,
 public.loyalty_accounts,public.loyalty_ledger,public.staff_attendance,public.reminders to authenticated;
