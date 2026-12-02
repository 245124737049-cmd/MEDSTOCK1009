-- Public directory includes pickup-only pharmacies; fulfilment is chosen per pharmacy.
create or replace function public.public_pharmacy_directory()
returns table(pharmacy_id uuid, pharmacy_name text, address text, delivery_enabled boolean)
language sql stable security definer
set search_path = public, pg_temp
as $$
  select p.id,p.name,p.address,p.delivery_enabled
  from public.pharmacies p
  where p.is_public=true
  order by p.name;
$$;
revoke all on function public.public_pharmacy_directory() from public;
grant execute on function public.public_pharmacy_directory() to anon,authenticated;
