-- Central remote VPN service policy, editable only through the protected admin-services Edge Function.
create table if not exists public.vpn_service_config (
  id integer primary key check (id = 1),
  enabled boolean not null default true,
  maintenance boolean not null default false,
  message text not null default '',
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);

insert into public.vpn_service_config (id, enabled, maintenance, message)
values (1, true, false, '')
on conflict (id) do nothing;

alter table public.vpn_service_config enable row level security;
revoke all on public.vpn_service_config from anon, authenticated;
