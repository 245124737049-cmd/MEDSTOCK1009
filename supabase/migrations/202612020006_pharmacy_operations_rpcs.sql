-- MEDSTOCK 3.0 pharmacy-side operations RPCs.
-- All writes are role checked and run transactionally in PostgreSQL.
create or replace function public.admin_create_pharmacy(
  p_name text,p_address text default null,p_phone text default null,p_delivery_enabled boolean default false
) returns uuid
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_pharmacy uuid; v_branch uuid;
begin
  if auth.uid() is null then raise exception 'Sign in is required'; end if;
  if length(trim(coalesce(p_name,''))) not between 2 and 120 then raise exception 'Enter a pharmacy name'; end if;
  insert into public.pharmacies(name,owner_user_id,address,phone,delivery_enabled,is_public)
  values(trim(p_name),auth.uid(),nullif(trim(coalesce(p_address,'')),''),nullif(trim(coalesce(p_phone,'')),''),coalesce(p_delivery_enabled,false),false)
  returning id into v_pharmacy;
  insert into public.pharmacy_members(pharmacy_id,user_id,role) values(v_pharmacy,auth.uid(),'owner');
  insert into public.branches(pharmacy_id,name,address,phone) values(v_pharmacy,'Main branch',nullif(trim(coalesce(p_address,'')),''),nullif(trim(coalesce(p_phone,'')),'')) returning id into v_branch;
  insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id)
  values(v_pharmacy,auth.uid(),'pharmacy_created','pharmacy',v_pharmacy);
  return v_pharmacy;
end;
$$;

create or replace function public.admin_add_medicine_batch(
  p_pharmacy_id uuid,p_branch_id uuid,p_name text,p_brand text,p_generic text,p_category text,
  p_barcode text,p_batch_number text,p_expiry_date date,p_quantity integer,
  p_purchase_price numeric,p_selling_price numeric
) returns uuid
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_medicine uuid; v_batch uuid; v_status text;
begin
  if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','pharmacist','inventory']) then raise exception 'Not authorised to manage inventory'; end if;
  if length(trim(coalesce(p_name,''))) not between 1 and 160 then raise exception 'Medicine name is required'; end if;
  if length(trim(coalesce(p_batch_number,''))) not between 1 and 80 then raise exception 'Batch number is required'; end if;
  if p_expiry_date is null or p_quantity is null or p_purchase_price is null or p_selling_price is null or p_quantity<0 or p_purchase_price<0 or p_selling_price<0 then raise exception 'Invalid batch details'; end if;
  if p_branch_id is not null and not exists(select 1 from public.branches where id=p_branch_id and pharmacy_id=p_pharmacy_id and active) then raise exception 'Branch does not belong to this pharmacy'; end if;
  select id into v_medicine from public.medicines where pharmacy_id=p_pharmacy_id and lower(name)=lower(trim(p_name)) limit 1;
  if v_medicine is null then
    insert into public.medicines(pharmacy_id,name,brand_name,generic_name,category,barcode)
    values(p_pharmacy_id,trim(p_name),nullif(trim(coalesce(p_brand,'')),''),nullif(trim(coalesce(p_generic,'')),''),nullif(trim(coalesce(p_category,'')),''),nullif(trim(coalesce(p_barcode,'')),''))
    returning id into v_medicine;
  end if;
  v_status:=case when p_expiry_date<current_date then 'quarantined' else 'available' end;
  insert into public.medicine_batches(pharmacy_id,branch_id,medicine_id,batch_number,expiry_date,quantity,purchase_price,selling_price,status)
  values(p_pharmacy_id,p_branch_id,v_medicine,trim(p_batch_number),p_expiry_date,p_quantity,p_purchase_price,p_selling_price,v_status)
  returning id into v_batch;
  if p_quantity>0 then
    insert into public.stock_movements(pharmacy_id,branch_id,batch_id,movement_type,quantity_delta,notes,performed_by)
    values(p_pharmacy_id,p_branch_id,v_batch,'purchase',p_quantity,'Opening batch stock',auth.uid());
  end if;
  insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id)
  values(p_pharmacy_id,auth.uid(),'medicine_batch_created','medicine_batch',v_batch);
  return v_batch;
end;
$$;

create or replace function public.admin_list_orders(p_pharmacy_id uuid)
returns table(order_id uuid,order_number text,order_status text,fulfilment_type text,delivery_address text,
 customer_name text,customer_phone text,created_at timestamptz,delivery_id uuid,driver_user_id uuid,delivery_status text,items jsonb)
language plpgsql stable security definer set search_path=public,pg_temp
as $$
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager']) then raise exception 'Not authorised to view pharmacy orders'; end if;
 return query
 select o.id,o.order_number,o.status,o.fulfilment_type,o.delivery_address,c.name,c.phone,o.created_at,
        d.id,d.driver_user_id,d.status,
        coalesce((select jsonb_agg(jsonb_build_object('medicine_name',i.medicine_name,'quantity',i.quantity,'quoted_unit_price',i.quoted_unit_price) order by i.id)
                  from public.customer_order_items i where i.order_id=o.id),'[]'::jsonb)
 from public.customer_orders o
 join public.customers c on c.id=o.customer_id
 left join public.deliveries d on d.order_id=o.id
 where o.pharmacy_id=p_pharmacy_id
 order by o.created_at desc limit 200;
end;
$$;

create or replace function public.admin_review_order(p_order_id uuid,p_new_status text)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare v public.customer_orders%rowtype;
begin
 select * into v from public.customer_orders where id=p_order_id for update;
 if not found or not public.has_pharmacy_role(v.pharmacy_id,array['owner','admin','pharmacist','billing','delivery_manager']) then raise exception 'Order not found or not authorised'; end if;
 if p_new_status is null or not (
   (v.status='requested' and p_new_status in ('accepted','rejected')) or
   (v.status='accepted' and p_new_status in ('preparing','packed','cancelled')) or
   (v.status='preparing' and p_new_status in ('packed','cancelled')) or
   (v.status='packed' and p_new_status in ('ready_for_pickup','cancelled'))
 ) then raise exception 'Invalid order status transition'; end if;
 if p_new_status='ready_for_pickup' and v.fulfilment_type<>'pickup' then raise exception 'Only pickup orders can be marked ready for pickup'; end if;
 update public.customer_orders set status=p_new_status,updated_at=now() where id=p_order_id;
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id,details)
 values(v.pharmacy_id,auth.uid(),'order_status_changed','customer_order',p_order_id,jsonb_build_object('from',v.status,'to',p_new_status));
end;
$$;

create or replace function public.admin_add_driver_member(p_pharmacy_id uuid,p_driver_user_id uuid)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','delivery_manager']) then raise exception 'Not authorised to manage drivers'; end if;
 if p_driver_user_id is null or not exists(select 1 from auth.users where id=p_driver_user_id) then raise exception 'Driver Auth user does not exist; create the account in Supabase Auth first'; end if;
 insert into public.pharmacy_members(pharmacy_id,user_id,role,active)
 values(p_pharmacy_id,p_driver_user_id,'driver',true)
 on conflict(pharmacy_id,user_id) do nothing;
 if not exists(select 1 from public.pharmacy_members where pharmacy_id=p_pharmacy_id and user_id=p_driver_user_id and role='driver') then
   raise exception 'This user already has a non-driver role in the pharmacy; use a separate driver account';
 end if;
 update public.pharmacy_members set active=true
 where pharmacy_id=p_pharmacy_id and user_id=p_driver_user_id and role='driver';
end;
$$;

create or replace function public.admin_assign_delivery(p_order_id uuid,p_driver_user_id uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v public.customer_orders%rowtype; v_delivery uuid;
begin
 select * into v from public.customer_orders where id=p_order_id for update;
 if not found or not public.has_pharmacy_role(v.pharmacy_id,array['owner','admin','delivery_manager']) then raise exception 'Order not found or not authorised'; end if;
 if v.fulfilment_type<>'delivery' then raise exception 'Pickup orders cannot be assigned to a driver'; end if;
 if v.status not in ('accepted','preparing','packed','assigned') then raise exception 'Accept and prepare the order before assigning a driver'; end if;
 if not exists(select 1 from public.pharmacy_members where pharmacy_id=v.pharmacy_id and user_id=p_driver_user_id and role='driver' and active) then raise exception 'Driver is not an active member of this pharmacy'; end if;
 insert into public.deliveries(pharmacy_id,order_id,driver_user_id,status,location_sharing)
 values(v.pharmacy_id,p_order_id,p_driver_user_id,'assigned',false)
 on conflict(order_id) do update set driver_user_id=excluded.driver_user_id,status='assigned',location_sharing=false,otp_hash=null,completed_at=null
 returning id into v_delivery;
 update public.customer_orders set status='assigned',updated_at=now() where id=p_order_id;
 insert into public.delivery_status_history(pharmacy_id,delivery_id,status,note,changed_by)
 values(v.pharmacy_id,v_delivery,'assigned','Assigned by pharmacy',auth.uid());
 return v_delivery;
end;
$$;

create or replace function public.admin_set_delivery_location_sharing(p_delivery_id uuid,p_enabled boolean)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare v public.deliveries%rowtype;
begin
 select * into v from public.deliveries where id=p_delivery_id for update;
 if not found or not public.has_pharmacy_role(v.pharmacy_id,array['owner','admin','delivery_manager']) then raise exception 'Delivery not found or not authorised'; end if;
 if p_enabled and (v.driver_user_id is null or v.status not in ('assigned','accepted','picked_up','out_for_delivery','arrived')) then raise exception 'Assign a driver and start the delivery before enabling location sharing'; end if;
 update public.deliveries set location_sharing=coalesce(p_enabled,false) where id=p_delivery_id;
end;
$$;

do $$
declare f text;
begin
 for f in select unnest(array[
  'admin_create_pharmacy(text,text,text,boolean)',
  'admin_add_medicine_batch(uuid,uuid,text,text,text,text,text,text,date,integer,numeric,numeric)',
  'admin_list_orders(uuid)',
  'admin_review_order(uuid,text)',
  'admin_add_driver_member(uuid,uuid)',
  'admin_assign_delivery(uuid,uuid)',
  'admin_set_delivery_location_sharing(uuid,boolean)'
 ]) loop
  execute format('revoke all on function public.%s from public,anon',f);
 end loop;
end $$;

grant execute on function public.admin_create_pharmacy(text,text,text,boolean) to authenticated;
grant execute on function public.admin_add_medicine_batch(uuid,uuid,text,text,text,text,text,text,date,integer,numeric,numeric) to authenticated;
grant execute on function public.admin_list_orders(uuid) to authenticated;
grant execute on function public.admin_review_order(uuid,text) to authenticated;
grant execute on function public.admin_add_driver_member(uuid,uuid) to authenticated;
grant execute on function public.admin_assign_delivery(uuid,uuid) to authenticated;
grant execute on function public.admin_set_delivery_location_sharing(uuid,boolean) to authenticated;
