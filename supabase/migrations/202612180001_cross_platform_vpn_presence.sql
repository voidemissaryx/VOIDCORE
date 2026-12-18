-- Shared cross-platform VPN presence. Each installation owns a separate heartbeat.
-- Counts are distinct VOIDCORE accounts, not devices, so one account on two devices counts once.
create table if not exists public.vpn_presence_sessions (
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id uuid not null,
  platform text not null check (platform in ('android', 'windows')),
  last_seen_at timestamptz not null default now(),
  primary key (user_id, device_id)
);

create index if not exists vpn_presence_sessions_last_seen_idx
  on public.vpn_presence_sessions (last_seen_at desc);

create index if not exists vpn_presence_sessions_user_last_seen_idx
  on public.vpn_presence_sessions (user_id, last_seen_at desc);

alter table public.vpn_presence_sessions enable row level security;
revoke all on public.vpn_presence_sessions from anon, authenticated;
grant all on public.vpn_presence_sessions to service_role;
