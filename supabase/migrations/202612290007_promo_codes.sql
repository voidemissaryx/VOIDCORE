-- VOIDCORE 2.4.0 promo codes: server-validated discounts for every store checkout.
create table if not exists public.promo_codes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  description text not null default '',
  discount_type text not null check (discount_type in ('percent','fixed')),
  discount_value numeric(12,2) not null check (discount_value > 0),
  discount_currency text not null default 'cash' check (discount_currency in ('cash','vcoin')),
  applies_to text not null default 'all' check (applies_to in ('all','subscription','vcoin_package','specific_item')),
  target_item_id uuid,
  payment_scope text not null default 'both' check (payment_scope in ('both','cash','vcoin')),
  starts_at timestamptz,
  expires_at timestamptz,
  max_uses integer check (max_uses is null or max_uses > 0),
  per_user_limit integer not null default 1 check (per_user_limit > 0),
  is_active boolean not null default true,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint promo_code_normalized check (code = upper(trim(code)) and code ~ '^[A-Z0-9_-]{3,32}' and char_length(code) between 3 and 32),
  constraint promo_code_percent_limit check (discount_type <> 'percent' or discount_value < 100),
  constraint promo_code_fixed_currency check (discount_type <> 'fixed' or discount_currency in ('cash','vcoin'))
);
create index if not exists promo_codes_active_idx on public.promo_codes(is_active, starts_at, expires_at);
alter table public.orders add column if not exists promo_code_id uuid references public.promo_codes(id) on delete set null;
alter table public.orders add column if not exists original_amount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists original_amount_vcoin bigint not null default 0;
alter table public.orders add column if not exists discount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists discount_vcoin bigint not null default 0;

create table if not exists public.promo_code_redemptions (
  id uuid primary key default gen_random_uuid(),
  promo_code_id uuid not null references public.promo_codes(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  order_id uuid not null unique references public.orders(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','completed','rejected')),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
create index if not exists promo_redemptions_code_status_idx on public.promo_code_redemptions(promo_code_id,status);
create index if not exists promo_redemptions_user_idx on public.promo_code_redemptions(promo_code_id,user_id,status);

alter table public.promo_codes enable row level security;
alter table public.promo_code_redemptions enable row level security;
drop policy if exists "active promo codes readable" on public.promo_codes;
create policy "active promo codes readable" on public.promo_codes for select to authenticated
using (is_active or public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo codes admin manage" on public.promo_codes;
create policy "promo codes admin manage" on public.promo_codes for all to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo redemption admin read" on public.promo_code_redemptions;
create policy "promo redemption admin read" on public.promo_code_redemptions for select to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
revoke insert,update,delete on public.promo_code_redemptions from anon,authenticated;
grant select,insert,update,delete on public.promo_codes to authenticated;
grant select on public.promo_code_redemptions to authenticated;

-- One shared validator is used by preview and both checkout paths.
create or replace function public.promo_quote(
  p_item_type text, p_item_id uuid, p_payment_method text, p_code text
) returns jsonb
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_user uuid := auth.uid();
  v_p public.promo_codes%rowtype;
  v_base numeric(12,2);
  v_base_vcoin bigint := 0;
  v_discount numeric(12,2) := 0;
  v_discount_vcoin bigint := 0;
  v_name text;
  v_uses bigint;
  v_user_uses bigint;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_item_type='subscription' then
    select price_cash,price_vcoin,name into v_base,v_base_vcoin,v_name from public.subscription_plans
      where id=p_item_id and is_active;
  elsif p_item_type='vcoin_package' then
    select price_cash,name into v_base,v_name from public.vcoin_packages where id=p_item_id and is_active;
    v_base_vcoin := 0;
  else raise exception 'Unsupported store item'; end if;
  if v_name is null then raise exception 'Product is unavailable'; end if;
  if p_payment_method not in ('cash','vcoin') then raise exception 'Unsupported payment method'; end if;
  if p_payment_method='vcoin' and (p_item_type<>'subscription' or v_base_vcoin<=0) then
    raise exception 'This item is not available for VCoin payment';
  end if;
  if coalesce(trim(p_code),'')='' then
    return jsonb_build_object('valid',true,'item_name',v_name,
      'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
      'discount_amount',0,'final_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end);
  end if;
  select * into v_p from public.promo_codes where code=upper(trim(p_code)) and is_active for update;
  if not found then raise exception 'Promo code is invalid or inactive'; end if;
  if v_p.starts_at is not null and now()<v_p.starts_at then raise exception 'Promo code is not active yet'; end if;
  if v_p.expires_at is not null and now()>=v_p.expires_at then raise exception 'Promo code has expired'; end if;
  if v_p.payment_scope not in ('both',p_payment_method) then raise exception 'Promo code is not valid for this payment method'; end if;
  if v_p.applies_to<>'all' and v_p.applies_to<>p_item_type then
    if v_p.applies_to<>'specific_item' or v_p.target_item_id is distinct from p_item_id then
      raise exception 'Promo code does not apply to this product';
    end if;
  elsif v_p.applies_to='specific_item' and v_p.target_item_id is distinct from p_item_id then
    raise exception 'Promo code does not apply to this product';
  end if;
  select count(*) into v_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and status in ('pending','completed');
  if v_p.max_uses is not null and v_uses>=v_p.max_uses then raise exception 'Promo code usage limit reached'; end if;
  select count(*) into v_user_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and user_id=v_user and status in ('pending','completed');
  if v_user_uses>=v_p.per_user_limit then raise exception 'You have already used this promo code'; end if;
  if v_p.discount_type='percent' then
    if p_payment_method='cash' then v_discount:=round(v_base*least(v_p.discount_value,100)/100,2);
    else v_discount_vcoin:=round(v_base_vcoin*least(v_p.discount_value,100)/100)::bigint; end if;
  elsif p_payment_method='cash' and v_p.discount_currency='cash' then
    v_discount:=least(v_base,v_p.discount_value);
  elsif p_payment_method='vcoin' and v_p.discount_currency='vcoin' then
    v_discount_vcoin:=least(v_base_vcoin,round(v_p.discount_value)::bigint);
  else raise exception 'This fixed discount is for a different currency'; end if;
  if (p_payment_method='cash' and v_base-v_discount<=0) or (p_payment_method='vcoin' and v_base_vcoin-v_discount_vcoin<=0) then
    raise exception 'Promo discount must leave a positive amount to pay';
  end if;
  return jsonb_build_object('valid',true,'promo_code_id',v_p.id,'code',v_p.code,'item_name',v_name,
    'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
    'discount_amount',case when p_payment_method='cash' then v_discount else v_discount_vcoin end,
    'final_amount',case when p_payment_method='cash' then greatest(v_base-v_discount,0) else greatest(v_base_vcoin-v_discount_vcoin,0) end,
    'discount_type',v_p.discount_type);
end;
$$;

create or replace function public.validate_promo_code(
  p_item_type text,p_item_id uuid,p_payment_method text,p_code text
) returns jsonb language sql security definer set search_path=public
as $$ select public.promo_quote(p_item_type,p_item_id,p_payment_method,p_code); $$;

-- Recalculate and store the discount atomically at the moment of VCoin purchase.
drop function if exists public.purchase_subscription_with_vcoins(uuid,uuid);
create or replace function public.purchase_subscription_with_vcoins(
  p_plan_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_plan public.subscription_plans%rowtype; v_wallet public.wallets%rowtype;
  v_order uuid; v_expiry timestamptz; v_balance bigint; v_quote jsonb;
  v_price bigint; v_discount bigint; v_promo uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_plan from public.subscription_plans where id=p_plan_id and is_active and allow_vcoin for share;
  if not found or v_plan.price_vcoin<=0 then raise exception 'Subscription is unavailable for VCoin'; end if;
  v_quote:=public.promo_quote('subscription',p_plan_id,'vcoin',p_promo_code);
  v_price:=coalesce((v_quote->>'final_amount')::bigint,v_plan.price_vcoin);
  v_discount:=v_plan.price_vcoin-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  insert into public.wallets(user_id) values(v_user) on conflict(user_id) do nothing;
  select * into v_wallet from public.wallets where user_id=v_user for update;
  if v_wallet.balance<v_price then raise exception 'Insufficient VCoin Balance'; end if;
  insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_vcoin,original_amount_vcoin,discount_vcoin,promo_code_id,status,idempotency_key)
    values(v_user,'subscription',v_plan.id,v_plan.duration_days,'vcoin',v_price,v_plan.price_vcoin,v_discount,v_promo,'completed',p_idempotency_key)
    returning id into v_order;
  v_balance:=v_wallet.balance-v_price;
  update public.wallets set balance=v_balance,updated_at=now() where user_id=v_user;
  insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,reference_id)
    values(v_user,-v_price,v_balance,'subscription',v_plan.name||' subscription'||case when v_discount>0 then ' (promo discount)' else '' end,v_order);
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status,completed_at)
      values(v_promo,v_user,v_order,'completed',now());
  end if;
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry from public.user_subscriptions where user_id=v_user and status='active';
  update public.user_subscriptions set status='expired' where user_id=v_user and status='active' and expires_at<=now();
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
    values(v_user,v_plan.id,now(),v_expiry+make_interval(days=>v_plan.duration_days),'active');
  update public.orders set completed_at=now() where id=v_order;
  insert into public.notifications(user_id,title,body,icon,reference_id)
    values(v_user,v_plan.name||' activated',v_plan.duration_days||' days of '||v_plan.name||' activated','crown',v_order);
  return jsonb_build_object('order_id',v_order,'status','completed','balance',v_balance,'discount_vcoin',v_discount);
end;
$$;

-- Manual-cash orders reserve the code until admin approval; rejected orders release it.
drop function if exists public.create_manual_cash_order(text,uuid,uuid,uuid);
create or replace function public.create_manual_cash_order(
  p_item_type text,p_item_id uuid,p_payment_method_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_order uuid; v_price numeric(12,2); v_original numeric(12,2);
  v_duration integer; v_method public.payment_methods%rowtype; v_quote jsonb; v_promo uuid; v_discount numeric(12,2);
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_method from public.payment_methods where id=p_payment_method_id and is_active;
  if not found then raise exception 'Payment method is unavailable'; end if;
  v_quote:=public.promo_quote(p_item_type,p_item_id,'cash',p_promo_code);
  v_price:=(v_quote->>'final_amount')::numeric;
  v_original:=(v_quote->>'original_amount')::numeric;
  v_discount:=v_original-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  if p_item_type='subscription' then
    select duration_days into v_duration from public.subscription_plans where id=p_item_id and is_active and allow_manual_cash;
    if not found then raise exception 'Subscription is unavailable for cash payment'; end if;
    insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'subscription',p_item_id,v_duration,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  elsif p_item_type='vcoin_package' then
    insert into public.orders(user_id,item_type,package_id,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'vcoin_package',p_item_id,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  else raise exception 'Unsupported store item'; end if;
  insert into public.payments(order_id,payment_method_id,status) values(v_order,p_payment_method_id,'pending');
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status)
      values(v_promo,v_user,v_order,'pending');
  end if;
  return jsonb_build_object('order_id',v_order,'status','pending_review','amount_cash',v_price,'original_amount_cash',v_original,'discount_cash',v_discount);
end;
$$;

-- Keep promo redemption state synchronized with cash order approval/rejection.
create or replace function public.sync_promo_redemption_status()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.status is distinct from old.status then
    update public.promo_code_redemptions
      set status=case when new.status='completed' then 'completed' when new.status in ('rejected','cancelled','refunded') then 'rejected' else status end,
          completed_at=case when new.status='completed' then now() else completed_at end
      where order_id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists orders_sync_promo_redemption on public.orders;
create trigger orders_sync_promo_redemption after update of status on public.orders
for each row execute function public.sync_promo_redemption_status();

revoke all on function public.promo_quote(text,uuid,text,text) from public,anon;
revoke all on function public.validate_promo_code(text,uuid,text,text) from public,anon;
revoke all on function public.purchase_subscription_with_vcoins(uuid,uuid,text) from public,anon;
revoke all on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) from public,anon;
grant execute on function public.promo_quote(text,uuid,text,text) to authenticated;
grant execute on function public.validate_promo_code(text,uuid,text,text) to authenticated;
grant execute on function public.purchase_subscription_with_vcoins(uuid,uuid,text) to authenticated;
grant execute on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) to authenticated;
),
  constraint promo_code_percent_limit check (discount_type <> 'percent' or discount_value < 100),
  constraint promo_code_fixed_currency check (discount_type <> 'fixed' or discount_currency in ('cash','vcoin'))
);
create index if not exists promo_codes_active_idx on public.promo_codes(is_active, starts_at, expires_at);
alter table public.orders add column if not exists promo_code_id uuid references public.promo_codes(id) on delete set null;
alter table public.orders add column if not exists original_amount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists original_amount_vcoin bigint not null default 0;
alter table public.orders add column if not exists discount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists discount_vcoin bigint not null default 0;

create table if not exists public.promo_code_redemptions (
  id uuid primary key default gen_random_uuid(),
  promo_code_id uuid not null references public.promo_codes(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  order_id uuid not null unique references public.orders(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','completed','rejected')),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
create index if not exists promo_redemptions_code_status_idx on public.promo_code_redemptions(promo_code_id,status);
create index if not exists promo_redemptions_user_idx on public.promo_code_redemptions(promo_code_id,user_id,status);

alter table public.promo_codes enable row level security;
alter table public.promo_code_redemptions enable row level security;
drop policy if exists "active promo codes readable" on public.promo_codes;
create policy "active promo codes readable" on public.promo_codes for select to authenticated
using (is_active or public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo codes admin manage" on public.promo_codes;
create policy "promo codes admin manage" on public.promo_codes for all to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo redemption admin read" on public.promo_code_redemptions;
create policy "promo redemption admin read" on public.promo_code_redemptions for select to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
revoke insert,update,delete on public.promo_code_redemptions from anon,authenticated;
grant select,insert,update,delete on public.promo_codes to authenticated;
grant select on public.promo_code_redemptions to authenticated;

-- One shared validator is used by preview and both checkout paths.
create or replace function public.promo_quote(
  p_item_type text, p_item_id uuid, p_payment_method text, p_code text
) returns jsonb
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_user uuid := auth.uid();
  v_p public.promo_codes%rowtype;
  v_base numeric(12,2);
  v_base_vcoin bigint := 0;
  v_discount numeric(12,2) := 0;
  v_discount_vcoin bigint := 0;
  v_name text;
  v_uses bigint;
  v_user_uses bigint;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_item_type='subscription' then
    select price_cash,price_vcoin,name into v_base,v_base_vcoin,v_name from public.subscription_plans
      where id=p_item_id and is_active;
  elsif p_item_type='vcoin_package' then
    select price_cash,name into v_base,v_name from public.vcoin_packages where id=p_item_id and is_active;
    v_base_vcoin := 0;
  else raise exception 'Unsupported store item'; end if;
  if v_name is null then raise exception 'Product is unavailable'; end if;
  if p_payment_method not in ('cash','vcoin') then raise exception 'Unsupported payment method'; end if;
  if p_payment_method='vcoin' and (p_item_type<>'subscription' or v_base_vcoin<=0) then
    raise exception 'This item is not available for VCoin payment';
  end if;
  if coalesce(trim(p_code),'')='' then
    return jsonb_build_object('valid',true,'item_name',v_name,
      'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
      'discount_amount',0,'final_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end);
  end if;
  select * into v_p from public.promo_codes where code=upper(trim(p_code)) and is_active for update;
  if not found then raise exception 'Promo code is invalid or inactive'; end if;
  if v_p.starts_at is not null and now()<v_p.starts_at then raise exception 'Promo code is not active yet'; end if;
  if v_p.expires_at is not null and now()>=v_p.expires_at then raise exception 'Promo code has expired'; end if;
  if v_p.payment_scope not in ('both',p_payment_method) then raise exception 'Promo code is not valid for this payment method'; end if;
  if v_p.applies_to<>'all' and v_p.applies_to<>p_item_type then
    if v_p.applies_to<>'specific_item' or v_p.target_item_id is distinct from p_item_id then
      raise exception 'Promo code does not apply to this product';
    end if;
  elsif v_p.applies_to='specific_item' and v_p.target_item_id is distinct from p_item_id then
    raise exception 'Promo code does not apply to this product';
  end if;
  select count(*) into v_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and status in ('pending','completed');
  if v_p.max_uses is not null and v_uses>=v_p.max_uses then raise exception 'Promo code usage limit reached'; end if;
  select count(*) into v_user_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and user_id=v_user and status in ('pending','completed');
  if v_user_uses>=v_p.per_user_limit then raise exception 'You have already used this promo code'; end if;
  if v_p.discount_type='percent' then
    if p_payment_method='cash' then v_discount:=round(v_base*least(v_p.discount_value,100)/100,2);
    else v_discount_vcoin:=round(v_base_vcoin*least(v_p.discount_value,100)/100)::bigint; end if;
  elsif p_payment_method='cash' and v_p.discount_currency='cash' then
    v_discount:=least(v_base,v_p.discount_value);
  elsif p_payment_method='vcoin' and v_p.discount_currency='vcoin' then
    v_discount_vcoin:=least(v_base_vcoin,round(v_p.discount_value)::bigint);
  else raise exception 'This fixed discount is for a different currency'; end if;
  return jsonb_build_object('valid',true,'promo_code_id',v_p.id,'code',v_p.code,'item_name',v_name,
    'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
    'discount_amount',case when p_payment_method='cash' then v_discount else v_discount_vcoin end,
    'final_amount',case when p_payment_method='cash' then greatest(v_base-v_discount,0) else greatest(v_base_vcoin-v_discount_vcoin,0) end,
    'discount_type',v_p.discount_type);
end;
$$;

create or replace function public.validate_promo_code(
  p_item_type text,p_item_id uuid,p_payment_method text,p_code text
) returns jsonb language sql security definer set search_path=public
as $$ select public.promo_quote(p_item_type,p_item_id,p_payment_method,p_code); $$;

-- Recalculate and store the discount atomically at the moment of VCoin purchase.
drop function if exists public.purchase_subscription_with_vcoins(uuid,uuid);
create or replace function public.purchase_subscription_with_vcoins(
  p_plan_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_plan public.subscription_plans%rowtype; v_wallet public.wallets%rowtype;
  v_order uuid; v_expiry timestamptz; v_balance bigint; v_quote jsonb;
  v_price bigint; v_discount bigint; v_promo uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_plan from public.subscription_plans where id=p_plan_id and is_active and allow_vcoin for share;
  if not found or v_plan.price_vcoin<=0 then raise exception 'Subscription is unavailable for VCoin'; end if;
  v_quote:=public.promo_quote('subscription',p_plan_id,'vcoin',p_promo_code);
  v_price:=coalesce((v_quote->>'final_amount')::bigint,v_plan.price_vcoin);
  v_discount:=v_plan.price_vcoin-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  insert into public.wallets(user_id) values(v_user) on conflict(user_id) do nothing;
  select * into v_wallet from public.wallets where user_id=v_user for update;
  if v_wallet.balance<v_price then raise exception 'Insufficient VCoin Balance'; end if;
  insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_vcoin,original_amount_vcoin,discount_vcoin,promo_code_id,status,idempotency_key)
    values(v_user,'subscription',v_plan.id,v_plan.duration_days,'vcoin',v_price,v_plan.price_vcoin,v_discount,v_promo,'completed',p_idempotency_key)
    returning id into v_order;
  v_balance:=v_wallet.balance-v_price;
  update public.wallets set balance=v_balance,updated_at=now() where user_id=v_user;
  insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,reference_id)
    values(v_user,-v_price,v_balance,'subscription',v_plan.name||' subscription'||case when v_discount>0 then ' (promo discount)' else '' end,v_order);
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status,completed_at)
      values(v_promo,v_user,v_order,'completed',now());
  end if;
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry from public.user_subscriptions where user_id=v_user and status='active';
  update public.user_subscriptions set status='expired' where user_id=v_user and status='active' and expires_at<=now();
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
    values(v_user,v_plan.id,now(),v_expiry+make_interval(days=>v_plan.duration_days),'active');
  update public.orders set completed_at=now() where id=v_order;
  insert into public.notifications(user_id,title,body,icon,reference_id)
    values(v_user,v_plan.name||' activated',v_plan.duration_days||' days of '||v_plan.name||' activated','crown',v_order);
  return jsonb_build_object('order_id',v_order,'status','completed','balance',v_balance,'discount_vcoin',v_discount);
end;
$$;

-- Manual-cash orders reserve the code until admin approval; rejected orders release it.
drop function if exists public.create_manual_cash_order(text,uuid,uuid,uuid);
create or replace function public.create_manual_cash_order(
  p_item_type text,p_item_id uuid,p_payment_method_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_order uuid; v_price numeric(12,2); v_original numeric(12,2);
  v_duration integer; v_method public.payment_methods%rowtype; v_quote jsonb; v_promo uuid; v_discount numeric(12,2);
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_method from public.payment_methods where id=p_payment_method_id and is_active;
  if not found then raise exception 'Payment method is unavailable'; end if;
  v_quote:=public.promo_quote(p_item_type,p_item_id,'cash',p_promo_code);
  v_price:=(v_quote->>'final_amount')::numeric;
  v_original:=(v_quote->>'original_amount')::numeric;
  v_discount:=v_original-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  if p_item_type='subscription' then
    select duration_days into v_duration from public.subscription_plans where id=p_item_id and is_active and allow_manual_cash;
    if not found then raise exception 'Subscription is unavailable for cash payment'; end if;
    insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'subscription',p_item_id,v_duration,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  elsif p_item_type='vcoin_package' then
    insert into public.orders(user_id,item_type,package_id,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'vcoin_package',p_item_id,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  else raise exception 'Unsupported store item'; end if;
  insert into public.payments(order_id,payment_method_id,status) values(v_order,p_payment_method_id,'pending');
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status)
      values(v_promo,v_user,v_order,'pending');
  end if;
  return jsonb_build_object('order_id',v_order,'status','pending_review','amount_cash',v_price,'original_amount_cash',v_original,'discount_cash',v_discount);
end;
$$;

-- Keep promo redemption state synchronized with cash order approval/rejection.
create or replace function public.sync_promo_redemption_status()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.status is distinct from old.status then
    update public.promo_code_redemptions
      set status=case when new.status='completed' then 'completed' when new.status in ('rejected','cancelled','refunded') then 'rejected' else status end,
          completed_at=case when new.status='completed' then now() else completed_at end
      where order_id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists orders_sync_promo_redemption on public.orders;
create trigger orders_sync_promo_redemption after update of status on public.orders
for each row execute function public.sync_promo_redemption_status();

revoke all on function public.promo_quote(text,uuid,text,text) from public,anon;
revoke all on function public.validate_promo_code(text,uuid,text,text) from public,anon;
revoke all on function public.purchase_subscription_with_vcoins(uuid,uuid,text) from public,anon;
revoke all on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) from public,anon;
grant execute on function public.promo_quote(text,uuid,text,text) to authenticated;
grant execute on function public.validate_promo_code(text,uuid,text,text) to authenticated;
grant execute on function public.purchase_subscription_with_vcoins(uuid,uuid,text) to authenticated;
grant execute on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) to authenticated;
),
  constraint promo_code_percent_limit check (discount_type <> 'percent' or discount_value < 100),
  constraint promo_code_fixed_currency check (discount_type <> 'fixed' or discount_currency in ('cash','vcoin'))
);
create index if not exists promo_codes_active_idx on public.promo_codes(is_active, starts_at, expires_at);
alter table public.orders add column if not exists promo_code_id uuid references public.promo_codes(id) on delete set null;
alter table public.orders add column if not exists original_amount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists original_amount_vcoin bigint not null default 0;
alter table public.orders add column if not exists discount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists discount_vcoin bigint not null default 0;

create table if not exists public.promo_code_redemptions (
  id uuid primary key default gen_random_uuid(),
  promo_code_id uuid not null references public.promo_codes(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  order_id uuid not null unique references public.orders(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','completed','rejected')),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
create index if not exists promo_redemptions_code_status_idx on public.promo_code_redemptions(promo_code_id,status);
create index if not exists promo_redemptions_user_idx on public.promo_code_redemptions(promo_code_id,user_id,status);

alter table public.promo_codes enable row level security;
alter table public.promo_code_redemptions enable row level security;
drop policy if exists "active promo codes readable" on public.promo_codes;
create policy "active promo codes readable" on public.promo_codes for select to authenticated
using (is_active or public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo codes admin manage" on public.promo_codes;
create policy "promo codes admin manage" on public.promo_codes for all to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo redemption admin read" on public.promo_code_redemptions;
create policy "promo redemption admin read" on public.promo_code_redemptions for select to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
revoke insert,update,delete on public.promo_code_redemptions from anon,authenticated;
grant select,insert,update,delete on public.promo_codes to authenticated;
grant select on public.promo_code_redemptions to authenticated;

-- One shared validator is used by preview and both checkout paths.
create or replace function public.promo_quote(
  p_item_type text, p_item_id uuid, p_payment_method text, p_code text
) returns jsonb
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_user uuid := auth.uid();
  v_p public.promo_codes%rowtype;
  v_base numeric(12,2);
  v_base_vcoin bigint := 0;
  v_discount numeric(12,2) := 0;
  v_discount_vcoin bigint := 0;
  v_name text;
  v_uses bigint;
  v_user_uses bigint;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_item_type='subscription' then
    select price_cash,price_vcoin,name into v_base,v_base_vcoin,v_name from public.subscription_plans
      where id=p_item_id and is_active;
  elsif p_item_type='vcoin_package' then
    select price_cash,name into v_base,v_name from public.vcoin_packages where id=p_item_id and is_active;
    v_base_vcoin := 0;
  else raise exception 'Unsupported store item'; end if;
  if v_name is null then raise exception 'Product is unavailable'; end if;
  if p_payment_method not in ('cash','vcoin') then raise exception 'Unsupported payment method'; end if;
  if p_payment_method='vcoin' and (p_item_type<>'subscription' or v_base_vcoin<=0) then
    raise exception 'This item is not available for VCoin payment';
  end if;
  if coalesce(trim(p_code),'')='' then
    return jsonb_build_object('valid',true,'item_name',v_name,
      'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
      'discount_amount',0,'final_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end);
  end if;
  select * into v_p from public.promo_codes where code=upper(trim(p_code)) and is_active for update;
  if not found then raise exception 'Promo code is invalid or inactive'; end if;
  if v_p.starts_at is not null and now()<v_p.starts_at then raise exception 'Promo code is not active yet'; end if;
  if v_p.expires_at is not null and now()>=v_p.expires_at then raise exception 'Promo code has expired'; end if;
  if v_p.payment_scope not in ('both',p_payment_method) then raise exception 'Promo code is not valid for this payment method'; end if;
  if v_p.applies_to<>'all' and v_p.applies_to<>p_item_type then
    if v_p.applies_to<>'specific_item' or v_p.target_item_id is distinct from p_item_id then
      raise exception 'Promo code does not apply to this product';
    end if;
  elsif v_p.applies_to='specific_item' and v_p.target_item_id is distinct from p_item_id then
    raise exception 'Promo code does not apply to this product';
  end if;
  select count(*) into v_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and status in ('pending','completed');
  if v_p.max_uses is not null and v_uses>=v_p.max_uses then raise exception 'Promo code usage limit reached'; end if;
  select count(*) into v_user_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and user_id=v_user and status in ('pending','completed');
  if v_user_uses>=v_p.per_user_limit then raise exception 'You have already used this promo code'; end if;
  if v_p.discount_type='percent' then
    if p_payment_method='cash' then v_discount:=round(v_base*least(v_p.discount_value,100)/100,2);
    else v_discount_vcoin:=round(v_base_vcoin*least(v_p.discount_value,100)/100)::bigint; end if;
  elsif p_payment_method='cash' and v_p.discount_currency='cash' then
    v_discount:=least(v_base,v_p.discount_value);
  elsif p_payment_method='vcoin' and v_p.discount_currency='vcoin' then
    v_discount_vcoin:=least(v_base_vcoin,round(v_p.discount_value)::bigint);
  else raise exception 'This fixed discount is for a different currency'; end if;
  if (p_payment_method='cash' and v_base-v_discount<=0) or (p_payment_method='vcoin' and v_base_vcoin-v_discount_vcoin<=0) then
    raise exception 'Promo discount must leave a positive amount to pay';
  end if;
  return jsonb_build_object('valid',true,'promo_code_id',v_p.id,'code',v_p.code,'item_name',v_name,
    'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
    'discount_amount',case when p_payment_method='cash' then v_discount else v_discount_vcoin end,
    'final_amount',case when p_payment_method='cash' then greatest(v_base-v_discount,0) else greatest(v_base_vcoin-v_discount_vcoin,0) end,
    'discount_type',v_p.discount_type);
end;
$$;

create or replace function public.validate_promo_code(
  p_item_type text,p_item_id uuid,p_payment_method text,p_code text
) returns jsonb language sql security definer set search_path=public
as $$ select public.promo_quote(p_item_type,p_item_id,p_payment_method,p_code); $$;

-- Recalculate and store the discount atomically at the moment of VCoin purchase.
drop function if exists public.purchase_subscription_with_vcoins(uuid,uuid);
create or replace function public.purchase_subscription_with_vcoins(
  p_plan_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_plan public.subscription_plans%rowtype; v_wallet public.wallets%rowtype;
  v_order uuid; v_expiry timestamptz; v_balance bigint; v_quote jsonb;
  v_price bigint; v_discount bigint; v_promo uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_plan from public.subscription_plans where id=p_plan_id and is_active and allow_vcoin for share;
  if not found or v_plan.price_vcoin<=0 then raise exception 'Subscription is unavailable for VCoin'; end if;
  v_quote:=public.promo_quote('subscription',p_plan_id,'vcoin',p_promo_code);
  v_price:=coalesce((v_quote->>'final_amount')::bigint,v_plan.price_vcoin);
  v_discount:=v_plan.price_vcoin-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  insert into public.wallets(user_id) values(v_user) on conflict(user_id) do nothing;
  select * into v_wallet from public.wallets where user_id=v_user for update;
  if v_wallet.balance<v_price then raise exception 'Insufficient VCoin Balance'; end if;
  insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_vcoin,original_amount_vcoin,discount_vcoin,promo_code_id,status,idempotency_key)
    values(v_user,'subscription',v_plan.id,v_plan.duration_days,'vcoin',v_price,v_plan.price_vcoin,v_discount,v_promo,'completed',p_idempotency_key)
    returning id into v_order;
  v_balance:=v_wallet.balance-v_price;
  update public.wallets set balance=v_balance,updated_at=now() where user_id=v_user;
  insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,reference_id)
    values(v_user,-v_price,v_balance,'subscription',v_plan.name||' subscription'||case when v_discount>0 then ' (promo discount)' else '' end,v_order);
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status,completed_at)
      values(v_promo,v_user,v_order,'completed',now());
  end if;
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry from public.user_subscriptions where user_id=v_user and status='active';
  update public.user_subscriptions set status='expired' where user_id=v_user and status='active' and expires_at<=now();
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
    values(v_user,v_plan.id,now(),v_expiry+make_interval(days=>v_plan.duration_days),'active');
  update public.orders set completed_at=now() where id=v_order;
  insert into public.notifications(user_id,title,body,icon,reference_id)
    values(v_user,v_plan.name||' activated',v_plan.duration_days||' days of '||v_plan.name||' activated','crown',v_order);
  return jsonb_build_object('order_id',v_order,'status','completed','balance',v_balance,'discount_vcoin',v_discount);
end;
$$;

-- Manual-cash orders reserve the code until admin approval; rejected orders release it.
drop function if exists public.create_manual_cash_order(text,uuid,uuid,uuid);
create or replace function public.create_manual_cash_order(
  p_item_type text,p_item_id uuid,p_payment_method_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_order uuid; v_price numeric(12,2); v_original numeric(12,2);
  v_duration integer; v_method public.payment_methods%rowtype; v_quote jsonb; v_promo uuid; v_discount numeric(12,2);
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_method from public.payment_methods where id=p_payment_method_id and is_active;
  if not found then raise exception 'Payment method is unavailable'; end if;
  v_quote:=public.promo_quote(p_item_type,p_item_id,'cash',p_promo_code);
  v_price:=(v_quote->>'final_amount')::numeric;
  v_original:=(v_quote->>'original_amount')::numeric;
  v_discount:=v_original-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  if p_item_type='subscription' then
    select duration_days into v_duration from public.subscription_plans where id=p_item_id and is_active and allow_manual_cash;
    if not found then raise exception 'Subscription is unavailable for cash payment'; end if;
    insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'subscription',p_item_id,v_duration,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  elsif p_item_type='vcoin_package' then
    insert into public.orders(user_id,item_type,package_id,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'vcoin_package',p_item_id,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  else raise exception 'Unsupported store item'; end if;
  insert into public.payments(order_id,payment_method_id,status) values(v_order,p_payment_method_id,'pending');
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status)
      values(v_promo,v_user,v_order,'pending');
  end if;
  return jsonb_build_object('order_id',v_order,'status','pending_review','amount_cash',v_price,'original_amount_cash',v_original,'discount_cash',v_discount);
end;
$$;

-- Keep promo redemption state synchronized with cash order approval/rejection.
create or replace function public.sync_promo_redemption_status()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.status is distinct from old.status then
    update public.promo_code_redemptions
      set status=case when new.status='completed' then 'completed' when new.status in ('rejected','cancelled','refunded') then 'rejected' else status end,
          completed_at=case when new.status='completed' then now() else completed_at end
      where order_id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists orders_sync_promo_redemption on public.orders;
create trigger orders_sync_promo_redemption after update of status on public.orders
for each row execute function public.sync_promo_redemption_status();

revoke all on function public.promo_quote(text,uuid,text,text) from public,anon;
revoke all on function public.validate_promo_code(text,uuid,text,text) from public,anon;
revoke all on function public.purchase_subscription_with_vcoins(uuid,uuid,text) from public,anon;
revoke all on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) from public,anon;
grant execute on function public.promo_quote(text,uuid,text,text) to authenticated;
grant execute on function public.validate_promo_code(text,uuid,text,text) to authenticated;
grant execute on function public.purchase_subscription_with_vcoins(uuid,uuid,text) to authenticated;
grant execute on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) to authenticated;
),
  constraint promo_code_percent_limit check (discount_type <> 'percent' or discount_value < 100),
  constraint promo_code_fixed_currency check (discount_type <> 'fixed' or discount_currency in ('cash','vcoin'))
);
create index if not exists promo_codes_active_idx on public.promo_codes(is_active, starts_at, expires_at);
alter table public.orders add column if not exists promo_code_id uuid references public.promo_codes(id) on delete set null;
alter table public.orders add column if not exists original_amount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists original_amount_vcoin bigint not null default 0;
alter table public.orders add column if not exists discount_cash numeric(12,2) not null default 0;
alter table public.orders add column if not exists discount_vcoin bigint not null default 0;

create table if not exists public.promo_code_redemptions (
  id uuid primary key default gen_random_uuid(),
  promo_code_id uuid not null references public.promo_codes(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  order_id uuid not null unique references public.orders(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','completed','rejected')),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
create index if not exists promo_redemptions_code_status_idx on public.promo_code_redemptions(promo_code_id,status);
create index if not exists promo_redemptions_user_idx on public.promo_code_redemptions(promo_code_id,user_id,status);

alter table public.promo_codes enable row level security;
alter table public.promo_code_redemptions enable row level security;
drop policy if exists "active promo codes readable" on public.promo_codes;
create policy "active promo codes readable" on public.promo_codes for select to authenticated
using (is_active or public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo codes admin manage" on public.promo_codes;
create policy "promo codes admin manage" on public.promo_codes for all to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "promo redemption admin read" on public.promo_code_redemptions;
create policy "promo redemption admin read" on public.promo_code_redemptions for select to authenticated
using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
revoke insert,update,delete on public.promo_code_redemptions from anon,authenticated;
grant select,insert,update,delete on public.promo_codes to authenticated;
grant select on public.promo_code_redemptions to authenticated;

-- One shared validator is used by preview and both checkout paths.
create or replace function public.promo_quote(
  p_item_type text, p_item_id uuid, p_payment_method text, p_code text
) returns jsonb
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_user uuid := auth.uid();
  v_p public.promo_codes%rowtype;
  v_base numeric(12,2);
  v_base_vcoin bigint := 0;
  v_discount numeric(12,2) := 0;
  v_discount_vcoin bigint := 0;
  v_name text;
  v_uses bigint;
  v_user_uses bigint;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_item_type='subscription' then
    select price_cash,price_vcoin,name into v_base,v_base_vcoin,v_name from public.subscription_plans
      where id=p_item_id and is_active;
  elsif p_item_type='vcoin_package' then
    select price_cash,name into v_base,v_name from public.vcoin_packages where id=p_item_id and is_active;
    v_base_vcoin := 0;
  else raise exception 'Unsupported store item'; end if;
  if v_name is null then raise exception 'Product is unavailable'; end if;
  if p_payment_method not in ('cash','vcoin') then raise exception 'Unsupported payment method'; end if;
  if p_payment_method='vcoin' and (p_item_type<>'subscription' or v_base_vcoin<=0) then
    raise exception 'This item is not available for VCoin payment';
  end if;
  if coalesce(trim(p_code),'')='' then
    return jsonb_build_object('valid',true,'item_name',v_name,
      'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
      'discount_amount',0,'final_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end);
  end if;
  select * into v_p from public.promo_codes where code=upper(trim(p_code)) and is_active for update;
  if not found then raise exception 'Promo code is invalid or inactive'; end if;
  if v_p.starts_at is not null and now()<v_p.starts_at then raise exception 'Promo code is not active yet'; end if;
  if v_p.expires_at is not null and now()>=v_p.expires_at then raise exception 'Promo code has expired'; end if;
  if v_p.payment_scope not in ('both',p_payment_method) then raise exception 'Promo code is not valid for this payment method'; end if;
  if v_p.applies_to<>'all' and v_p.applies_to<>p_item_type then
    if v_p.applies_to<>'specific_item' or v_p.target_item_id is distinct from p_item_id then
      raise exception 'Promo code does not apply to this product';
    end if;
  elsif v_p.applies_to='specific_item' and v_p.target_item_id is distinct from p_item_id then
    raise exception 'Promo code does not apply to this product';
  end if;
  select count(*) into v_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and status in ('pending','completed');
  if v_p.max_uses is not null and v_uses>=v_p.max_uses then raise exception 'Promo code usage limit reached'; end if;
  select count(*) into v_user_uses from public.promo_code_redemptions
    where promo_code_id=v_p.id and user_id=v_user and status in ('pending','completed');
  if v_user_uses>=v_p.per_user_limit then raise exception 'You have already used this promo code'; end if;
  if v_p.discount_type='percent' then
    if p_payment_method='cash' then v_discount:=round(v_base*least(v_p.discount_value,100)/100,2);
    else v_discount_vcoin:=round(v_base_vcoin*least(v_p.discount_value,100)/100)::bigint; end if;
  elsif p_payment_method='cash' and v_p.discount_currency='cash' then
    v_discount:=least(v_base,v_p.discount_value);
  elsif p_payment_method='vcoin' and v_p.discount_currency='vcoin' then
    v_discount_vcoin:=least(v_base_vcoin,round(v_p.discount_value)::bigint);
  else raise exception 'This fixed discount is for a different currency'; end if;
  return jsonb_build_object('valid',true,'promo_code_id',v_p.id,'code',v_p.code,'item_name',v_name,
    'original_amount',case when p_payment_method='cash' then v_base else v_base_vcoin end,
    'discount_amount',case when p_payment_method='cash' then v_discount else v_discount_vcoin end,
    'final_amount',case when p_payment_method='cash' then greatest(v_base-v_discount,0) else greatest(v_base_vcoin-v_discount_vcoin,0) end,
    'discount_type',v_p.discount_type);
end;
$$;

create or replace function public.validate_promo_code(
  p_item_type text,p_item_id uuid,p_payment_method text,p_code text
) returns jsonb language sql security definer set search_path=public
as $$ select public.promo_quote(p_item_type,p_item_id,p_payment_method,p_code); $$;

-- Recalculate and store the discount atomically at the moment of VCoin purchase.
drop function if exists public.purchase_subscription_with_vcoins(uuid,uuid);
create or replace function public.purchase_subscription_with_vcoins(
  p_plan_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_plan public.subscription_plans%rowtype; v_wallet public.wallets%rowtype;
  v_order uuid; v_expiry timestamptz; v_balance bigint; v_quote jsonb;
  v_price bigint; v_discount bigint; v_promo uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_plan from public.subscription_plans where id=p_plan_id and is_active and allow_vcoin for share;
  if not found or v_plan.price_vcoin<=0 then raise exception 'Subscription is unavailable for VCoin'; end if;
  v_quote:=public.promo_quote('subscription',p_plan_id,'vcoin',p_promo_code);
  v_price:=coalesce((v_quote->>'final_amount')::bigint,v_plan.price_vcoin);
  v_discount:=v_plan.price_vcoin-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  insert into public.wallets(user_id) values(v_user) on conflict(user_id) do nothing;
  select * into v_wallet from public.wallets where user_id=v_user for update;
  if v_wallet.balance<v_price then raise exception 'Insufficient VCoin Balance'; end if;
  insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_vcoin,original_amount_vcoin,discount_vcoin,promo_code_id,status,idempotency_key)
    values(v_user,'subscription',v_plan.id,v_plan.duration_days,'vcoin',v_price,v_plan.price_vcoin,v_discount,v_promo,'completed',p_idempotency_key)
    returning id into v_order;
  v_balance:=v_wallet.balance-v_price;
  update public.wallets set balance=v_balance,updated_at=now() where user_id=v_user;
  insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,reference_id)
    values(v_user,-v_price,v_balance,'subscription',v_plan.name||' subscription'||case when v_discount>0 then ' (promo discount)' else '' end,v_order);
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status,completed_at)
      values(v_promo,v_user,v_order,'completed',now());
  end if;
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry from public.user_subscriptions where user_id=v_user and status='active';
  update public.user_subscriptions set status='expired' where user_id=v_user and status='active' and expires_at<=now();
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
    values(v_user,v_plan.id,now(),v_expiry+make_interval(days=>v_plan.duration_days),'active');
  update public.orders set completed_at=now() where id=v_order;
  insert into public.notifications(user_id,title,body,icon,reference_id)
    values(v_user,v_plan.name||' activated',v_plan.duration_days||' days of '||v_plan.name||' activated','crown',v_order);
  return jsonb_build_object('order_id',v_order,'status','completed','balance',v_balance,'discount_vcoin',v_discount);
end;
$$;

-- Manual-cash orders reserve the code until admin approval; rejected orders release it.
drop function if exists public.create_manual_cash_order(text,uuid,uuid,uuid);
create or replace function public.create_manual_cash_order(
  p_item_type text,p_item_id uuid,p_payment_method_id uuid,p_idempotency_key uuid,p_promo_code text default null
) returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); v_order uuid; v_price numeric(12,2); v_original numeric(12,2);
  v_duration integer; v_method public.payment_methods%rowtype; v_quote jsonb; v_promo uuid; v_discount numeric(12,2);
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders where user_id=v_user and idempotency_key=p_idempotency_key;
  if v_order is not null then return jsonb_build_object('order_id',v_order,'status','already_processed'); end if;
  select * into v_method from public.payment_methods where id=p_payment_method_id and is_active;
  if not found then raise exception 'Payment method is unavailable'; end if;
  v_quote:=public.promo_quote(p_item_type,p_item_id,'cash',p_promo_code);
  v_price:=(v_quote->>'final_amount')::numeric;
  v_original:=(v_quote->>'original_amount')::numeric;
  v_discount:=v_original-v_price;
  v_promo:=nullif(v_quote->>'promo_code_id','')::uuid;
  if p_item_type='subscription' then
    select duration_days into v_duration from public.subscription_plans where id=p_item_id and is_active and allow_manual_cash;
    if not found then raise exception 'Subscription is unavailable for cash payment'; end if;
    insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'subscription',p_item_id,v_duration,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  elsif p_item_type='vcoin_package' then
    insert into public.orders(user_id,item_type,package_id,payment_method,amount_cash,original_amount_cash,discount_cash,promo_code_id,status,idempotency_key)
      values(v_user,'vcoin_package',p_item_id,'manual_cash',v_price,v_original,v_discount,v_promo,'pending_review',p_idempotency_key) returning id into v_order;
  else raise exception 'Unsupported store item'; end if;
  insert into public.payments(order_id,payment_method_id,status) values(v_order,p_payment_method_id,'pending');
  if v_promo is not null then
    insert into public.promo_code_redemptions(promo_code_id,user_id,order_id,status)
      values(v_promo,v_user,v_order,'pending');
  end if;
  return jsonb_build_object('order_id',v_order,'status','pending_review','amount_cash',v_price,'original_amount_cash',v_original,'discount_cash',v_discount);
end;
$$;

-- Keep promo redemption state synchronized with cash order approval/rejection.
create or replace function public.sync_promo_redemption_status()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  if new.status is distinct from old.status then
    update public.promo_code_redemptions
      set status=case when new.status='completed' then 'completed' when new.status in ('rejected','cancelled','refunded') then 'rejected' else status end,
          completed_at=case when new.status='completed' then now() else completed_at end
      where order_id=new.id;
  end if;
  return new;
end;
$$;
drop trigger if exists orders_sync_promo_redemption on public.orders;
create trigger orders_sync_promo_redemption after update of status on public.orders
for each row execute function public.sync_promo_redemption_status();

revoke all on function public.promo_quote(text,uuid,text,text) from public,anon;
revoke all on function public.validate_promo_code(text,uuid,text,text) from public,anon;
revoke all on function public.purchase_subscription_with_vcoins(uuid,uuid,text) from public,anon;
revoke all on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) from public,anon;
grant execute on function public.promo_quote(text,uuid,text,text) to authenticated;
grant execute on function public.validate_promo_code(text,uuid,text,text) to authenticated;
grant execute on function public.purchase_subscription_with_vcoins(uuid,uuid,text) to authenticated;
grant execute on function public.create_manual_cash_order(text,uuid,uuid,uuid,text) to authenticated;
