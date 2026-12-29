-- VOIDCORE 2.4.0 subscription catalog and daily quota foundation.
-- Daily usage is written only by a trusted server-side collector. Do not grant clients
-- direct write access to vpn_daily_usage: client-reported counters are tamperable.

alter table public.subscription_plans
  add column if not exists plan_code text,
  add column if not exists tier_key text not null default 'plus',
  add column if not exists daily_quota_bytes bigint not null default 5000000000,
  add column if not exists max_devices integer,
  add column if not exists connection_priority integer not null default 0;

alter table public.subscription_plans
  drop constraint if exists subscription_plans_tier_key_check;
alter table public.subscription_plans
  add constraint subscription_plans_tier_key_check
  check (tier_key in ('plus', 'pro'));

alter table public.subscription_plans
  drop constraint if exists subscription_plans_daily_quota_bytes_check;
alter table public.subscription_plans
  add constraint subscription_plans_daily_quota_bytes_check
  check (daily_quota_bytes > 0);

create unique index if not exists subscription_plans_plan_code_uidx
  on public.subscription_plans(plan_code)
  where plan_code is not null;

-- The eight purchasable plan variants. They remain inactive until an administrator
-- configures prices and enables at least one payment method for each plan.
insert into public.subscription_plans
  (plan_code, tier_key, name, description, duration_days, daily_quota_bytes,
   price_vcoin, price_cash, allow_vcoin, allow_manual_cash, is_active, sort_order)
values
  ('plus_30',  'plus', 'VOIDCORE Plus · 1 Month',  '50 GB daily quota · 30 days',  30,  50000000000, 0, 0, false, false, false, 10),
  ('plus_90',  'plus', 'VOIDCORE Plus · 3 Months', '50 GB daily quota · 90 days',  90,  50000000000, 0, 0, false, false, false, 20),
  ('plus_180', 'plus', 'VOIDCORE Plus · 6 Months', '50 GB daily quota · 180 days', 180, 50000000000, 0, 0, false, false, false, 30),
  ('plus_365', 'plus', 'VOIDCORE Plus · 1 Year',   '50 GB daily quota · 365 days', 365, 50000000000, 0, 0, false, false, false, 40),
  ('pro_30',   'pro',  'VOIDCORE Pro · 1 Month',   '150 GB daily quota · 30 days',  30, 150000000000, 0, 0, false, false, false, 50),
  ('pro_90',   'pro',  'VOIDCORE Pro · 3 Months',  '150 GB daily quota · 90 days',  90, 150000000000, 0, 0, false, false, false, 60),
  ('pro_180',  'pro',  'VOIDCORE Pro · 6 Months',  '150 GB daily quota · 180 days', 180, 150000000000, 0, 0, false, false, false, 70),
  ('pro_365',  'pro',  'VOIDCORE Pro · 1 Year',    '150 GB daily quota · 365 days', 365, 150000000000, 0, 0, false, false, false, 80)
on conflict (plan_code) where plan_code is not null do update
set tier_key = excluded.tier_key,
    name = excluded.name,
    description = excluded.description,
    duration_days = excluded.duration_days,
    daily_quota_bytes = excluded.daily_quota_bytes,
    sort_order = excluded.sort_order,
    updated_at = now();

-- Usage is keyed by the Tehran calendar date, so the daily window changes at 00:00 Asia/Tehran.
create table if not exists public.vpn_daily_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null,
  upload_bytes bigint not null default 0 check (upload_bytes >= 0),
  download_bytes bigint not null default 0 check (download_bytes >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, usage_date)
);

alter table public.vpn_daily_usage enable row level security;
revoke all on public.vpn_daily_usage from anon, authenticated;

-- The client can read its current entitlement, but cannot write or reset usage.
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
  v_used bigint := 0;
  v_limit bigint := 5000000000; -- Free: 5 GB (decimal) per Tehran day.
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
    'daily_quota_bytes', v_limit,
    'used_bytes', v_used,
    'remaining_bytes', greatest(v_limit - v_used, 0),
    'quota_exhausted', v_used >= v_limit,
    'access_allowed', v_used < v_limit,
    'usage_date', v_today,
    'reset_at', v_reset_at,
    'subscription_expires_at', v_expires_at,
    'timezone', 'Asia/Tehran'
  );
end;
$$;

grant execute on function public.get_vpn_access() to authenticated;
