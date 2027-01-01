-- Paid and gift-card subscriptions use a daily allowance that resets at Tehran midnight.
-- Exhausting today's allowance disconnects the VPN but does not downgrade the active plan.
create or replace function public.voidcore_get_entitlement(p_user_id uuid)
returns public.user_entitlements
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $function$
declare
  e public.user_entitlements%rowtype;
  iran_today date := (now() at time zone 'Asia/Tehran')::date;
  caller_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(current_setting('role', true), '')
  );
  has_queued boolean;
begin
  if caller_role is distinct from 'service_role' and auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;
  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,quota_day,free_quota_blocked,activation_source)
  values(p_user_id,'Free',524288000,0,iran_today,false,'free')
  on conflict(user_id) do nothing;
  select * into e from public.user_entitlements where user_id=p_user_id for update;
  if e.plan_name <> 'Free' and e.expires_at is not null and e.expires_at <= now() then
    update public.user_entitlements
      set plan_name='Free', volume_bytes=524288000, used_bytes=0,
          starts_at=null, expires_at=null, quota_day=iran_today,
          free_quota_blocked=true, activation_source='free', updated_at=now()
      where user_id=p_user_id returning * into e;
    e := public.voidcore_activate_next_subscription(p_user_id);
  elsif e.plan_name <> 'Free' and (e.quota_day is null or e.quota_day < iran_today) then
    update public.user_entitlements
      set used_bytes=0, quota_day=iran_today,
          free_quota_blocked=false, updated_at=now()
      where user_id=p_user_id returning * into e;
  elsif e.plan_name = 'Free' then
    select exists(select 1 from public.user_subscription_queue where user_id=p_user_id) into has_queued;
    if has_queued then
      e := public.voidcore_activate_next_subscription(p_user_id);
    elsif e.quota_day is null or e.quota_day < iran_today then
      update public.user_entitlements
        set used_bytes=0, volume_bytes=524288000, quota_day=iran_today,
            free_quota_blocked=false, activation_source='free', updated_at=now()
        where user_id=p_user_id returning * into e;
    end if;
  end if;
  return e;
end;
$function$;

create or replace function public.voidcore_record_usage(p_user_id uuid, p_delta_bytes bigint)
returns public.user_entitlements
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $function$
declare
  e public.user_entitlements%rowtype;
  caller_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(current_setting('role', true), '')
  );
begin
  if caller_role is distinct from 'service_role' and auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;
  if p_delta_bytes is null or p_delta_bytes < 0 or p_delta_bytes > 1073741824 then
    raise exception 'invalid usage delta';
  end if;
  select * into e from public.voidcore_get_entitlement(p_user_id);
  if e.volume_bytes <= 0 or e.used_bytes >= e.volume_bytes or
     (e.plan_name = 'Free' and e.free_quota_blocked) then
    return e;
  end if;
  update public.user_entitlements
    set used_bytes = least(volume_bytes, used_bytes + p_delta_bytes),
        last_usage_sync_at = now(),
        updated_at = now()
    where user_id = p_user_id
    returning * into e;
  return e;
end;
$function$;
