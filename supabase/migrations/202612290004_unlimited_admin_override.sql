-- VOIDCORE: administrator-only Unlimited subscription grants.
-- Unlimited is stored on the individual subscription, never in the public Store catalog.
alter table public.user_subscriptions
  add column if not exists is_unlimited_override boolean not null default false;

alter table public.subscription_plans
  drop constraint if exists subscription_plans_daily_quota_bytes_check;
alter table public.subscription_plans
  add constraint subscription_plans_daily_quota_bytes_check check (daily_quota_bytes > 0);

drop function if exists public.admin_grant_subscription(uuid, uuid, integer);
create or replace function public.admin_grant_subscription(
  p_user_id uuid, p_plan_id uuid, p_duration_days integer, p_is_unlimited boolean default false
) returns uuid language plpgsql security definer set search_path = public
as $$
declare
  v_admin uuid := auth.uid(); v_order uuid; v_expiry timestamptz; v_plan_name text; v_tier text;
begin
  if v_admin is null or not public.is_voidcore_admin('manage_accounts') then raise exception 'Manage accounts permission required'; end if;
  if p_duration_days < 1 or p_duration_days > 3650 then raise exception 'Invalid duration'; end if;
  select name, tier_key into v_plan_name, v_tier from public.subscription_plans where id=p_plan_id and tier_key in ('plus','pro');
  if not found then raise exception 'Plus or Pro subscription plan not found'; end if;
  insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_vcoin,amount_cash,status,completed_at)
  values(p_user_id,'subscription',p_plan_id,p_duration_days,'vcoin',0,0,'completed',now()) returning id into v_order;
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry from public.user_subscriptions where user_id=p_user_id and status='active';
  update public.user_subscriptions set status='expired' where user_id=p_user_id and status='active' and expires_at<=now();
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status,is_unlimited_override)
  values(p_user_id,p_plan_id,now(),v_expiry+make_interval(days=>p_duration_days),'active',coalesce(p_is_unlimited,false));
  insert into public.notifications(user_id,title,body,icon,reference_id)
  values(p_user_id,v_plan_name || case when p_is_unlimited then ' Unlimited activated' else ' activated' end,
    p_duration_days || ' Days ' || v_plan_name || case when p_is_unlimited then ' Unlimited activated by an administrator' else ' activated by an administrator' end,'crown',v_order);
  insert into public.admin_audit_logs(admin_id,target_user_id,action,details)
  values(v_admin,p_user_id,'subscription_grant',jsonb_build_object('plan_id',p_plan_id,'tier',v_tier,'duration_days',p_duration_days,'is_unlimited',coalesce(p_is_unlimited,false)));
  return v_order;
end;
$$;
grant execute on function public.admin_grant_subscription(uuid,uuid,integer,boolean) to authenticated;

create or replace function public.get_vpn_access()
returns jsonb language plpgsql stable security definer set search_path = public, auth
as $$
declare
  v_user uuid := auth.uid(); v_today date := (now() at time zone 'Asia/Tehran')::date;
  v_reset_at timestamptz; v_plan public.subscription_plans%rowtype; v_has_plan boolean := false;
  v_is_unlimited boolean := false; v_used bigint := 0; v_limit bigint := 2000000000;
  v_name text := 'VOIDCORE Free'; v_tier text := 'free'; v_expires_at timestamptz := null;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  v_reset_at := ((v_today + 1)::timestamp at time zone 'Asia/Tehran');
  select p.* into v_plan
  from public.user_subscriptions s join public.subscription_plans p on p.id=s.plan_id
  where s.user_id=v_user and s.status='active' and s.expires_at>now()
  order by s.starts_at desc,s.created_at desc limit 1;
  v_has_plan := found;
  if v_has_plan then
    select s.is_unlimited_override,s.expires_at into v_is_unlimited,v_expires_at
    from public.user_subscriptions s where s.user_id=v_user and s.status='active' and s.expires_at>now()
    order by s.starts_at desc,s.created_at desc limit 1;
    v_is_unlimited := coalesce(v_is_unlimited,false); v_limit := v_plan.daily_quota_bytes;
    v_name := v_plan.name; v_tier := v_plan.tier_key;
  end if;
  select coalesce(upload_bytes,0)+coalesce(download_bytes,0) into v_used
  from public.vpn_daily_usage where user_id=v_user and usage_date=v_today;
  v_used := coalesce(v_used,0);
  return jsonb_build_object(
    'tier_key',v_tier,'plan_name',v_name,'is_unlimited',v_is_unlimited,
    'daily_quota_bytes',case when v_is_unlimited then null else v_limit end,
    'used_bytes',v_used,'remaining_bytes',case when v_is_unlimited then null else greatest(v_limit-v_used,0) end,
    'quota_exhausted',case when v_is_unlimited then false else v_used>=v_limit end,
    'access_allowed',case when v_is_unlimited then true else v_used<v_limit end,
    'usage_date',v_today,'reset_at',v_reset_at,'subscription_expires_at',v_expires_at,'timezone','Asia/Tehran'
  );
end;
$$;
grant execute on function public.get_vpn_access() to authenticated;
