-- VOIDCORE 2.4.0 monetization foundation.
-- All wallet mutations and subscription activation happen in database transactions.
create extension if not exists pgcrypto;

create or replace function public.is_voidcore_admin(required_permission text default null)
returns boolean
language sql stable security definer
set search_path = public, auth
as $$
  select
    auth.uid() = '94b075d7-2d97-40d0-86d8-22a1b075d473'::uuid
    or coalesce((auth.jwt() -> 'app_metadata' -> 'voidcore_admin' -> 'permissions' ->> 'full_access')::boolean, false)
    or (
      required_permission is not null
      and coalesce((auth.jwt() -> 'app_metadata' -> 'voidcore_admin' -> 'permissions' ->> required_permission)::boolean, false)
    );
$$;

create table if not exists public.wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  balance bigint not null default 0 check (balance >= 0),
  updated_at timestamptz not null default now()
);

create table if not exists public.wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount bigint not null check (amount <> 0),
  balance_after bigint not null check (balance_after >= 0),
  transaction_type text not null check (transaction_type in ('purchase','subscription','admin_adjustment','bonus','refund')),
  description text not null,
  reference_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists wallet_transactions_user_created_idx
  on public.wallet_transactions(user_id, created_at desc);

create table if not exists public.store_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.subscription_plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text not null default '',
  duration_days integer not null check (duration_days between 1 and 3650),
  price_vcoin bigint not null default 0 check (price_vcoin >= 0),
  price_cash numeric(12,2) not null default 0 check (price_cash >= 0),
  allow_vcoin boolean not null default true,
  allow_manual_cash boolean not null default true,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.vcoin_packages (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  base_vcoins bigint not null check (base_vcoins > 0),
  bonus_vcoins bigint not null default 0 check (bonus_vcoins >= 0),
  price_cash numeric(12,2) not null check (price_cash > 0),
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.payment_methods (
  id uuid primary key default gen_random_uuid(),
  display_name text not null,
  bank_name text not null default '',
  card_number text not null,
  cardholder_name text not null,
  card_color text not null default '#242038' check (card_color ~ '^#[0-9A-Fa-f]{6}$'),
  instructions text not null default '',
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.user_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  plan_id uuid not null references public.subscription_plans(id),
  starts_at timestamptz not null default now(),
  expires_at timestamptz not null,
  status text not null default 'active' check (status in ('active','expired','cancelled')),
  created_at timestamptz not null default now()
);
create index if not exists user_subscriptions_user_expiry_idx
  on public.user_subscriptions(user_id, expires_at desc);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  item_type text not null check (item_type in ('subscription','vcoin_package')),
  plan_id uuid references public.subscription_plans(id),
  package_id uuid references public.vcoin_packages(id),
  duration_days integer,
  payment_method text not null check (payment_method in ('vcoin','manual_cash')),
  amount_vcoin bigint not null default 0 check (amount_vcoin >= 0),
  amount_cash numeric(12,2) not null default 0 check (amount_cash >= 0),
  status text not null default 'pending' check (status in ('pending','pending_review','completed','rejected','cancelled','refunded')),
  idempotency_key uuid,
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  constraint orders_item_reference_check check (
    (item_type = 'subscription' and plan_id is not null and package_id is null and duration_days is not null)
    or (item_type = 'vcoin_package' and package_id is not null and plan_id is null)
  ),
  unique(user_id, idempotency_key)
);
create index if not exists orders_user_created_idx on public.orders(user_id, created_at desc);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete cascade,
  payment_method_id uuid references public.payment_methods(id) on delete set null,
  receipt_path text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  rejection_reason text,
  created_at timestamptz not null default now()
);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  body text not null,
  icon text not null default 'notifications',
  reference_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists notifications_user_created_idx
  on public.notifications(user_id, created_at desc);

create table if not exists public.admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null references auth.users(id) on delete restrict,
  target_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- Provision a zero-balance wallet for every new account.
create or replace function public.create_voidcore_wallet()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  insert into public.wallets(user_id) values (new.id) on conflict (user_id) do nothing;
  return new;
end;
$$;
drop trigger if exists profiles_create_wallet on public.profiles;
create trigger profiles_create_wallet after insert on public.profiles
for each row execute function public.create_voidcore_wallet();

-- Backfill wallets for existing accounts.
insert into public.wallets(user_id)
select id from auth.users
on conflict (user_id) do nothing;

alter table public.wallets enable row level security;
alter table public.wallet_transactions enable row level security;
alter table public.store_categories enable row level security;
alter table public.subscription_plans enable row level security;
alter table public.vcoin_packages enable row level security;
alter table public.payment_methods enable row level security;
alter table public.user_subscriptions enable row level security;
alter table public.orders enable row level security;
alter table public.payments enable row level security;
alter table public.notifications enable row level security;
alter table public.admin_audit_logs enable row level security;

drop policy if exists "wallet owner or admin read" on public.wallets;
create policy "wallet owner or admin read" on public.wallets for select to authenticated
using (user_id = auth.uid() or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "wallet transaction owner or admin read" on public.wallet_transactions;
create policy "wallet transaction owner or admin read" on public.wallet_transactions for select to authenticated
using (user_id = auth.uid() or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "active store categories readable" on public.store_categories;
create policy "active store categories readable" on public.store_categories for select to authenticated
using (is_active or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "active subscription plans readable" on public.subscription_plans;
create policy "active subscription plans readable" on public.subscription_plans for select to authenticated
using (is_active or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "active vcoin packages readable" on public.vcoin_packages;
create policy "active vcoin packages readable" on public.vcoin_packages for select to authenticated
using (is_active or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "active payment methods readable" on public.payment_methods;
create policy "active payment methods readable" on public.payment_methods for select to authenticated
using (is_active or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "subscription owner or admin read" on public.user_subscriptions;
create policy "subscription owner or admin read" on public.user_subscriptions for select to authenticated
using (user_id = auth.uid() or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "order owner or admin read" on public.orders;
create policy "order owner or admin read" on public.orders for select to authenticated
using (user_id = auth.uid() or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "payment owner or admin read" on public.payments;
create policy "payment owner or admin read" on public.payments for select to authenticated
using (exists(select 1 from public.orders o where o.id = order_id and o.user_id = auth.uid())
  or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "notification owner or admin read" on public.notifications;
create policy "notification owner or admin read" on public.notifications for select to authenticated
using (user_id = auth.uid() or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "admin audit read" on public.admin_audit_logs;
create policy "admin audit read" on public.admin_audit_logs for select to authenticated
using (public.is_voidcore_admin('full_access'));

-- No direct client-side writes are permitted to balances, ledger entries, orders, or subscriptions.
revoke insert, update, delete on public.wallets, public.wallet_transactions, public.user_subscriptions,
  public.orders, public.payments, public.admin_audit_logs from anon, authenticated;
revoke insert, update, delete on public.notifications from anon, authenticated;
grant select on public.wallets, public.wallet_transactions, public.store_categories,
  public.subscription_plans, public.vcoin_packages, public.payment_methods,
  public.user_subscriptions, public.orders, public.payments, public.notifications,
  public.admin_audit_logs to authenticated;

-- VCoin purchase of a subscription is atomic: lock wallet, debit ledger, activate/extend plan, notify.
create or replace function public.purchase_subscription_with_vcoins(
  p_plan_id uuid, p_idempotency_key uuid
) returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_plan public.subscription_plans%rowtype;
  v_wallet public.wallets%rowtype;
  v_order uuid;
  v_expiry timestamptz;
  v_balance bigint;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders
    where user_id = v_user and idempotency_key = p_idempotency_key;
  if v_order is not null then
    return jsonb_build_object('order_id', v_order, 'status', 'already_processed');
  end if;
  select * into v_plan from public.subscription_plans
    where id = p_plan_id and is_active and allow_vcoin for share;
  if not found or v_plan.price_vcoin <= 0 then raise exception 'Subscription is unavailable for VCoin'; end if;
  insert into public.wallets(user_id) values (v_user) on conflict (user_id) do nothing;
  select * into v_wallet from public.wallets where user_id = v_user for update;
  if v_wallet.balance < v_plan.price_vcoin then raise exception 'Insufficient VCoin Balance'; end if;
  insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_vcoin,status,idempotency_key)
  values(v_user,'subscription',v_plan.id,v_plan.duration_days,'vcoin',v_plan.price_vcoin,'completed',p_idempotency_key)
  returning id into v_order;
  v_balance := v_wallet.balance - v_plan.price_vcoin;
  update public.wallets set balance = v_balance, updated_at = now() where user_id = v_user;
  insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,reference_id)
  values(v_user,-v_plan.price_vcoin,v_balance,'subscription',v_plan.name || ' subscription',v_order);
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry
    from public.user_subscriptions where user_id = v_user and status = 'active';
  update public.user_subscriptions set status='expired'
    where user_id=v_user and status='active' and expires_at <= now();
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
  values(v_user,v_plan.id,now(),v_expiry + make_interval(days => v_plan.duration_days),'active');
  update public.orders set completed_at=now() where id=v_order;
  insert into public.notifications(user_id,title,body,icon,reference_id)
  values(v_user,'VOIDCORE Plus activated',v_plan.name || ' activated for ' || v_plan.duration_days || ' days','crown',v_order);
  return jsonb_build_object('order_id',v_order,'status','completed','balance',v_balance);
end;
$$;

-- Admin-only wallet adjustment. Positive and negative changes are both ledgered.
create or replace function public.admin_adjust_vcoins(
  p_user_id uuid, p_amount bigint, p_description text
) returns bigint
language plpgsql security definer set search_path = public
as $$
declare v_balance bigint; v_admin uuid := auth.uid();
begin
  if v_admin is null or not public.is_voidcore_admin('manage_accounts') then raise exception 'Manage accounts permission required'; end if;
  if p_amount = 0 or length(trim(coalesce(p_description,''))) = 0 then raise exception 'Amount and reason are required'; end if;
  insert into public.wallets(user_id) values(p_user_id) on conflict(user_id) do nothing;
  select balance into v_balance from public.wallets where user_id=p_user_id for update;
  if v_balance + p_amount < 0 then raise exception 'Wallet balance cannot be negative'; end if;
  v_balance := v_balance + p_amount;
  update public.wallets set balance=v_balance,updated_at=now() where user_id=p_user_id;
  insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,created_by)
  values(p_user_id,p_amount,v_balance,'admin_adjustment',p_description,v_admin);
  insert into public.notifications(user_id,title,body,icon)
  values(p_user_id,case when p_amount > 0 then 'VCoin Added' else 'VCoin Adjusted' end,
    abs(p_amount)::text || ' VCoins ' || case when p_amount > 0 then 'added to' else 'deducted from' end || ' your wallet','coins');
  insert into public.admin_audit_logs(admin_id,target_user_id,action,details)
  values(v_admin,p_user_id,'wallet_adjustment',jsonb_build_object('amount',p_amount,'balance_after',v_balance,'description',p_description));
  return v_balance;
end;
$$;

create or replace function public.admin_grant_subscription(
  p_user_id uuid, p_plan_id uuid, p_duration_days integer
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare v_admin uuid := auth.uid(); v_order uuid; v_expiry timestamptz; v_plan_name text;
begin
  if v_admin is null or not public.is_voidcore_admin('manage_accounts') then raise exception 'Manage accounts permission required'; end if;
  if p_duration_days < 1 or p_duration_days > 3650 then raise exception 'Invalid duration'; end if;
  select name into v_plan_name from public.subscription_plans where id=p_plan_id;
  if not found then raise exception 'Subscription plan not found'; end if;
  insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_vcoin,amount_cash,status,completed_at)
  values(p_user_id,'subscription',p_plan_id,p_duration_days,'vcoin',0,0,'completed',now()) returning id into v_order;
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry
    from public.user_subscriptions where user_id=p_user_id and status='active';
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
  values(p_user_id,p_plan_id,now(),v_expiry + make_interval(days => p_duration_days),'active');
  insert into public.notifications(user_id,title,body,icon,reference_id)
  values(p_user_id,v_plan_name || ' activated',p_duration_days || ' Days ' || v_plan_name || ' activated','crown',v_order);
  insert into public.admin_audit_logs(admin_id,target_user_id,action,details)
  values(v_admin,p_user_id,'subscription_grant',jsonb_build_object('plan_id',p_plan_id,'duration_days',p_duration_days));
  return v_order;
end;
$$;

grant execute on function public.purchase_subscription_with_vcoins(uuid,uuid) to authenticated;
grant execute on function public.admin_adjust_vcoins(uuid,bigint,text) to authenticated;
grant execute on function public.admin_grant_subscription(uuid,uuid,integer) to authenticated;
grant execute on function public.is_voidcore_admin(text) to authenticated;

-- Receipt uploads are private; clients may upload only into their own user-id folder.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('voidcore-payment-receipts','voidcore-payment-receipts',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do nothing;
drop policy if exists "Users upload own payment receipts" on storage.objects;
create policy "Users upload own payment receipts" on storage.objects for insert to authenticated
with check (bucket_id='voidcore-payment-receipts' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users read own payment receipts" on storage.objects;
create policy "Users read own payment receipts" on storage.objects for select to authenticated
using (bucket_id='voidcore-payment-receipts' and ((storage.foldername(name))[1]=auth.uid()::text or public.is_voidcore_admin('manage_accounts')));
