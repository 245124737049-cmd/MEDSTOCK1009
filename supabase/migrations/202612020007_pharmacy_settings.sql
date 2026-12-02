create or replace function public.admin_set_pharmacy_settings(
 p_pharmacy_id uuid,p_is_public boolean,p_delivery_enabled boolean
) returns void
language plpgsql security definer set search_path=public,pg_temp
as $$
begin
 if not public.has_pharmacy_role(p_pharmacy_id,array['owner','admin']) then raise exception 'Only pharmacy owners or admins can change public settings'; end if;
 update public.pharmacies set is_public=coalesce(p_is_public,false),delivery_enabled=coalesce(p_delivery_enabled,false),updated_at=now()
 where id=p_pharmacy_id;
 if not found then raise exception 'Pharmacy not found'; end if;
 insert into public.audit_logs(pharmacy_id,actor_user_id,action,entity_type,entity_id,details)
 values(p_pharmacy_id,auth.uid(),'pharmacy_settings_changed','pharmacy',p_pharmacy_id,
        jsonb_build_object('is_public',p_is_public,'delivery_enabled',p_delivery_enabled));
end;
$$;
revoke all on function public.admin_set_pharmacy_settings(uuid,boolean,boolean) from public,anon;
grant execute on function public.admin_set_pharmacy_settings(uuid,boolean,boolean) to authenticated;
