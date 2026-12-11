-- Per-account presentation tags and server-enforced admin permissions.
-- Stored separately from profiles so users cannot self-edit privileged settings.
create table if not exists public.admin_account_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  tag_name text,
  tag_color text,
  permissions jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null,
  constraint admin_account_settings_tag_name_length check (tag_name is null or char_length(tag_name) <= 32),
  constraint admin_account_settings_tag_color_format check (tag_color is null or tag_color ~ '^#[0-9A-Fa-f]{6}$')
);

alter table public.admin_account_settings enable row level security;
-- No client-facing policies: service-role Edge Functions are the only access path.
revoke all on public.admin_account_settings from anon, authenticated;
grant all on public.admin_account_settings to service_role;
