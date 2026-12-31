create table if not exists public.store_payment_settings (
  id integer primary key default 1 check (id = 1),
  card_number text not null check (card_number ~ '^[0-9]{16}$'),
  cardholder_name text not null check (char_length(btrim(cardholder_name)) between 2 and 100),
  card_color text not null default '#5B21B6' check (card_color ~ '^#[0-9A-Fa-f]{6}$'),
  bank_logo_path text,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

alter table public.store_payment_settings enable row level security;
revoke all on table public.store_payment_settings from public, anon, authenticated;
grant all privileges on table public.store_payment_settings to service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('store-assets', 'store-assets', false, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public = false,
  file_size_limit = 2097152,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];
