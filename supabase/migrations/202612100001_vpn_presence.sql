-- Track whether a VOIDCORE account currently has an active VPN tunnel.
-- Heartbeats older than 90 seconds are treated as offline by the Edge Function.
alter table public.profiles
  add column if not exists vpn_last_seen_at timestamptz;

comment on column public.profiles.vpn_last_seen_at is
  'Last heartbeat received while this account had an active VPN tunnel; null means offline.';
