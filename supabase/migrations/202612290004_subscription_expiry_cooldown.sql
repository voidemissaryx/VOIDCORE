-- VOIDCORE subscription lifecycle and Tehran-day access rules.
-- Free quota resets at 00:00 Asia/Tehran. Paid plans never auto-renew.
-- When a paid subscription naturally expires, the account is Free with zero quota
-- for the remainder of that Tehran calendar day; normal Free quota starts next day.

create or replace function public.get_vpn_access()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, auth
as $$
declare
  v_user uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Tehran')::date;
  v_reset_at timestamptz;
  v_subscription public.user_subscriptions%rowtype;
  v_plan public.subscription_plans%rowtype;
  v_has_subscription boolean := false;
  v_has_active_plan boolean := false;
  v_is_unlimited boolean := false;
  v_expiry_cooldown boolean := false;
  v_used bigint := 0;
  v_limit bigint := 2000000000;
  v_name text := 'VOIDCORE Free';
  v_tier text := 'free';
  v_expires_at timestamptz := null;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  v_reset_at := ((v_today + 1)::timestamp at time zone 'Asia/Tehran');

  -- Mark naturally expired subscriptions so the latest subscription has an explicit state.
  update public.user_subscriptions
  set status = 'expired'
  where user_id = v_user
    and status = 'active'
    and expires_at <= now();

  -- Read the latest subscription, including its expiry, to detect the same-day cooldown.
  select *
    into v_subscription
  from public.user_subscriptions
  where user_id = v_user
  order by starts_at desc, created_at desc
  limit 1;
  v_has_subscription := found;

  if v_has_subscription then
    v_expires_at := v_subscription.expires_at;
    if v_subscription.status = 'active' and v_subscription.expires_at > now() then
      select * into v_plan
      from public.subscription_plans
      where id = v_subscription.plan_id;
      v_has_active_plan := found;
      if v_has_active_plan then
        v_limit := v_plan.daily_quota_bytes;
        v_name := v_plan.name;
        v_tier := v_plan.tier_key;
        v_is_unlimited := coalesce(v_subscription.is_unlimited_override, false);
      end if;
    elsif v_subscription.status = 'expired'
      and (v_subscription.expires_at at time zone 'Asia/Tehran')::date = v_today then
      -- Expiry penalty lasts only until the next Tehran midnight.
      v_expiry_cooldown := true;
      v_limit := 0;
    end if;
  end if;

  select coalesce(upload_bytes, 0) + coalesce(download_bytes, 0)
    into v_used
  from public.vpn_daily_usage
  where user_id = v_user and usage_date = v_today;
  v_used := coalesce(v_used, 0);

  return jsonb_build_object(
    'tier_key', v_tier,
    'plan_name', v_name,
    'is_unlimited', v_is_unlimited,
    'subscription_expired_today', v_expiry_cooldown,
    'daily_quota_bytes', case when v_is_unlimited then null else v_limit end,
    'used_bytes', v_used,
    'remaining_bytes', case when v_is_unlimited then null else greatest(v_limit - v_used, 0) end,
    'quota_exhausted', case when v_is_unlimited then false else (v_expiry_cooldown or v_used >= v_limit) end,
    'access_allowed', case when v_is_unlimited then true else (not v_expiry_cooldown and v_used < v_limit) end,
    'usage_date', v_today,
    'reset_at', v_reset_at,
    'subscription_expires_at', v_expires_at,
    'timezone', 'Asia/Tehran'
  );
end;
$$;

grant execute on function public.get_vpn_access() to authenticated;
