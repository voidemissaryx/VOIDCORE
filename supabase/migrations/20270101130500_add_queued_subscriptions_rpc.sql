create or replace function public.voidcore_get_queued_subscriptions(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = 'public','pg_temp'
as $function$
declare
  caller_role text:=coalesce(
    nullif(current_setting('request.jwt.claim.role',true),''),
    nullif(current_setting('role',true),'')
  );
begin
  if caller_role is distinct from 'service_role' and auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;
  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'id',q.id,
        'plan_name',q.plan_name,
        'volume_bytes',q.volume_bytes,
        'priority_volume_bytes',q.priority_volume_bytes,
        'created_at',q.created_at
      )
      order by q.priority_volume_bytes desc,q.created_at asc
    )
    from public.user_subscription_queue q
    where q.user_id=p_user_id
  ),'[]'::jsonb);
end;
$function$;
revoke all on function public.voidcore_get_queued_subscriptions(uuid) from public,anon,authenticated;
grant execute on function public.voidcore_get_queued_subscriptions(uuid) to service_role;