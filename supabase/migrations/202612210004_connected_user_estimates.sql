-- Store transparent estimated-user display settings separately from real VPN presence.
alter table public.vpn_service_config
  add column if not exists randomized_connected_users boolean not null default false,
  add column if not exists manual_connected_users boolean not null default false,
  add column if not exists manual_connected_users_count integer not null default 0
    check (manual_connected_users_count >= 0 and manual_connected_users_count <= 1000000);
