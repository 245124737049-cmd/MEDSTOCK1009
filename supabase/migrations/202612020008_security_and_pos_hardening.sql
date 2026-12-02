-- MEDSTOCK 3.0 security hardening and corrected transactional POS sale.
-- Keep temporary schemas behind the trusted public schema in every SECURITY DEFINER search path.
alter function public.is_pharmacy_member(uuid) set search_path=public,pg_temp;
alter function public.has_pharmacy_role(uuid,text[]) set search_path=public,pg_temp;
alter function public.driver_set_delivery_status(uuid,text,text) set search_path=public,pg_temp;
alter function public.create_delivery_otp(uuid) set search_path=public,pg_temp;
alter function public.complete_delivery_with_otp(uuid,text) set search_path=public,pg_temp;
alter function public.record_driver_location(uuid,double precision,double precision,double precision) set search_path=public,pg_temp;
alter function public.complete_medstock_sale(uuid,uuid,uuid,text,text,jsonb,text) set search_path=public,pg_temp;
alter function public.public_pharmacy_directory() set search_path=public,pg_temp;
alter function public.public_pharmacy_catalog(uuid,text) set search_path=public,pg_temp;
alter function public.customer_my_orders() set search_path=public,pg_temp;
alter function public.customer_delivery_tracking(uuid) set search_path=public,pg_temp;
alter function public.driver_my_deliveries() set search_path=public,pg_temp;

revoke all on function public.is_pharmacy_member(uuid) from public,anon;
revoke all on function public.has_pharmacy_role(uuid,text[]) from public,anon;
grant execute on function public.is_pharmacy_member(uuid) to authenticated;
grant execute on function public.has_pharmacy_role(uuid,text[]) to authenticated;

create or replace function public.complete_medstock_sale(
  p_pharmacy_id uuid,
  p_branch_id uuid,
  p_customer_id uuid,
  p_invoice_number text,
  p_idempotency_key text,
  p_items jsonb,
  p_payment_method text default 'cash'
) returns uuid
language plpgsql security definer set search_path=public,pg_temp
as $$
declare
  v_invoice_id uuid;
  v_item jsonb;
  v_batch public.medicine_batches%rowtype;
  v_qty integer;
  v_price numeric(12,2);
  v_subtotal numeric(12,2):=0;
  v_list_total numeric(12,2):=0;
begin
  if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','pharmacist','billing']) then
    raise exception 'Not authorised to complete sales for this pharmacy';
  end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) not between 1 and 128 then
    raise exception 'A valid idempotency key is required';
  end if;
  if p_invoice_number is null or length(trim(p_invoice_number)) not between 1 and 80 then
    raise exception 'A valid invoice number is required';
  end if;
  if p_payment_method is null or p_payment_method not in ('cash','upi','card','credit','other') then
    raise exception 'Unsupported payment method';
  end if;
  if p_branch_id is not null and not exists(
    select 1 from public.branches where id=p_branch_id and pharmacy_id=p_pharmacy_id and active
  ) then raise exception 'Branch does not belong to this pharmacy'; end if;
  if p_customer_id is not null and not exists(
    select 1 from public.customers where id=p_customer_id and pharmacy_id=p_pharmacy_id
  ) then raise exception 'Customer does not belong to this pharmacy'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then raise exception 'Invoice items must be an array'; end if;
  if jsonb_array_length(p_items) not between 1 and 100 then
    raise exception 'Invoice requires between 1 and 100 items';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_pharmacy_id::text||':'||p_idempotency_key,0));
  select id into v_invoice_id from public.invoices
   where pharmacy_id=p_pharmacy_id and idempotency_key=p_idempotency_key;
  if v_invoice_id is not null then return v_invoice_id; end if;

  insert into public.invoices(pharmacy_id,branch_id,customer_id,invoice_number,status,idempotency_key,created_by)
  values(p_pharmacy_id,p_branch_id,p_customer_id,trim(p_invoice_number),'draft',p_idempotency_key,auth.uid())
  returning id into v_invoice_id;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    begin
      v_qty := (v_item->>'quantity')::integer;
      v_price := (v_item->>'unit_price')::numeric;
    exception when others then
      raise exception 'Invalid invoice item quantity or price';
    end;
    if v_qty is null or v_qty <= 0 or v_qty>10000 or v_price is null or v_price < 0 then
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
    if not exists(select 1 from public.medicines m where m.id=v_batch.medicine_id and m.pharmacy_id=p_pharmacy_id) then
      raise exception 'Batch medicine does not belong to this pharmacy';
    end if;
    if v_price > v_batch.selling_price then raise exception 'Invoice price cannot exceed the batch selling price'; end if;
    if v_batch.quantity < v_qty then raise exception 'Insufficient stock'; end if;

    update public.medicine_batches set quantity=quantity-v_qty where id=v_batch.id;
    insert into public.invoice_items(invoice_id,medicine_id,batch_id,medicine_name_snapshot,batch_number_snapshot,quantity,unit_price,line_total)
    select v_invoice_id,m.id,v_batch.id,m.name,v_batch.batch_number,v_qty,v_price,v_qty*v_price
      from public.medicines m where m.id=v_batch.medicine_id;
    insert into public.stock_movements(pharmacy_id,branch_id,batch_id,movement_type,quantity_delta,reference_type,reference_id,performed_by)
    values(p_pharmacy_id,v_batch.branch_id,v_batch.id,'sale',-v_qty,'invoice',v_invoice_id,auth.uid());
    v_subtotal := v_subtotal + v_qty*v_price;
    v_list_total := v_list_total + v_qty*v_batch.selling_price;
  end loop;

  update public.invoices set subtotal=v_list_total,discount=v_list_total-v_subtotal,total=v_subtotal,status='completed',
    payment_status=case when p_payment_method='credit' then 'unpaid' else 'paid' end
  where id=v_invoice_id;
  if p_payment_method<>'credit' then
    insert into public.payments(pharmacy_id,invoice_id,method,amount)
    values(p_pharmacy_id,v_invoice_id,p_payment_method,v_subtotal);
  end if;
  insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id,details)
  values(p_pharmacy_id,auth.uid(),'sale_completed','invoice',v_invoice_id,jsonb_build_object('total',v_subtotal,'discount',v_list_total-v_subtotal));
  return v_invoice_id;
end;
$$;
revoke all on function public.complete_medstock_sale(uuid,uuid,uuid,text,text,jsonb,text) from public,anon;
grant execute on function public.complete_medstock_sale(uuid,uuid,uuid,text,text,jsonb,text) to authenticated;
