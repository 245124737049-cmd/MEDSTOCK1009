-- Restrict normalized pharmacy records to audited, transactional RPC writes.
-- RLS remains enabled; these grants prevent browser clients from bypassing stock/order workflows.
revoke insert,update,delete on public.pharmacies from authenticated;
revoke insert,update,delete on public.pharmacy_members from authenticated;
revoke insert,update,delete on public.branches from authenticated;
revoke insert,update,delete on public.medicines from authenticated;
revoke insert,update,delete on public.medicine_batches from authenticated;
revoke insert,update,delete on public.stock_movements from authenticated;
revoke insert,update,delete on public.suppliers from authenticated;
revoke insert,update,delete on public.customers from authenticated;
revoke insert,update,delete on public.invoices from authenticated;
revoke insert,update,delete on public.invoice_items from authenticated;
revoke insert,update,delete on public.payments from authenticated;
revoke insert,update,delete on public.customer_orders from authenticated;
revoke insert,update,delete on public.customer_order_items from authenticated;
revoke insert,update,delete on public.deliveries from authenticated;
revoke insert,update,delete on public.delivery_status_history from authenticated;
revoke insert,update,delete on public.driver_locations from authenticated;
revoke insert,update,delete on public.notifications from authenticated;
revoke insert,update,delete on public.audit_logs from authenticated;

grant select on
 public.pharmacies,public.pharmacy_members,public.branches,public.medicines,
 public.medicine_batches,public.stock_movements,public.suppliers,public.customers,
 public.invoices,public.invoice_items,public.payments,public.customer_orders,
 public.customer_order_items,public.deliveries,public.delivery_status_history,
 public.driver_locations,public.notifications,public.audit_logs
to authenticated;

-- All operational writes must use the validated SECURITY DEFINER RPCs.
-- Add new write workflows as RPCs rather than granting direct table mutation.
