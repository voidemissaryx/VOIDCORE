-- VOIDCORE commerce and connection history.
create table if not exists public.store_products (
  id text primary key,
  type text not null check (type in ('coin','subscription')),
  name text not null,
  amount integer,
  bonus integer not null default 0,
  price_toman bigint,
  volume_bytes bigint,
  prices jsonb not null default '{}'::jsonb,
  features jsonb not null default '[]'::jsonb,
  enabled boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.store_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id text references public.store_products(id) on delete set null,
  product_name text not null,
  product_type text not null,
  quantity integer not null default 1 check (quantity > 0),
  months integer not null default 0,
  full_name text not null,
  email text not null,
  payment_method text not null,
  original_price_toman bigint not null check (original_price_toman >= 0),
  discount_toman bigint not null default 0 check (discount_toman >= 0),
  final_price_toman bigint not null check (final_price_toman >= 0),
  status text not null default 'Pending payment',
  payment_status text not null default 'Awaiting payment',
  created_at timestamptz not null default now()
);
create table if not exists public.store_payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.store_orders(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  amount_toman bigint not null check (amount_toman >= 0),
  method text not null,
  status text not null default 'Awaiting payment',
  created_at timestamptz not null default now()
);
create table if not exists public.vcoin_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  balance bigint not null default 0 check (balance >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.vcoin_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount bigint not null check (amount <> 0),
  reason text not null,
  reference_id uuid,
  created_at timestamptz not null default now()
);
create table if not exists public.user_entitlements (
  user_id uuid primary key references auth.users(id) on delete cascade,
  plan_name text not null default 'Free',
  volume_bytes bigint not null default 524288000,
  used_bytes bigint not null default 0,
  starts_at timestamptz,
  expires_at timestamptz,
  updated_at timestamptz not null default now()
);
create table if not exists public.store_gift_cards (
  code text primary key,
  reward_type text not null check (reward_type in ('coins','subscription')),
  amount bigint,
  plan_name text,
  volume_bytes bigint,
  duration_days integer,
  max_uses integer not null default 1,
  used_count integer not null default 0,
  enabled boolean not null default true,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.store_gift_card_redemptions (
  code text not null references public.store_gift_cards(code) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  redeemed_at timestamptz not null default now(),
  primary key(code,user_id)
);
create table if not exists public.store_promo_codes (
  code text primary key,
  discount_kind text not null check (discount_kind in ('percent','fixed')),
  discount_value bigint not null check (discount_value >= 0),
  max_uses integer not null default 0,
  used_count integer not null default 0,
  enabled boolean not null default true,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.vpn_connection_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id text,
  platform text not null default 'android',
  connected_at timestamptz not null default now(),
  disconnected_at timestamptz,
  duration_seconds bigint,
  uploaded_bytes bigint not null default 0,
  downloaded_bytes bigint not null default 0,
  app_version text
);
create index if not exists store_orders_user_created_idx on public.store_orders(user_id,created_at desc);
create index if not exists store_payments_user_created_idx on public.store_payments(user_id,created_at desc);
create index if not exists vcoin_ledger_user_created_idx on public.vcoin_ledger(user_id,created_at desc);
create index if not exists vpn_connection_history_user_created_idx on public.vpn_connection_history(user_id,connected_at desc);
alter table public.store_products enable row level security;
alter table public.store_orders enable row level security;
alter table public.store_payments enable row level security;
alter table public.vcoin_wallets enable row level security;
alter table public.vcoin_ledger enable row level security;
alter table public.user_entitlements enable row level security;
alter table public.store_gift_cards enable row level security;
alter table public.store_gift_card_redemptions enable row level security;
alter table public.store_promo_codes enable row level security;
alter table public.vpn_connection_history enable row level security;
drop policy if exists "Enabled products are public" on public.store_products;
create policy "Enabled products are public" on public.store_products for select to authenticated using (enabled = true);
drop policy if exists "Users read own store orders" on public.store_orders;
create policy "Users read own store orders" on public.store_orders for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users read own store payments" on public.store_payments;
create policy "Users read own store payments" on public.store_payments for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users read own wallet" on public.vcoin_wallets;
create policy "Users read own wallet" on public.vcoin_wallets for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users read own ledger" on public.vcoin_ledger;
create policy "Users read own ledger" on public.vcoin_ledger for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users read own entitlement" on public.user_entitlements;
create policy "Users read own entitlement" on public.user_entitlements for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users read own gift redemptions" on public.store_gift_card_redemptions;
create policy "Users read own gift redemptions" on public.store_gift_card_redemptions for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users read own connection history" on public.vpn_connection_history;
create policy "Users read own connection history" on public.vpn_connection_history for select to authenticated using (auth.uid() = user_id);
-- All writes are routed through the authenticated commerce Edge Function using service-role access.
