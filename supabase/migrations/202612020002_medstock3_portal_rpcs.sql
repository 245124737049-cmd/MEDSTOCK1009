-- MEDSTOCK 3.0 customer discovery and portal-safe RPCs
-- Additive only. Run after 202612020001_medstock3_core.sql.
-- Public functions expose a deliberately limited catalogue; never expose batch purchase prices.

create or replace function public.public_pharmacy_directory()
returns table(pharmacy_id uuid, pharmacy_name text, address text, delivery_enabled boolean)
language sql stable security definer set search_path=public
as $$
  select p.id, p.name, p.address, p.delivery_enabled
  from public.pharmacies p
  where p.is_public=true and p.delivery_enabled=true
  order by p.name;
$$;

create or replace function public.public_pharmacy_catalog(p_pharmacy_id uuid, p_search text default null)
returns table(medicine_id uuid, medicine_name text, brand_name text, category text, selling_price numeric)
language sql stable security definer set search_path=public
as $$
  select m.id, m.name, m.brand_name, m.category, min(b.selling_price)
  from public.medicines m
  join public.medicine_batches b on b.medicine_id=m.id and b.pharmacy_id=m.pharmacy_id
  join public.pharmacies p on p.id=m.pharmacy_id
  where m.pharmacy_id=p_pharmacy_id
    and p.is_public=true and p.delivery_enabled=true
    and b.status='available' and b.quantity>0 and b.expiry_date>=current_date
    and (nullif(trim(p_search),'') is null or m.name ilike '%'||trim(p_search)||'%' or coalesce(m.brand_name,'') ilike '%'||trim(p_search)||'%')
  group by m.id,m.name,m.brand_name,m.category
  order by m.name
  limit 100;
$$;

create or replace function public.customer_my_orders()
returns table(order_id uuid, order_number text, order_status text, fulfilment_type text, delivery_address text, created_at timestamptz)
language sql stable security definer set search_path=public
as $$
  select o.id,o.order_number,o.status,o.fulfilment_type,o.delivery_address,o.created_at
  from public.customer_orders o
  join public.customers c on c.id=o.customer_id
  where c.auth_user_id=auth.uid()
  order by o.created_at desc
  limit 100;
$$;

create or replace function public.customer_delivery_tracking(p_order_id uuid)
returns table(delivery_status text, latitude double precision, longitude double precision, location_recorded_at timestamptz)
language sql stable security definer set search_path=public
as $$
  select d.status, loc.latitude, loc.longitude, loc.recorded_at
  from public.deliveries d
  join public.customer_orders o on o.id=d.order_id
  join public.customers c on c.id=o.customer_id
  left join lateral (
    select dl.latitude,dl.longitude,dl.recorded_at
    from public.driver_locations dl
    where dl.delivery_id=d.id
    order by dl.recorded_at desc limit 1
  ) loc on true
  where o.id=p_order_id and c.auth_user_id=auth.uid()
    and d.location_sharing=true
  limit 1;
$$;

create or replace function public.driver_my_deliveries()
returns table(delivery_id uuid, order_id uuid, order_number text, delivery_status text,
              delivery_address text, customer_name text, customer_phone text,
              location_sharing boolean, created_at timestamptz)
language sql stable security definer set search_path=public
as $$
  select d.id,o.id,o.order_number,d.status,o.delivery_address,c.name,c.phone,d.location_sharing,d.created_at
  from public.deliveries d
  join public.customer_orders o on o.id=d.order_id
  join public.customers c on c.id=o.customer_id
  where d.driver_user_id=auth.uid()
  order by d.created_at desc
  limit 100;
$$;

revoke all on function public.public_pharmacy_directory() from public;
revoke all on function public.public_pharmacy_catalog(uuid,text) from public;
revoke all on function public.customer_my_orders() from public;
revoke all on function public.customer_delivery_tracking(uuid) from public;
revoke all on function public.driver_my_deliveries() from public;

grant execute on function public.public_pharmacy_directory() to anon,authenticated;
grant execute on function public.public_pharmacy_catalog(uuid,text) to anon,authenticated;
grant execute on function public.customer_my_orders() to authenticated;
grant execute on function public.customer_delivery_tracking(uuid) to authenticated;
grant execute on function public.driver_my_deliveries() to authenticated;
