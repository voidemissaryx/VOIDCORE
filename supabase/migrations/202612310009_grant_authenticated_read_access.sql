-- Restore table-level SELECT privileges for authenticated app users.
-- Row visibility remains restricted by the existing per-user RLS policies.
-- All writes continue to go through the authenticated Edge Functions.
grant select on table
  public.store_orders,
  public.store_payments,
  public.vcoin_wallets,
  public.vcoin_ledger,
  public.user_entitlements,
  public.store_gift_card_redemptions,
  public.vpn_connection_history
to authenticated;
