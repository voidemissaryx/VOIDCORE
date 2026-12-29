-- VOIDCORE 2.4.0 catalog grouping and least-privilege admin read policies.

alter table public.subscription_plans
  add column if not exists category_id uuid references public.store_categories(id) on delete set null;
alter table public.vcoin_packages
  add column if not exists category_id uuid references public.store_categories(id) on delete set null;

drop policy if exists "subscription plans admin catalog read" on public.subscription_plans;
create policy "subscription plans admin catalog read" on public.subscription_plans
  for select to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "vcoin packages admin catalog read" on public.vcoin_packages;
create policy "vcoin packages admin catalog read" on public.vcoin_packages
  for select to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "store categories admin catalog read" on public.store_categories;
create policy "store categories admin catalog read" on public.store_categories
  for select to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "payment methods admin catalog read" on public.payment_methods;
create policy "payment methods admin catalog read" on public.payment_methods
  for select to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));

drop policy if exists "orders payment admins read" on public.orders;
create policy "orders payment admins read" on public.orders
  for select to authenticated
  using (public.is_voidcore_admin('manage_payments'));
drop policy if exists "payments payment admins read" on public.payments;
create policy "payments payment admins read" on public.payments
  for select to authenticated
  using (public.is_voidcore_admin('manage_payments'));
drop policy if exists "payment receipts payment admins read" on storage.objects;
create policy "payment receipts payment admins read" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'voidcore-payment-receipts'
    and public.is_voidcore_admin('manage_payments')
  );

-- Keep the user-facing activation notice consistent with either paid tier.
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
  update public.wallets set balance=v_balance,updated_at=now() where user_id=v_user;
  insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,reference_id)
    values(v_user,-v_plan.price_vcoin,v_balance,'subscription',v_plan.name || ' subscription',v_order);
  select greatest(coalesce(max(expires_at),now()),now()) into v_expiry
    from public.user_subscriptions where user_id=v_user and status='active';
  update public.user_subscriptions set status='expired'
    where user_id=v_user and status='active' and expires_at<=now();
  insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
    values(v_user,v_plan.id,now(),v_expiry+make_interval(days=>v_plan.duration_days),'active');
  update public.orders set completed_at=now() where id=v_order;
  insert into public.notifications(user_id,title,body,icon,reference_id)
    values(v_user,v_plan.name || ' activated',
      v_plan.duration_days || ' days of ' || v_plan.name || ' activated','crown',v_order);
  return jsonb_build_object('order_id',v_order,'status','completed','balance',v_balance);
end;
$$;
