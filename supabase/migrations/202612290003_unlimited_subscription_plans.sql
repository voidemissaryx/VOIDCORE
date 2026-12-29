-- VOIDCORE: unlimited daily-data subscription variants for Plus and Pro.
-- Unlimited is represented explicitly; it is not implemented with an arbitrary large byte count.

alter table public.subscription_plans
  add column if not exists is_unlimited boolean not null default false;

alter table public.subscription_plans
  drop constraint if exists subscription_plans_daily_quota_bytes_check;
alter table public.subscription_plans
  add constraint subscription_plans_daily_quota_bytes_check
  check (daily_quota_bytes >= 0);

-- Eight optional unlimited variants. They are disabled until an admin configures prices
-- and enables payment methods in the Admin Store.
insert into public.subscription_plans
  (plan_code, tier_key, name, description, duration_days, daily_quota_bytes,
   is_unlimited, price_vcoin, price_cash, allow_vcoin, allow_manual_cash, is_active, sort_order)
values
  ('plus_unlimited_30',  'plus', 'VOIDCORE Plus Unlimited · 1 Month',  'Unlimited daily data · 30 days',  30, 0, true, 0, 0, false, false, false, 110),
  ('plus_unlimited_90',  'plus', 'VOIDCORE Plus Unlimited · 3 Months', 'Unlimited daily data · 90 days',  90, 0, true, 0, 0, false, false, false, 120),
  ('plus_unlimited_180', 'plus', 'VOIDCORE Plus Unlimited · 6 Months', 'Unlimited daily data · 180 days', 180, 0, true, 0, 0, false, false, false, 130),
  ('plus_unlimited_365', 'plus', 'VOIDCORE Plus Unlimited · 1 Year',   'Unlimited daily data · 365 days', 365, 0, true, 0, 0, false, false, false, 140),
  ('pro_unlimited_30',   'pro',  'VOIDCORE Pro Unlimited · 1 Month',   'Unlimited daily data · 30 days',  30, 0, true, 0, 0, false, false, false, 150),
  ('pro_unlimited_90',   'pro',  'VOIDCORE Pro Unlimited · 3 Months',  'Unlimited daily data · 90 days',  90, 0, true, 0, 0, false, false, false, 160),
  ('pro_unlimited_180',  'pro',  'VOIDCORE Pro Unlimited · 6 Months',  'Unlimited daily data · 180 days', 180, 0, true, 0, 0, false, false, false, 170),
  ('pro_unlimited_365',  'pro',  'VOIDCORE Pro Unlimited · 1 Year',    'Unlimited daily data · 365 days', 365, 0, true, 0, 0, false, false, false, 180)
on conflict (plan_code) where plan_code is not null do update
set tier_key = excluded.tier_key,
    name = excluded.name,
    description = excluded.description,
    duration_days = excluded.duration_days,
    daily_quota_bytes = excluded.daily_quota_bytes,
    is_unlimited = excluded.is_unlimited,
    sort_order = excluded.sort_order,
    updated_at = now();

create or replace function public.get_vpn_access()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, auth
as $$
declare
  v_user uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Tehran')::date;
  v_reset_at timestamptz;
  v_plan public.subscription_plans%rowtype;
  v_has_plan boolean := false;
  v_is_unlimited boolean := false;
  v_used bigint := 0;
  v_limit bigint := 2000000000; -- Free: 2 GB (decimal) per Tehran day.
  v_name text := 'VOIDCORE Free';
  v_tier text := 'free';
  v_expires_at timestamptz := null;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  v_reset_at := ((v_today + 1)::timestamp at time zone 'Asia/Tehran');

  select p.* into v_plan
  from public.user_subscriptions s
  join public.subscription_plans p on p.id = s.plan_id
  where s.user_id = v_user
    and s.status = 'active'
    and s.expires_at > now()
  order by s.starts_at desc, s.created_at desc
  limit 1;

  v_has_plan := found;
  if v_has_plan then
    v_limit := v_plan.daily_quota_bytes;
    v_is_unlimited := coalesce(v_plan.is_unlimited, false);
    v_name := v_plan.name;
    v_tier := v_plan.tier_key;
    select s.expires_at into v_expires_at
    from public.user_subscriptions s
    where s.user_id = v_user
      and s.status = 'active'
      and s.expires_at > now()
    order by s.starts_at desc, s.created_at desc
    limit 1;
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
    'daily_quota_bytes', case when v_is_unlimited then null else v_limit end,
    'used_bytes', v_used,
    'remaining_bytes', case when v_is_unlimited then null else greatest(v_limit - v_used, 0) end,
    'quota_exhausted', case when v_is_unlimited then false else v_used >= v_limit end,
    'access_allowed', case when v_is_unlimited then true else v_used < v_limit end,
    'usage_date', v_today,
    'reset_at', v_reset_at,
    'subscription_expires_at', v_expires_at,
    'timezone', 'Asia/Tehran'
  );
end;
$$;

grant execute on function public.get_vpn_access() to authenticated;
