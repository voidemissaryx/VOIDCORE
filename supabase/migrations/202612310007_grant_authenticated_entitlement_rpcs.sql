-- These SECURITY DEFINER RPCs enforce auth.uid() = p_user_id internally.
-- Granting EXECUTE to authenticated enables the app to call them with the user's JWT.
revoke all on function public.voidcore_get_entitlement(uuid) from public, anon;
revoke all on function public.voidcore_record_usage(uuid, bigint) from public, anon;
grant execute on function public.voidcore_get_entitlement(uuid) to authenticated;
grant execute on function public.voidcore_record_usage(uuid, bigint) to authenticated;