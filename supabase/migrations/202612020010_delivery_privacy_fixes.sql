-- Stop sharing GPS after failed delivery and prevent stale locations from a prior driver appearing.
create or replace function public.driver_set_delivery_status(p_delivery_id uuid,p_new_status text,p_note text default null)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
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
  update public.deliveries
    set status=p_new_status,
        location_sharing=case when p_new_status='failed' then false else location_sharing end
    where id=p_delivery_id;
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
$$;
revoke all on function public.driver_set_delivery_status(uuid,text,text) from public,anon;
grant execute on function public.driver_set_delivery_status(uuid,text,text) to authenticated;

create or replace function public.customer_delivery_tracking(p_order_id uuid)
returns table(delivery_status text,latitude double precision,longitude double precision,location_recorded_at timestamptz)
language sql stable security definer set search_path=public,pg_temp
as $$
  select d.status,loc.latitude,loc.longitude,loc.recorded_at
  from public.deliveries d
  join public.customer_orders o on o.id=d.order_id
  join public.customers c on c.id=o.customer_id
  left join lateral (
    select dl.latitude,dl.longitude,dl.recorded_at
    from public.driver_locations dl
    where dl.delivery_id=d.id and dl.driver_user_id=d.driver_user_id
    order by dl.recorded_at desc limit 1
  ) loc on true
  where o.id=p_order_id and c.auth_user_id=auth.uid()
    and d.location_sharing=true
  limit 1;
$$;
revoke all on function public.customer_delivery_tracking(uuid) from public,anon;
grant execute on function public.customer_delivery_tracking(uuid) to authenticated;
