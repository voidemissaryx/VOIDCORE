-- Recreate shared Appearance config after the temporary removal migration.
create table if not exists public.voidcore_appearance_config (
  id integer primary key check (id = 1),
  config jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);
alter table public.voidcore_appearance_config enable row level security;
revoke all on public.voidcore_appearance_config from anon, authenticated;
grant select, insert, update, delete on public.voidcore_appearance_config to service_role;
insert into public.voidcore_appearance_config (id, config)
values (1, '{
  "home":{"title":"VOIDCORE","subtitle":"Your connection, your freedom.","fontSize":18,"scale":100,"accent":"#9B72F2","texts":{}},
  "connection":{"title":"Connection","subtitle":"Secure connection status","fontSize":18,"scale":100,"accent":"#9B72F2","texts":{}},
  "account":{"title":"Account","subtitle":"Manage your VOIDCORE ID","fontSize":18,"scale":100,"accent":"#9B72F2","texts":{}},
  "settings":{"title":"Settings","subtitle":"Configure your experience","fontSize":18,"scale":100,"accent":"#9B72F2","texts":{}},
  "navigation":{"title":"VOIDCORE VPN","subtitle":"Navigation menu","fontSize":18,"scale":100,"accent":"#9B72F2","texts":{}}
}'::jsonb)
on conflict (id) do nothing;
