-- Allow administrators to toggle the mandatory app-update gate remotely.
alter table public.vpn_service_config
  add column if not exists force_update_enabled boolean not null default true;

-- Public app startup reads only this non-sensitive setting; no user session is required.
create or replace function public.get_voidcore_app_config()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'force_update_enabled', coalesce(
      (select force_update_enabled from public.vpn_service_config where id = 1),
      true
    )
  );
$$;

revoke all on function public.get_voidcore_app_config() from public;
grant execute on function public.get_voidcore_app_config() to anon, authenticated;
