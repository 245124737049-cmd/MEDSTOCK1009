-- MEDSTOCK 3.0: atomic, server-priced customer order requests
-- Additive migration. Customer-submitted prices and names are never trusted.
alter table public.customer_orders
  add column if not exists request_key uuid;

create unique index if not exists customer_orders_request_key_uq
  on public.customer_orders(request_key)
  where request_key is not null;

create or replace function public.create_customer_order(
  p_pharmacy_id uuid,
  p_customer_name text,
  p_customer_phone text,
  p_delivery_address text,
  p_fulfilment_type text,
  p_items jsonb,
  p_request_key uuid
)
returns table(order_id uuid, order_number text)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_customer_id uuid;
  v_order_id uuid;
  v_order_number text;
  v_item jsonb;
  v_medicine_id uuid;
  v_qty integer;
  v_name text;
  v_price numeric(12,2);
  v_available bigint;
  v_count integer := 0;
  v_existing public.customer_orders%rowtype;
begin
  if v_user is null then raise exception 'Sign in is required'; end if;
  if p_request_key is null then raise exception 'Request key is required'; end if;
  if length(trim(coalesce(p_customer_name,''))) not between 1 and 100 then
    raise exception 'Enter a valid customer name';
  end if;
  if p_customer_phone is not null and length(trim(p_customer_phone)) > 20 then
    raise exception 'Phone number is too long';
  end if;
  if p_fulfilment_type is null or p_fulfilment_type not in ('delivery','pickup') then
    raise exception 'Invalid fulfilment type';
  end if;
  if p_fulfilment_type='delivery' and length(trim(coalesce(p_delivery_address,''))) not between 1 and 500 then
    raise exception 'A delivery address is required';
  end if;
  if p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Order items must be an array'; end if;
  if jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>50 then
    raise exception 'Add between 1 and 50 order lines';
  end if;

  select * into v_existing from public.customer_orders
    where request_key=p_request_key and customer_id in
      (select id from public.customers where auth_user_id=v_user)
    limit 1;
  if found then
    return query select v_existing.id,v_existing.order_number;
    return;
  end if;

  perform 1 from public.pharmacies p
   where p.id=p_pharmacy_id and p.is_public=true
     and (p_fulfilment_type='pickup' or p.delivery_enabled)
   for share;
  if not found then raise exception 'This pharmacy is not accepting this fulfilment type'; end if;

  select c.id into v_customer_id
    from public.customers c
   where c.pharmacy_id=p_pharmacy_id and c.auth_user_id=v_user
   order by c.created_at limit 1
   for update;

  if v_customer_id is null then
    insert into public.customers(pharmacy_id,auth_user_id,name,phone,address,communication_consent)
    values(p_pharmacy_id,v_user,trim(p_customer_name),nullif(trim(coalesce(p_customer_phone,'')),''),nullif(trim(coalesce(p_delivery_address,'')),''),false)
    returning id into v_customer_id;
  else
    update public.customers set name=trim(p_customer_name),
      phone=nullif(trim(coalesce(p_customer_phone,'')),''),
      address=nullif(trim(coalesce(p_delivery_address,'')),'')
    where id=v_customer_id;
  end if;

  v_order_number := 'WEB-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
  insert into public.customer_orders(
    pharmacy_id,customer_id,order_number,status,fulfilment_type,delivery_address,request_key
  ) values (
    p_pharmacy_id,v_customer_id,v_order_number,'requested',p_fulfilment_type,
    case when p_fulfilment_type='delivery' then trim(p_delivery_address) else null end,
    p_request_key
  ) returning id into v_order_id;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_count := v_count + 1;
    begin
      v_medicine_id := (v_item->>'medicine_id')::uuid;
      v_qty := (v_item->>'quantity')::integer;
    exception when others then
      raise exception 'Invalid medicine or quantity in order line %',v_count;
    end;
    if v_qty is null or v_qty<1 or v_qty>100 then
      raise exception 'Quantity must be between 1 and 100';
    end if;

    select m.name, min(b.selling_price), coalesce(sum(b.quantity),0)
      into v_name,v_price,v_available
      from public.medicines m
      join public.medicine_batches b
        on b.medicine_id=m.id and b.pharmacy_id=m.pharmacy_id
     where m.id=v_medicine_id and m.pharmacy_id=p_pharmacy_id
       and b.status='available' and b.expiry_date>=current_date
     group by m.name;

    if v_name is null or v_price is null or v_available<v_qty then
      raise exception 'Medicine is unavailable or quantity is insufficient';
    end if;

    insert into public.customer_order_items(order_id,medicine_id,medicine_name,quantity,quoted_unit_price)
    values(v_order_id,v_medicine_id,v_name,v_qty,v_price);
  end loop;

  return query select v_order_id,v_order_number;
end;
$$;

revoke all on function public.create_customer_order(uuid,text,text,text,text,jsonb,uuid) from public,anon;
grant execute on function public.create_customer_order(uuid,text,text,text,text,jsonb,uuid) to authenticated;
