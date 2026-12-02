-- MEDSTOCK 3.0 explicit table privileges.
-- RLS policies in 202612020001 remain the row/role authorization boundary.
grant select, insert, update, delete on
  public.pharmacies,
  public.pharmacy_members,
  public.branches,
  public.medicines,
  public.medicine_batches,
  public.stock_movements,
  public.suppliers,
  public.customers,
  public.invoices,
  public.invoice_items,
  public.payments,
  public.customer_orders,
  public.customer_order_items,
  public.deliveries,
  public.delivery_status_history,
  public.driver_locations,
  public.notifications,
  public.audit_logs
to authenticated;

-- Narrow driver write privileges: state transitions and GPS writes go through checked RPCs.
revoke insert, update, delete on public.deliveries from authenticated;
grant select on public.deliveries to authenticated;
revoke update, delete on public.delivery_status_history from authenticated;
grant select, insert on public.delivery_status_history to authenticated;
revoke update, delete on public.driver_locations from authenticated;
grant select, insert on public.driver_locations to authenticated;
