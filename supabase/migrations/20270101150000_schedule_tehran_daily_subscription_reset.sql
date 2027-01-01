-- Run the daily subscription reset at 00:00 Asia/Tehran (20:30 UTC).
create extension if not exists pg_cron with schema pg_catalog;

create or replace function public.voidcore_daily_subscription_reset()
returns integer
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $function$
declare
  v_user record;
  v_processed integer := 0;
begin
  perform set_config('request.jwt.claim.role','service_role',true);
  for v_user in
    select user_id from public.user_entitlements order by user_id
  loop
    perform public.voidcore_get_entitlement(v_user.user_id);
    v_processed := v_processed + 1;
  end loop;
  return v_processed;
end;
$function$;

revoke all on function public.voidcore_daily_subscription_reset() from public, anon, authenticated;
grant execute on function public.voidcore_daily_subscription_reset() to postgres;

select cron.schedule(
  'voidcore-tehran-daily-subscription-reset',
  '30 20 * * *',
  'select public.voidcore_daily_subscription_reset();'
);
