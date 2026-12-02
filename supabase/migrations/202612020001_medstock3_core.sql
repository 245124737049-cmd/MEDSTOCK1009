-- MEDSTOCK 3.0 additive foundation migration
-- Run only after backing up the existing Supabase project.
-- This migration does not drop or rewrite the legacy medstock_workspace table.
create extension if not exists pgcrypto;

create table if not exists public.pharmacies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  phone text,
  email text,
  address text,
  delivery_enabled boolean not null default false,
  is_public boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.pharmacy_members (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner','admin','pharmacist','inventory','billing','delivery_manager','driver')),
  branch_id uuid,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (pharmacy_id,user_id)
);

create table if not exists public.branches (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  name text not null,
  phone text,
  address text,
  latitude double precision,
  longitude double precision,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (pharmacy_id,name)
);
alter table public.pharmacy_members drop constraint if exists pharmacy_members_branch_id_fkey;
alter table public.pharmacy_members add constraint pharmacy_members_branch_id_fkey
  foreign key (branch_id) references public.branches(id) on delete set null;

create table if not exists public.medicines (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  name text not null,
  brand_name text,
  generic_name text,
  manufacturer text,
  category text,
  barcode text,
  reorder_level integer not null default 0 check (reorder_level >= 0),
  description text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.medicine_batches (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  medicine_id uuid not null references public.medicines(id) on delete restrict,
  batch_number text not null,
  expiry_date date not null,
  quantity integer not null default 0 check (quantity >= 0),
  purchase_price numeric(12,2) not null default 0 check (purchase_price >= 0),
  selling_price numeric(12,2) not null default 0 check (selling_price >= 0),
  supplier_id uuid,
  status text not null default 'available' check (status in ('available','quarantined','recalled','damaged','disposed')),
  created_at timestamptz not null default now(),
  unique (pharmacy_id,branch_id,medicine_id,batch_number)
);

create table if not exists public.stock_movements (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  batch_id uuid not null references public.medicine_batches(id) on delete restrict,
  movement_type text not null check (movement_type in ('purchase','sale','return','adjustment','transfer_in','transfer_out','quarantine','release','damage','disposal')),
  quantity_delta integer not null check (quantity_delta <> 0),
  reference_type text,
  reference_id uuid,
  notes text,
  performed_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.suppliers (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  name text not null,
  phone text,
  email text,
  address text,
  notes text,
  created_at timestamptz not null default now()
);

alter table public.medicine_batches drop constraint if exists medicine_batches_supplier_id_fkey;
alter table public.medicine_batches add constraint medicine_batches_supplier_id_fkey
  foreign key (supplier_id) references public.suppliers(id) on delete set null;

create table if not exists public.customers (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  auth_user_id uuid references auth.users(id) on delete set null,
  name text not null,
  phone text,
  email text,
  address text,
  communication_consent boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.invoices (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  customer_id uuid references public.customers(id) on delete set null,
  invoice_number text not null,
  status text not null default 'completed' check (status in ('draft','completed','cancelled','partially_refunded','refunded')),
  subtotal numeric(12,2) not null default 0,
  discount numeric(12,2) not null default 0,
  tax numeric(12,2) not null default 0,
  total numeric(12,2) not null default 0,
  payment_status text not null default 'paid' check (payment_status in ('unpaid','partial','paid','refunded')),
  idempotency_key text not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (pharmacy_id,invoice_number),
  unique (pharmacy_id,idempotency_key)
);

create table if not exists public.invoice_items (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.invoices(id) on delete cascade,
  medicine_id uuid not null references public.medicines(id) on delete restrict,
  batch_id uuid not null references public.medicine_batches(id) on delete restrict,
  medicine_name_snapshot text not null,
  batch_number_snapshot text not null,
  quantity integer not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  line_total numeric(12,2) not null check (line_total >= 0)
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  invoice_id uuid not null references public.invoices(id) on delete restrict,
  method text not null check (method in ('cash','upi','card','credit','other')),
  amount numeric(12,2) not null check (amount >= 0),
  reference text,
  created_at timestamptz not null default now()
);

create table if not exists public.customer_orders (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  branch_id uuid references public.branches(id) on delete set null,
  customer_id uuid not null references public.customers(id) on delete restrict,
  order_number text not null,
  status text not null default 'requested' check (status in ('requested','accepted','rejected','preparing','packed','assigned','dispatched','out_for_delivery','delivered','failed','cancelled','ready_for_pickup','collected')),
  fulfilment_type text not null default 'delivery' check (fulfilment_type in ('delivery','pickup')),
  delivery_address text,
  delivery_fee numeric(12,2) not null default 0,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (pharmacy_id,order_number)
);

create table if not exists public.customer_order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.customer_orders(id) on delete cascade,
  medicine_id uuid references public.medicines(id) on delete set null,
  medicine_name text not null,
  quantity integer not null check (quantity > 0),
  quoted_unit_price numeric(12,2) not null default 0
);

create table if not exists public.deliveries (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  order_id uuid not null unique references public.customer_orders(id) on delete cascade,
  driver_user_id uuid references auth.users(id) on delete set null,
  status text not null default 'pending' check (status in ('pending','assigned','accepted','picked_up','out_for_delivery','arrived','delivered','failed','cancelled')),
  otp_hash text,
  location_sharing boolean not null default false,
  last_location_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.delivery_status_history (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  delivery_id uuid not null references public.deliveries(id) on delete cascade,
  status text not null,
  note text,
  changed_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.driver_locations (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  delivery_id uuid not null references public.deliveries(id) on delete cascade,
  driver_user_id uuid not null references auth.users(id) on delete cascade,
  latitude double precision not null,
  longitude double precision not null,
  accuracy_m double precision,
  recorded_at timestamptz not null default now()
);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  recipient_user_id uuid references auth.users(id) on delete cascade,
  type text not null,
  title text not null,
  body text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies(id) on delete cascade,
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_members_user on public.pharmacy_members(user_id,active);
create index if not exists idx_medicines_pharmacy on public.medicines(pharmacy_id,name);
create index if not exists idx_batches_expiry on public.medicine_batches(pharmacy_id,expiry_date) where status='available';
create index if not exists idx_batches_medicine on public.medicine_batches(medicine_id);
create index if not exists idx_stock_movements_batch on public.stock_movements(batch_id,created_at desc);
create index if not exists idx_invoices_created on public.invoices(pharmacy_id,created_at desc);
create index if not exists idx_orders_status on public.customer_orders(pharmacy_id,status,created_at desc);
create index if not exists idx_deliveries_driver on public.deliveries(driver_user_id,status);
create index if not exists idx_driver_locations_delivery on public.driver_locations(delivery_id,recorded_at desc);
create index if not exists idx_notifications_user on public.notifications(recipient_user_id,read_at,created_at desc);

create or replace function public.is_pharmacy_member(target_pharmacy uuid)
returns boolean language sql stable security definer set search_path=public
as $
  select exists (
    select 1 from public.pharmacy_members pm
    where pm.pharmacy_id=target_pharmacy and pm.user_id=auth.uid() and pm.active=true
  );
$;

create or replace function public.has_pharmacy_role(target_pharmacy uuid, allowed_roles text[])
returns boolean language sql stable security definer set search_path=public
as $
  select exists (
    select 1 from public.pharmacy_members pm
    where pm.pharmacy_id=target_pharmacy and pm.user_id=auth.uid()
      and pm.active=true and pm.role = any(allowed_roles)
  );
$;

alter table public.pharmacies enable row level security;
alter table public.pharmacy_members enable row level security;
alter table public.branches enable row level security;
alter table public.medicines enable row level security;
alter table public.medicine_batches enable row level security;
alter table public.stock_movements enable row level security;
alter table public.suppliers enable row level security;
alter table public.customers enable row level security;
alter table public.invoices enable row level security;
alter table public.invoice_items enable row level security;
alter table public.payments enable row level security;
alter table public.customer_orders enable row level security;
alter table public.customer_order_items enable row level security;
alter table public.deliveries enable row level security;
alter table public.delivery_status_history enable row level security;
alter table public.driver_locations enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_logs enable row level security;

drop policy if exists pharmacy_owner_select on public.pharmacies;
create policy pharmacy_owner_select on public.pharmacies for select to authenticated
using (owner_user_id=auth.uid() or public.is_pharmacy_member(id));
drop policy if exists pharmacy_owner_insert on public.pharmacies;
create policy pharmacy_owner_insert on public.pharmacies for insert to authenticated
with check (owner_user_id=auth.uid());
drop policy if exists pharmacy_owner_update on public.pharmacies;
create policy pharmacy_owner_update on public.pharmacies for update to authenticated
using (owner_user_id=auth.uid()) with check (owner_user_id=auth.uid());

drop policy if exists member_read_memberships on public.pharmacy_members;
create policy member_read_memberships on public.pharmacy_members for select to authenticated
using (user_id=auth.uid() or public.is_pharmacy_member(pharmacy_id));
drop policy if exists owner_manage_memberships on public.pharmacy_members;
create policy owner_manage_memberships on public.pharmacy_members for all to authenticated
using (exists(select 1 from public.pharmacies p where p.id=pharmacy_id and p.owner_user_id=auth.uid()))
with check (exists(select 1 from public.pharmacies p where p.id=pharmacy_id and p.owner_user_id=auth.uid()));

-- Role-scoped policies: delivery personnel do not inherit access to all pharmacy records.
do $
declare t text;
begin
  foreach t in array array['branches','medicines','medicine_batches','stock_movements','suppliers','customers','invoices','payments','customer_orders','deliveries','delivery_status_history','driver_locations','notifications','audit_logs']
  loop
    execute format('drop policy if exists pharmacy_member_access on public.%I',t);
  end loop;
end $;

create policy branch_staff_access on public.branches for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory','billing','delivery_manager']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory','billing','delivery_manager']));

create policy medicine_staff_access on public.medicines for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory','billing']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory']));

create policy batch_staff_access on public.medicine_batches for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory','billing']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory']));

create policy stock_staff_access on public.stock_movements for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory','billing']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','inventory']));

create policy supplier_staff_access on public.suppliers for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','inventory']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','inventory']));

create policy customer_staff_access on public.customers for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager']));

create policy invoice_staff_access on public.invoices for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','billing']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','billing']));

create policy payment_staff_access on public.payments for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','billing']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','billing']));

create policy order_staff_access on public.customer_orders for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager']));

create policy delivery_read_access on public.deliveries for select to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or driver_user_id=auth.uid());

create policy delivery_manager_insert on public.deliveries for insert to authenticated
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']));

create policy delivery_manager_update on public.deliveries for update to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']));

create policy delivery_history_access on public.delivery_status_history for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or exists(select 1 from public.deliveries d where d.id=delivery_id and d.driver_user_id=auth.uid()))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or exists(select 1 from public.deliveries d where d.id=delivery_id and d.driver_user_id=auth.uid()));

create policy driver_location_access on public.driver_locations for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or driver_user_id=auth.uid())
with check ((public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or driver_user_id=auth.uid()) and exists(select 1 from public.deliveries d where d.id=delivery_id and d.driver_user_id=driver_user_id and d.location_sharing=true and d.status in ('accepted','picked_up','out_for_delivery','arrived')));

create policy notification_recipient_access on public.notifications for all to authenticated
using (recipient_user_id=auth.uid() or public.has_pharmacy_role(pharmacy_id,array['owner','admin']))
with check (recipient_user_id=auth.uid() or public.has_pharmacy_role(pharmacy_id,array['owner','admin']));

create policy audit_admin_access on public.audit_logs for all to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin']))
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin']));

drop policy if exists invoice_items_member_access on public.invoice_items;
create policy invoice_items_staff_access on public.invoice_items for all to authenticated
using (exists(select 1 from public.invoices i where i.id=invoice_id and public.has_pharmacy_role(i.pharmacy_id,array['owner','admin','pharmacist','billing'])))
with check (exists(select 1 from public.invoices i where i.id=invoice_id and public.has_pharmacy_role(i.pharmacy_id,array['owner','admin','pharmacist','billing'])));

drop policy if exists order_items_member_access on public.customer_order_items;
create policy order_items_staff_access on public.customer_order_items for all to authenticated
using (exists(select 1 from public.customer_orders o where o.id=order_id and public.has_pharmacy_role(o.pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager'])))
with check (exists(select 1 from public.customer_orders o where o.id=order_id and public.has_pharmacy_role(o.pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager'])));

create policy customer_profile_self_select on public.customers for select to authenticated
using (auth_user_id=auth.uid());
create policy customer_profile_self_insert on public.customers for insert to authenticated
with check (auth_user_id=auth.uid() and exists(select 1 from public.pharmacies p where p.id=pharmacy_id and p.is_public=true));
create policy customer_profile_self_update on public.customers for update to authenticated
using (auth_user_id=auth.uid()) with check (auth_user_id=auth.uid());

create policy customer_order_self_read on public.customer_orders for select to authenticated
using (exists(select 1 from public.customers c where c.id=customer_id and c.auth_user_id=auth.uid()));
create policy customer_order_self_create on public.customer_orders for insert to authenticated
with check (status='requested' and exists(select 1 from public.customers c where c.id=customer_id and c.auth_user_id=auth.uid() and c.pharmacy_id=pharmacy_id));

create policy customer_order_items_self_read on public.customer_order_items for select to authenticated
using (exists(select 1 from public.customer_orders o join public.customers c on c.id=o.customer_id where o.id=order_id and c.auth_user_id=auth.uid()));
create policy customer_order_items_self_create on public.customer_order_items for insert to authenticated
with check (exists(select 1 from public.customer_orders o join public.customers c on c.id=o.customer_id where o.id=order_id and c.auth_user_id=auth.uid() and o.status='requested'));

create policy assigned_driver_order_read on public.customer_orders for select to authenticated
using (exists(select 1 from public.deliveries d where d.order_id=id and d.driver_user_id=auth.uid()));
create policy assigned_driver_order_items_read on public.customer_order_items for select to authenticated
using (exists(select 1 from public.customer_orders o join public.deliveries d on d.order_id=o.id where o.id=order_id and d.driver_user_id=auth.uid()));

create policy customer_delivery_self_read on public.deliveries for select to authenticated
using (exists(select 1 from public.customer_orders o join public.customers c on c.id=o.customer_id where o.id=order_id and c.auth_user_id=auth.uid()));

-- Delivery staff can change only permitted workflow states through a checked RPC.
-- They cannot directly edit assignment, OTP hash, or location-sharing controls.
revoke update, delete on public.deliveries from authenticated;
grant select on public.deliveries to authenticated;

drop policy if exists delivery_history_access on public.delivery_status_history;
create policy delivery_history_read_access on public.delivery_status_history for select to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or exists(select 1 from public.deliveries d where d.id=delivery_id and d.driver_user_id=auth.uid()));
create policy delivery_history_insert_access on public.delivery_status_history for insert to authenticated
with check (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or exists(select 1 from public.deliveries d where d.id=delivery_id and d.driver_user_id=auth.uid()));

revoke update, delete on public.delivery_status_history from authenticated;
grant select, insert on public.delivery_status_history to authenticated;

drop policy if exists driver_location_access on public.driver_locations;
create policy driver_location_read_access on public.driver_locations for select to authenticated
using (public.has_pharmacy_role(pharmacy_id,array['owner','admin','delivery_manager']) or driver_user_id=auth.uid());
create policy driver_location_insert_access on public.driver_locations for insert to authenticated
with check (
  driver_user_id=auth.uid()
  and exists(select 1 from public.deliveries d where d.id=delivery_id and d.pharmacy_id=pharmacy_id
    and d.driver_user_id=auth.uid() and d.location_sharing=true
    and d.status in ('accepted','picked_up','out_for_delivery','arrived'))
);
revoke update, delete on public.driver_locations from authenticated;
grant select, insert on public.driver_locations to authenticated;

create or replace function public.driver_set_delivery_status(p_delivery_id uuid,p_new_status text,p_note text default null)
returns void language plpgsql security definer set search_path=public
as $
declare v public.deliveries%rowtype;
begin
  select * into v from public.deliveries where id=p_delivery_id for update;
  if not found or v.driver_user_id<>auth.uid() then raise exception 'Delivery is not assigned to this driver'; end if;
  if p_new_status not in ('accepted','picked_up','out_for_delivery','arrived','failed') then raise exception 'Unsupported driver status'; end if;
  if not (
    (v.status='assigned' and p_new_status='accepted') or
    (v.status='accepted' and p_new_status in ('picked_up','failed')) or
    (v.status='picked_up' and p_new_status in ('out_for_delivery','failed')) or
    (v.status='out_for_delivery' and p_new_status in ('arrived','failed')) or
    (v.status='arrived' and p_new_status='failed')
  ) then raise exception 'Invalid delivery status transition'; end if;
  update public.deliveries set status=p_new_status where id=p_delivery_id;
  update public.customer_orders set status=case p_new_status
    when 'accepted' then 'assigned'
    when 'picked_up' then 'dispatched'
    when 'out_for_delivery' then 'out_for_delivery'
    when 'arrived' then 'out_for_delivery'
    when 'failed' then 'failed' end
  where id=v.order_id;
  insert into public.delivery_status_history(pharmacy_id,delivery_id,status,note,changed_by)
  values(v.pharmacy_id,p_delivery_id,p_new_status,p_note,auth.uid());
end;
$;

create or replace function public.create_delivery_otp(p_delivery_id uuid)
returns text language plpgsql security definer set search_path=public
as $
declare v public.deliveries%rowtype; v_otp text;
begin
  select * into v from public.deliveries where id=p_delivery_id for update;
  if not found or not public.has_pharmacy_role(v.pharmacy_id,array['owner','admin','delivery_manager']) then
    raise exception 'Not authorised to issue delivery OTP';
  end if;
  v_otp := lpad((floor(random()*900000)+100000)::integer::text,6,'0');
  update public.deliveries set otp_hash=crypt(v_otp,gen_salt('bf')) where id=p_delivery_id;
  return v_otp;
end;
$;

create or replace function public.complete_delivery_with_otp(p_delivery_id uuid,p_otp text)
returns void language plpgsql security definer set search_path=public
as $
declare v public.deliveries%rowtype;
begin
  select * into v from public.deliveries where id=p_delivery_id for update;
  if not found or v.driver_user_id<>auth.uid() then raise exception 'Delivery is not assigned to this driver'; end if;
  if v.status not in ('out_for_delivery','arrived') or v.otp_hash is null or crypt(p_otp,v.otp_hash)<>v.otp_hash then
    raise exception 'Invalid OTP or delivery is not ready for completion';
  end if;
  update public.deliveries set status='delivered',completed_at=now(),location_sharing=false,otp_hash=null where id=p_delivery_id;
  update public.customer_orders set status='delivered' where id=v.order_id;
  insert into public.delivery_status_history(pharmacy_id,delivery_id,status,note,changed_by)
  values(v.pharmacy_id,p_delivery_id,'delivered','Customer OTP verified',auth.uid());
end;
$;

create or replace function public.record_driver_location(p_delivery_id uuid,p_latitude double precision,p_longitude double precision,p_accuracy_m double precision default null)
returns void language plpgsql security definer set search_path=public
as $
declare v public.deliveries%rowtype;
begin
  select * into v from public.deliveries where id=p_delivery_id for update;
  if not found or v.driver_user_id<>auth.uid() or not v.location_sharing
     or v.status not in ('accepted','picked_up','out_for_delivery','arrived') then
    raise exception 'Location sharing is not authorised for this delivery';
  end if;
  if p_latitude not between -90 and 90 or p_longitude not between -180 and 180 then
    raise exception 'Invalid coordinates';
  end if;
  insert into public.driver_locations(pharmacy_id,delivery_id,driver_user_id,latitude,longitude,accuracy_m)
  values(v.pharmacy_id,p_delivery_id,auth.uid(),p_latitude,p_longitude,p_accuracy_m);
  update public.deliveries set last_location_at=now() where id=p_delivery_id;
end;
$;

revoke all on function public.driver_set_delivery_status(uuid,text,text) from public,anon;
revoke all on function public.create_delivery_otp(uuid) from public,anon;
revoke all on function public.complete_delivery_with_otp(uuid,text) from public,anon;
revoke all on function public.record_driver_location(uuid,double precision,double precision,double precision) from public,anon;
grant execute on function public.driver_set_delivery_status(uuid,text,text) to authenticated;
grant execute on function public.create_delivery_otp(uuid) to authenticated;
grant execute on function public.complete_delivery_with_otp(uuid,text) to authenticated;
grant execute on function public.record_driver_location(uuid,double precision,double precision,double precision) to authenticated;

-- Transactional sale RPC: the caller supplies the exact selected batch and quantity.
-- Each batch is locked, expiry/quarantine is checked, and stock is deducted once.
create or replace function public.complete_medstock_sale(
  p_pharmacy_id uuid,
  p_branch_id uuid,
  p_customer_id uuid,
  p_invoice_number text,
  p_idempotency_key text,
  p_items jsonb,
  p_payment_method text default 'cash'
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  v_invoice_id uuid;
  v_item jsonb;
  v_batch public.medicine_batches%rowtype;
  v_qty integer;
  v_price numeric(12,2);
  v_subtotal numeric(12,2):=0;
begin
  if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','pharmacist','billing']) then
    raise exception 'Not authorised to complete sales for this pharmacy';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items)=0 then
    raise exception 'Invoice requires at least one item';
  end if;

  select id into v_invoice_id from public.invoices
   where pharmacy_id=p_pharmacy_id and idempotency_key=p_idempotency_key;
  if v_invoice_id is not null then return v_invoice_id; end if;

  insert into public.invoices(pharmacy_id,branch_id,customer_id,invoice_number,status,idempotency_key,created_by)
  values(p_pharmacy_id,p_branch_id,p_customer_id,p_invoice_number,'draft',p_idempotency_key,auth.uid())
  returning id into v_invoice_id;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::integer;
    v_price := (v_item->>'unit_price')::numeric;
    if v_qty is null or v_qty <= 0 or v_price is null or v_price < 0 then
      raise exception 'Invalid invoice item';
    end if;

    select * into v_batch from public.medicine_batches
      where id=(v_item->>'batch_id')::uuid
        and pharmacy_id=p_pharmacy_id
        and (p_branch_id is null or branch_id=p_branch_id)
      for update;
    if not found then raise exception 'Batch not found'; end if;
    if v_batch.status <> 'available' or v_batch.expiry_date < current_date then
      raise exception 'Expired, recalled or quarantined batch cannot be sold';
    end if;
    if v_batch.quantity < v_qty then raise exception 'Insufficient stock'; end if;

    update public.medicine_batches set quantity=quantity-v_qty where id=v_batch.id;
    insert into public.invoice_items(invoice_id,medicine_id,batch_id,medicine_name_snapshot,batch_number_snapshot,quantity,unit_price,line_total)
    select v_invoice_id,m.id,v_batch.id,m.name,v_batch.batch_number,v_qty,v_price,v_qty*v_price
      from public.medicines m where m.id=v_batch.medicine_id;
    insert into public.stock_movements(pharmacy_id,branch_id,batch_id,movement_type,quantity_delta,reference_type,reference_id,performed_by)
    values(p_pharmacy_id,p_branch_id,v_batch.id,'sale',-v_qty,'invoice',v_invoice_id,auth.uid());
    v_subtotal := v_subtotal + v_qty*v_price;
  end loop;

  update public.invoices set subtotal=v_subtotal,total=v_subtotal,status='completed' where id=v_invoice_id;
  insert into public.payments(pharmacy_id,invoice_id,method,amount)
  values(p_pharmacy_id,v_invoice_id,p_payment_method,v_subtotal);
  return v_invoice_id;
exception when others then
  raise;
end;
$$;

revoke all on function public.complete_medstock_sale(uuid,uuid,uuid,text,text,jsonb,text) from public, anon;
grant execute on function public.complete_medstock_sale(uuid,uuid,uuid,text,text,jsonb,text) to authenticated;
