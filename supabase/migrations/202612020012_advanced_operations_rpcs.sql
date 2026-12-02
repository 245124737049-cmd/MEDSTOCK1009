-- MEDSTOCK 3.0 advanced operational transactions.
create or replace function public.admin_create_purchase_order(
 p_pharmacy_id uuid,p_branch_id uuid,p_supplier_id uuid,p_expected_date date,p_notes text,p_items jsonb
) returns uuid
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_po uuid; v_item jsonb; v_medicine uuid; v_qty integer; v_cost numeric; v_sell numeric; v_count integer:=0;
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','inventory']) then raise exception 'Not authorised to create purchase orders'; end if;
 if not exists(select 1 from public.suppliers where id=p_supplier_id and pharmacy_id=p_pharmacy_id) then raise exception 'Supplier does not belong to this pharmacy'; end if;
 if p_branch_id is not null and not exists(select 1 from public.branches where id=p_branch_id and pharmacy_id=p_pharmacy_id and active) then raise exception 'Invalid branch'; end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Purchase order lines must be an array'; end if;
 if jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>100 then raise exception 'Add between 1 and 100 purchase lines'; end if;
 insert into public.purchase_orders(pharmacy_id,branch_id,supplier_id,po_number,status,expected_date,notes,created_by)
 values(p_pharmacy_id,p_branch_id,p_supplier_id,'PO-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),'submitted',p_expected_date,p_notes,auth.uid())
 returning id into v_po;
 for v_item in select value from jsonb_array_elements(p_items) loop
  v_count:=v_count+1;
  begin v_medicine:=(v_item->>'medicine_id')::uuid;v_qty:=(v_item->>'quantity')::integer;v_cost:=(v_item->>'unit_cost')::numeric;v_sell:=(v_item->>'selling_price')::numeric;
  exception when others then raise exception 'Invalid purchase line %',v_count; end;
  if v_qty is null or v_qty<1 or v_cost is null or v_cost<0 or v_sell is null or v_sell<0 then raise exception 'Invalid purchase line %',v_count; end if;
  if not exists(select 1 from public.medicines where id=v_medicine and pharmacy_id=p_pharmacy_id) then raise exception 'Medicine does not belong to this pharmacy'; end if;
  insert into public.purchase_order_items(purchase_order_id,medicine_id,ordered_quantity,unit_cost,selling_price)
  values(v_po,v_medicine,v_qty,v_cost,v_sell);
 end loop;
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id)
 values(p_pharmacy_id,auth.uid(),'purchase_order_created','purchase_order',v_po);
 return v_po;
end;
$$;

create or replace function public.admin_receive_purchase_order(p_purchase_order_id uuid,p_receipts jsonb)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_po public.purchase_orders%rowtype; v_item public.purchase_order_items%rowtype; v_json jsonb; v_existing public.medicine_batches%rowtype;
 v_item_id uuid; v_qty integer; v_batch_no text; v_expiry date; v_batch_id uuid; v_status text; v_all_received boolean;
begin
 select * into v_po from public.purchase_orders where id=p_purchase_order_id for update;
 if not found or not public.has_pharmacy_role(v_po.pharmacy_id,array['owner','admin','inventory']) then raise exception 'Purchase order not found or not authorised'; end if;
 if v_po.status not in ('submitted','partially_received') then raise exception 'Purchase order is not open for receiving'; end if;
 if p_receipts is null or jsonb_typeof(p_receipts)<>'array' then raise exception 'Receipt lines must be an array'; end if;
 if jsonb_array_length(p_receipts)<1 or jsonb_array_length(p_receipts)>100 then raise exception 'Invalid receipt line count'; end if;
 for v_json in select value from jsonb_array_elements(p_receipts) loop
  begin v_item_id:=(v_json->>'item_id')::uuid;v_qty:=(v_json->>'quantity')::integer;v_batch_no:=trim(v_json->>'batch_number');v_expiry:=(v_json->>'expiry_date')::date;
  exception when others then raise exception 'Invalid goods receipt line'; end;
  select * into v_item from public.purchase_order_items where id=v_item_id and purchase_order_id=p_purchase_order_id for update;
  if not found then raise exception 'Purchase order line not found'; end if;
  if v_qty is null or v_qty<1 or v_qty>(v_item.ordered_quantity-v_item.received_quantity) then raise exception 'Received quantity exceeds outstanding purchase quantity'; end if;
  if v_batch_no is null or v_batch_no='' or v_expiry is null then raise exception 'Batch number and expiry are required'; end if;
  v_status:=case when v_expiry<current_date then 'quarantined' else 'available' end;
  select * into v_existing from public.medicine_batches
   where pharmacy_id=v_po.pharmacy_id and branch_id is not distinct from v_po.branch_id
     and medicine_id=v_item.medicine_id and batch_number=v_batch_no for update;
  if not found then
   insert into public.medicine_batches(pharmacy_id,branch_id,medicine_id,batch_number,expiry_date,quantity,purchase_price,selling_price,status)
   values(v_po.pharmacy_id,v_po.branch_id,v_item.medicine_id,v_batch_no,v_expiry,v_qty,v_item.unit_cost,v_item.selling_price,v_status)
   returning id into v_batch_id;
  else
   if v_existing.expiry_date<>v_expiry or v_existing.purchase_price<>v_item.unit_cost or v_existing.selling_price<>v_item.selling_price then
    raise exception 'Existing batch number has different expiry or price details';
   end if;
   v_batch_id:=v_existing.id;
   update public.medicine_batches set quantity=quantity+v_qty,
     status=case when status in ('recalled','quarantined','damaged','disposed') then status when v_expiry<current_date then 'quarantined' else 'available' end
   where id=v_batch_id;
  end if;
  update public.purchase_order_items set received_quantity=received_quantity+v_qty where id=v_item.id;
  insert into public.stock_movements(pharmacy_id,branch_id,batch_id,movement_type,quantity_delta,reference_type,reference_id,performed_by)
  values(v_po.pharmacy_id,v_po.branch_id,v_batch_id,'purchase',v_qty,'purchase_order',p_purchase_order_id,auth.uid());
 end loop;
 select bool_and(received_quantity=ordered_quantity) into v_all_received from public.purchase_order_items where purchase_order_id=p_purchase_order_id;
 update public.purchase_orders set status=case when v_all_received then 'received' else 'partially_received' end,updated_at=now() where id=p_purchase_order_id;
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id)
 values(v_po.pharmacy_id,auth.uid(),'purchase_order_received','purchase_order',p_purchase_order_id);
end;
$$;

create or replace function public.admin_transfer_stock(p_pharmacy_id uuid,p_from_branch_id uuid,p_to_branch_id uuid,p_batch_id uuid,p_quantity integer,p_notes text default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_batch public.medicine_batches%rowtype; v_dest_batch public.medicine_batches%rowtype; v_dest uuid; v_transfer uuid;
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','inventory']) then raise exception 'Not authorised to transfer stock'; end if;
 if p_quantity is null or p_quantity<1 then raise exception 'Transfer quantity must be positive'; end if;
 if p_from_branch_id=p_to_branch_id or not exists(select 1 from public.branches where id=p_from_branch_id and pharmacy_id=p_pharmacy_id and active)
  or not exists(select 1 from public.branches where id=p_to_branch_id and pharmacy_id=p_pharmacy_id and active) then raise exception 'Invalid transfer branches'; end if;
 select * into v_batch from public.medicine_batches where id=p_batch_id and pharmacy_id=p_pharmacy_id and branch_id=p_from_branch_id for update;
 if not found or v_batch.status<>'available' or v_batch.expiry_date<current_date then raise exception 'Source batch is unavailable'; end if;
 if v_batch.quantity<p_quantity then raise exception 'Insufficient source stock'; end if;
 update public.medicine_batches set quantity=quantity-p_quantity where id=p_batch_id;
 select * into v_dest_batch from public.medicine_batches where pharmacy_id=p_pharmacy_id and branch_id=p_to_branch_id and medicine_id=v_batch.medicine_id and batch_number=v_batch.batch_number for update;
 if not found then
  insert into public.medicine_batches(pharmacy_id,branch_id,medicine_id,batch_number,expiry_date,quantity,purchase_price,selling_price,status)
  values(p_pharmacy_id,p_to_branch_id,v_batch.medicine_id,v_batch.batch_number,v_batch.expiry_date,p_quantity,v_batch.purchase_price,v_batch.selling_price,v_batch.status)
  returning id into v_dest;
 else
  if v_dest_batch.status<>'available' or v_dest_batch.expiry_date<>v_batch.expiry_date
     or v_dest_batch.purchase_price<>v_batch.purchase_price or v_dest_batch.selling_price<>v_batch.selling_price then
   raise exception 'Destination batch conflicts with existing batch details or status';
  end if;
  v_dest:=v_dest_batch.id;
  update public.medicine_batches set quantity=quantity+p_quantity where id=v_dest;
 end if;
 insert into public.stock_transfers(pharmacy_id,transfer_number,from_branch_id,to_branch_id,status,notes,created_by)
 values(p_pharmacy_id,'TR-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),p_from_branch_id,p_to_branch_id,'completed',p_notes,auth.uid())
 returning id into v_transfer;
 insert into public.stock_transfer_items(transfer_id,source_batch_id,destination_batch_id,quantity) values(v_transfer,p_batch_id,v_dest,p_quantity);
 insert into public.stock_movements(pharmacy_id,branch_id,batch_id,movement_type,quantity_delta,reference_type,reference_id,performed_by)
 values(p_pharmacy_id,p_from_branch_id,p_batch_id,'transfer_out',-p_quantity,'stock_transfer',v_transfer,auth.uid()),
       (p_pharmacy_id,p_to_branch_id,v_dest,'transfer_in',p_quantity,'stock_transfer',v_transfer,auth.uid());
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id)
 values(p_pharmacy_id,auth.uid(),'stock_transferred','stock_transfer',v_transfer);
 return v_transfer;
end;
$$;

create or replace function public.admin_create_recall(p_pharmacy_id uuid,p_medicine_id uuid,p_batch_number text,p_reference text,p_reason text)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_recall uuid; v_count integer;
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','pharmacist','inventory']) then raise exception 'Not authorised to create recalls'; end if;
 if not exists(select 1 from public.medicines where id=p_medicine_id and pharmacy_id=p_pharmacy_id) then raise exception 'Medicine does not belong to this pharmacy'; end if;
 if length(trim(coalesce(p_batch_number,'')))=0 or length(trim(coalesce(p_reason,'')))=0 then raise exception 'Batch number and recall reason are required'; end if;
 update public.medicine_batches set status='recalled' where pharmacy_id=p_pharmacy_id and medicine_id=p_medicine_id and batch_number=trim(p_batch_number) and status not in ('disposed','damaged');
 get diagnostics v_count=row_count;
 if v_count=0 then raise exception 'No matching batch found'; end if;
 insert into public.medicine_recalls(pharmacy_id,medicine_id,batch_number,recall_reference,reason,created_by)
 values(p_pharmacy_id,p_medicine_id,trim(p_batch_number),p_reference,trim(p_reason),auth.uid()) returning id into v_recall;
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id,details)
 values(p_pharmacy_id,auth.uid(),'medicine_batch_recalled','medicine_recall',v_recall,jsonb_build_object('batches_affected',v_count));
 return v_recall;
end;
$$;

create or replace function public.admin_create_return(p_invoice_id uuid,p_reason text,p_items jsonb)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_invoice public.invoices%rowtype; v_return uuid; v_json jsonb; v_invoice_item public.invoice_items%rowtype;
 v_item_id uuid; v_qty integer; v_returned integer; v_count integer:=0;
begin
 select * into v_invoice from public.invoices where id=p_invoice_id for update;
 if not found or not public.has_pharmacy_role(v_invoice.pharmacy_id,array['owner','admin','pharmacist','billing']) then raise exception 'Invoice not found or not authorised'; end if;
 if v_invoice.status not in ('completed','partially_refunded') then raise exception 'Only completed invoices can be returned'; end if;
 if length(trim(coalesce(p_reason,'')))=0 then raise exception 'Return reason is required'; end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Return items must be an array'; end if;
 if jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>100 then raise exception 'Invalid return item count'; end if;
 insert into public.sales_returns(pharmacy_id,branch_id,invoice_id,return_number,reason,created_by)
 values(v_invoice.pharmacy_id,v_invoice.branch_id,p_invoice_id,'RT-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),trim(p_reason),auth.uid())
 returning id into v_return;
 for v_json in select value from jsonb_array_elements(p_items) loop
  begin v_item_id:=(v_json->>'invoice_item_id')::uuid;v_qty:=(v_json->>'quantity')::integer;
  exception when others then raise exception 'Invalid return line'; end;
  select * into v_invoice_item from public.invoice_items where id=v_item_id and invoice_id=p_invoice_id for update;
  if not found or v_qty is null or v_qty<1 then raise exception 'Invalid invoice item or quantity'; end if;
  select coalesce(sum(ri.quantity),0) into v_returned
   from public.sales_return_items ri join public.sales_returns sr on sr.id=ri.return_id
   where ri.invoice_item_id=v_item_id and sr.status<>'rejected';
  if v_returned+v_qty>v_invoice_item.quantity then raise exception 'Return quantity exceeds sold quantity'; end if;
  insert into public.sales_return_items(return_id,invoice_item_id,batch_id,quantity,refund_amount)
  values(v_return,v_item_id,v_invoice_item.batch_id,v_qty,v_qty*v_invoice_item.unit_price);
  v_count:=v_count+1;
 end loop;
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id)
 values(v_invoice.pharmacy_id,auth.uid(),'return_requested','sales_return',v_return);
 return v_return;
end;
$$;

create or replace function public.admin_complete_return(p_return_id uuid,p_approve boolean,p_restock boolean,p_method text default 'cash')
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_return public.sales_returns%rowtype; v_line public.sales_return_items%rowtype; v_total numeric(12,2):=0; v_paid numeric(12,2):=0; v_refunded numeric(12,2):=0; v_invoice_total numeric(12,2):=0;
begin
 select * into v_return from public.sales_returns where id=p_return_id for update;
 if not found or not public.has_pharmacy_role(v_return.pharmacy_id,array['owner','admin','pharmacist','billing']) then raise exception 'Return not found or not authorised'; end if;
 if v_return.status<>'pending' then raise exception 'Return has already been processed'; end if;
 if not coalesce(p_approve,false) then
  update public.sales_returns set status='rejected' where id=p_return_id;
  return;
 end if;
 if p_method is null or p_method not in ('cash','upi','card','credit','other') then raise exception 'Invalid refund method'; end if;
 for v_line in select * from public.sales_return_items where return_id=p_return_id for update loop
  select * into v_batch from public.medicine_batches where id=v_line.batch_id for update;
  if p_restock then
   if v_batch.status<>'available' or v_batch.expiry_date<current_date then raise exception 'Expired, recalled or quarantined returned stock cannot be restocked'; end if;
   update public.medicine_batches set quantity=quantity+v_line.quantity where id=v_batch.id;
   insert into public.stock_movements(pharmacy_id,branch_id,batch_id,movement_type,quantity_delta,reference_type,reference_id,performed_by)
   values(v_return.pharmacy_id,v_batch.branch_id,v_batch.id,'return',v_line.quantity,'sales_return',p_return_id,auth.uid());
   update public.sales_return_items set restocked=true where id=v_line.id;
  end if;
  v_total:=v_total+v_line.refund_amount;
 end loop;
 select coalesce(sum(amount),0) into v_paid from public.payments where invoice_id=v_return.invoice_id;
 select coalesce(sum(r.amount),0) into v_refunded
   from public.refunds r join public.sales_returns sr on sr.id=r.return_id
   where sr.invoice_id=v_return.invoice_id;
 select total into v_invoice_total from public.invoices where id=v_return.invoice_id;
 if v_paid < v_refunded+v_total then raise exception 'Refund cannot exceed the amount actually paid'; end if;
 insert into public.refunds(pharmacy_id,return_id,method,amount,created_by)
 values(v_return.pharmacy_id,p_return_id,p_method,v_total,auth.uid());
 update public.sales_returns set status='completed',completed_at=now() where id=p_return_id;
 update public.invoices set
   status=case when v_refunded+v_total>=v_invoice_total then 'refunded' else 'partially_refunded' end,
   payment_status=case when v_refunded+v_total>=v_paid then 'refunded' else 'partial' end
 where id=v_return.invoice_id;
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id,details)
 values(v_return.pharmacy_id,auth.uid(),'return_completed','sales_return',p_return_id,jsonb_build_object('refund_amount',v_total,'restocked',p_restock));
end;
$$;

create or replace function public.admin_record_expense(p_pharmacy_id uuid,p_branch_id uuid,p_category text,p_description text,p_amount numeric,p_expense_date date default current_date,p_reference text default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_id uuid;
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin']) then raise exception 'Not authorised to record expenses'; end if;
 if length(trim(coalesce(p_category,'')))=0 or p_amount is null or p_amount<=0 then raise exception 'Expense category and positive amount are required'; end if;
 if p_branch_id is not null and not exists(select 1 from public.branches where id=p_branch_id and pharmacy_id=p_pharmacy_id) then raise exception 'Invalid branch'; end if;
 insert into public.expenses(pharmacy_id,branch_id,category,description,amount,expense_date,reference,created_by)
 values(p_pharmacy_id,p_branch_id,trim(p_category),p_description,p_amount,coalesce(p_expense_date,current_date),p_reference,auth.uid()) returning id into v_id;
 return v_id;
end;
$$;

create or replace function public.admin_clock_attendance(p_pharmacy_id uuid,p_branch_id uuid,p_action text,p_note text default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_id uuid;
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','pharmacist','inventory','billing','delivery_manager','driver']) then raise exception 'Not an active pharmacy staff member'; end if;
 if p_branch_id is not null and not exists(select 1 from public.branches where id=p_branch_id and pharmacy_id=p_pharmacy_id) then raise exception 'Invalid branch'; end if;
 if p_action='clock_in' then
  insert into public.staff_attendance(pharmacy_id,branch_id,user_id,note) values(p_pharmacy_id,p_branch_id,auth.uid(),p_note) returning id into v_id;
 elsif p_action='clock_out' then
  update public.staff_attendance set clock_out=now(),note=coalesce(p_note,note)
   where pharmacy_id=p_pharmacy_id and user_id=auth.uid() and clock_out is null returning id into v_id;
  if v_id is null then raise exception 'No open shift to clock out'; end if;
 else raise exception 'Action must be clock_in or clock_out'; end if;
 return v_id;
end;
$$;

create or replace function public.admin_create_reminder(p_pharmacy_id uuid,p_title text,p_description text,p_due_at timestamptz,p_assigned_to uuid default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_id uuid;
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','pharmacist','inventory','billing','delivery_manager']) then raise exception 'Not authorised to create reminders'; end if;
 if length(trim(coalesce(p_title,''))) not between 1 and 160 then raise exception 'Reminder title is required'; end if;
 if p_assigned_to is not null and not exists(select 1 from public.pharmacy_members where pharmacy_id=p_pharmacy_id and user_id=p_assigned_to and active) then raise exception 'Assignee is not an active pharmacy member'; end if;
 insert into public.reminders(pharmacy_id,title,description,due_at,assigned_to,created_by)
 values(p_pharmacy_id,trim(p_title),p_description,p_due_at,p_assigned_to,auth.uid()) returning id into v_id;
 return v_id;
end;
$$;

create or replace function public.admin_complete_reminder(p_reminder_id uuid)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare v public.reminders%rowtype;
begin
 select * into v from public.reminders where id=p_reminder_id for update;
 if not found or not (public.has_pharmacy_role(v.pharmacy_id,array['owner','admin']) or v.assigned_to=auth.uid()) then raise exception 'Reminder not found or not authorised'; end if;
 update public.reminders set status='completed',completed_at=now() where id=p_reminder_id and status='open';
end;
$$;

create or replace function public.admin_adjust_loyalty(p_pharmacy_id uuid,p_customer_id uuid,p_points_delta integer,p_reason text,p_reference_type text default null,p_reference_id uuid default null)
returns bigint language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_account uuid; v_balance bigint;
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin','billing']) then raise exception 'Not authorised to adjust loyalty points'; end if;
 if p_points_delta is null or p_points_delta=0 or length(trim(coalesce(p_reason,'')))=0 then raise exception 'Non-zero points and a reason are required'; end if;
 if not exists(select 1 from public.customers where id=p_customer_id and pharmacy_id=p_pharmacy_id) then raise exception 'Customer does not belong to this pharmacy'; end if;
 insert into public.loyalty_accounts(pharmacy_id,customer_id) values(p_pharmacy_id,p_customer_id)
 on conflict(pharmacy_id,customer_id) do nothing;
 select id,points_balance into v_account,v_balance from public.loyalty_accounts where pharmacy_id=p_pharmacy_id and customer_id=p_customer_id for update;
 if v_balance+p_points_delta<0 then raise exception 'Insufficient loyalty points'; end if;
 update public.loyalty_accounts set points_balance=points_balance+p_points_delta,
   lifetime_earned=lifetime_earned+greatest(p_points_delta,0),updated_at=now() where id=v_account
 returning points_balance into v_balance;
 insert into public.loyalty_ledger(pharmacy_id,loyalty_account_id,points_delta,reason,reference_type,reference_id,created_by)
 values(p_pharmacy_id,v_account,p_points_delta,trim(p_reason),p_reference_type,p_reference_id,auth.uid());
 return v_balance;
end;
$$;

do $$
declare f text;
begin
 for f in select unnest(array[
  'admin_create_purchase_order(uuid,uuid,uuid,date,text,jsonb)',
  'admin_receive_purchase_order(uuid,jsonb)',
  'admin_transfer_stock(uuid,uuid,uuid,uuid,integer,text)',
  'admin_create_recall(uuid,uuid,text,text,text)',
  'admin_create_return(uuid,text,jsonb)',
  'admin_complete_return(uuid,boolean,boolean,text)',
  'admin_record_expense(uuid,uuid,text,text,numeric,date,text)',
  'admin_clock_attendance(uuid,uuid,text,text)',
  'admin_create_reminder(uuid,text,text,timestamp with time zone,uuid)',
  'admin_complete_reminder(uuid)',
  'admin_adjust_loyalty(uuid,uuid,integer,text,text,uuid)'
 ]) loop execute format('revoke all on function public.%s from public,anon',f); end loop;
end $$;
grant execute on function public.admin_create_purchase_order(uuid,uuid,uuid,date,text,jsonb) to authenticated;
grant execute on function public.admin_receive_purchase_order(uuid,jsonb) to authenticated;
grant execute on function public.admin_transfer_stock(uuid,uuid,uuid,uuid,integer,text) to authenticated;
grant execute on function public.admin_create_recall(uuid,uuid,text,text,text) to authenticated;
grant execute on function public.admin_create_return(uuid,text,jsonb) to authenticated;
grant execute on function public.admin_complete_return(uuid,boolean,boolean,text) to authenticated;
grant execute on function public.admin_record_expense(uuid,uuid,text,text,numeric,date,text) to authenticated;
grant execute on function public.admin_clock_attendance(uuid,uuid,text,text) to authenticated;
grant execute on function public.admin_create_reminder(uuid,text,text,timestamptz,uuid) to authenticated;
grant execute on function public.admin_complete_reminder(uuid) to authenticated;
grant execute on function public.admin_adjust_loyalty(uuid,uuid,integer,text,text,uuid) to authenticated;
