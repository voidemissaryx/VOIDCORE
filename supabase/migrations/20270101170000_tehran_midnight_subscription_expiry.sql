-- Count subscription lifetime by Tehran calendar days and expire at Tehran midnight.
-- Existing active entitlements are rounded forward to the next Tehran midnight
-- so the migration does not shorten a currently paid day.
update public.user_entitlements
set expires_at = (((expires_at at time zone 'Asia/Tehran')::date + 1)::timestamp at time zone 'Asia/Tehran'),
    updated_at = now()
where plan_name <> 'Free'
  and expires_at is not null
  and expires_at > now();

create or replace function public.voidcore_activate_next_subscription(p_user_id uuid)
returns public.user_entitlements
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $function$
declare
  v_ent public.user_entitlements%rowtype;
  v_next public.user_subscription_queue%rowtype;
  v_today date := (now() at time zone 'Asia/Tehran')::date;
begin
  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,quota_day,free_quota_blocked,activation_source)
  values(p_user_id,'Free',524288000,0,v_today,true,'free')
  on conflict(user_id) do nothing;

  select * into v_ent from public.user_entitlements where user_id=p_user_id for update;

  select * into v_next
  from public.user_subscription_queue
  where user_id=p_user_id
  order by priority_volume_bytes desc, created_at asc, id asc
  for update skip locked
  limit 1;

  if not found then
    return v_ent;
  end if;

  delete from public.user_subscription_queue where id=v_next.id;

  update public.user_entitlements
  set plan_name=v_next.plan_name,
      volume_bytes=v_next.volume_bytes,
      used_bytes=0,
      starts_at=now(),
      expires_at=((v_today::timestamp + v_next.duration) at time zone 'Asia/Tehran'),
      quota_day=v_today,
      free_quota_blocked=false,
      activation_source=v_next.activation_source,
      updated_at=now()
  where user_id=p_user_id
  returning * into v_ent;

  return v_ent;
end;
$function$;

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
