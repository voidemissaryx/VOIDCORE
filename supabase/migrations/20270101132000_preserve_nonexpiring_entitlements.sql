create or replace function public.voidcore_enqueue_subscription(
  p_user_id uuid,
  p_plan_name text,
  p_volume_bytes bigint,
  p_duration interval,
  p_activation_source text default 'purchase',
  p_source_order_id uuid default null
)
returns boolean
language plpgsql
security definer
set search_path = 'public', 'pg_temp'
as $function$
declare
  v_ent public.user_entitlements%rowtype;
  v_queue_id uuid;
  v_remaining_volume bigint;
  v_remaining_duration interval;
  v_today date := (now() at time zone 'Asia/Tehran')::date;
  v_queued boolean;
begin
  if p_user_id is null or coalesce(trim(p_plan_name),'')='' or
     coalesce(p_volume_bytes,0)<=0 or p_duration is null or p_duration<=interval '0' then
    raise exception 'INVALID_SUBSCRIPTION_QUEUE_ITEM';
  end if;

  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,quota_day,free_quota_blocked,activation_source)
  values(p_user_id,'Free',524288000,0,v_today,true,'free')
  on conflict(user_id) do nothing;

  select * into v_ent from public.user_entitlements where user_id=p_user_id for update;

  if v_ent.plan_name <> 'Free'
     and (v_ent.expires_at is null or v_ent.expires_at > now())
     and coalesce(v_ent.used_bytes,0) < coalesce(v_ent.volume_bytes,0) then
    if p_volume_bytes > coalesce(v_ent.volume_bytes,0) and v_ent.expires_at is not null then
      v_remaining_volume := greatest(coalesce(v_ent.volume_bytes,0)-coalesce(v_ent.used_bytes,0),0);
      v_remaining_duration := v_ent.expires_at-now();
      if v_remaining_volume > 0 and v_remaining_duration > interval '0' then
        insert into public.user_subscription_queue(
          user_id,plan_name,volume_bytes,priority_volume_bytes,duration,activation_source,source_order_id
        ) values (
          p_user_id,v_ent.plan_name,v_remaining_volume,coalesce(v_ent.volume_bytes,0),
          v_remaining_duration,v_ent.activation_source,null
        );
      end if;
      update public.user_entitlements
      set plan_name='Free',volume_bytes=524288000,used_bytes=0,starts_at=null,expires_at=null,
          quota_day=v_today,free_quota_blocked=true,activation_source='free',updated_at=now()
      where user_id=p_user_id;
    end if;
  else
    update public.user_entitlements
    set plan_name='Free',volume_bytes=524288000,used_bytes=0,starts_at=null,expires_at=null,
        quota_day=v_today,free_quota_blocked=true,activation_source='free',updated_at=now()
    where user_id=p_user_id;
  end if;

  insert into public.user_subscription_queue(
    user_id,plan_name,volume_bytes,priority_volume_bytes,duration,activation_source,source_order_id
  ) values (
    p_user_id,trim(p_plan_name),p_volume_bytes,p_volume_bytes,p_duration,
    coalesce(nullif(p_activation_source,''),'purchase'),p_source_order_id
  ) returning id into v_queue_id;

  select * into v_ent from public.user_entitlements where user_id=p_user_id for update;
  if v_ent.plan_name='Free' then
    perform public.voidcore_activate_next_subscription(p_user_id);
  end if;

  select exists(select 1 from public.user_subscription_queue where id=v_queue_id) into v_queued;
  return v_queued;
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

  if e.plan_name <> 'Free' and (
       (e.expires_at is not null and e.expires_at <= now())
       or (e.volume_bytes > 0 and e.used_bytes >= e.volume_bytes)
     ) then
    update public.user_entitlements
      set plan_name='Free', volume_bytes=524288000, used_bytes=0,
          starts_at=null, expires_at=null, quota_day=iran_today,
          free_quota_blocked=true, activation_source='free', updated_at=now()
      where user_id=p_user_id returning * into e;
    e := public.voidcore_activate_next_subscription(p_user_id);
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