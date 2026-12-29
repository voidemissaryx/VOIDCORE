-- VOIDCORE 2.4.0 monetization transactions and authorization hardening.
-- All balance, order, subscription and payment state transitions are server-side and atomic.

create or replace function public.is_voidcore_admin(required_permission text default null)
returns boolean
language sql stable security definer
set search_path = public, auth
as $$
  select
    auth.uid() = '94b075d7-2d97-40d0-86d8-22a1b075d473'::uuid
    or exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'admin'
    )
    or coalesce((auth.jwt() -> 'app_metadata' -> 'voidcore_admin' -> 'permissions' ->> 'full_access')::boolean, false)
    or (
      required_permission is not null
      and coalesce((auth.jwt() -> 'app_metadata' -> 'voidcore_admin' -> 'permissions' ->> required_permission)::boolean, false)
    );
$$;

-- Admin-managed catalog rows are writable only through an authorized admin session.
drop policy if exists "store categories admin manage" on public.store_categories;
create policy "store categories admin manage" on public.store_categories
  for all to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
  with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "subscription plans admin manage" on public.subscription_plans;
create policy "subscription plans admin manage" on public.subscription_plans
  for all to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
  with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "vcoin packages admin manage" on public.vcoin_packages;
create policy "vcoin packages admin manage" on public.vcoin_packages
  for all to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
  with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));
drop policy if exists "payment methods admin manage" on public.payment_methods;
create policy "payment methods admin manage" on public.payment_methods
  for all to authenticated
  using (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'))
  with check (public.is_voidcore_admin('manage_store') or public.is_voidcore_admin('manage_accounts'));

grant insert, update, delete on public.store_categories, public.subscription_plans,
  public.vcoin_packages, public.payment_methods to authenticated;

create or replace function public.create_manual_cash_order(
  p_item_type text,
  p_item_id uuid,
  p_payment_method_id uuid,
  p_idempotency_key uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_order uuid;
  v_price numeric(12,2);
  v_duration integer;
  v_plan_name text;
  v_method public.payment_methods%rowtype;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_idempotency_key is null then raise exception 'Idempotency key required'; end if;
  select id into v_order from public.orders
    where user_id = v_user and idempotency_key = p_idempotency_key;
  if v_order is not null then
    return jsonb_build_object('order_id', v_order, 'status', 'already_processed');
  end if;
  select * into v_method from public.payment_methods
    where id = p_payment_method_id and is_active;
  if not found then raise exception 'Payment method is unavailable'; end if;

  if p_item_type = 'subscription' then
    select price_cash, duration_days, name into v_price, v_duration, v_plan_name
      from public.subscription_plans
      where id = p_item_id and is_active and allow_manual_cash;
    if not found or v_price <= 0 then raise exception 'Subscription is unavailable for cash payment'; end if;
    insert into public.orders(user_id,item_type,plan_id,duration_days,payment_method,amount_cash,status,idempotency_key)
      values(v_user,'subscription',p_item_id,v_duration,'manual_cash',v_price,'pending_review',p_idempotency_key)
      returning id into v_order;
  elsif p_item_type = 'vcoin_package' then
    select price_cash into v_price from public.vcoin_packages
      where id = p_item_id and is_active;
    if not found or v_price <= 0 then raise exception 'VCoin package is unavailable'; end if;
    insert into public.orders(user_id,item_type,package_id,payment_method,amount_cash,status,idempotency_key)
      values(v_user,'vcoin_package',p_item_id,'manual_cash',v_price,'pending_review',p_idempotency_key)
      returning id into v_order;
  else
    raise exception 'Unsupported store item';
  end if;

  insert into public.payments(order_id,payment_method_id,status)
    values(v_order,p_payment_method_id,'pending');
  return jsonb_build_object('order_id',v_order,'status','pending_review','amount_cash',v_price);
end;
$$;

create or replace function public.submit_cash_order_receipt(
  p_order_id uuid,
  p_receipt_path text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_receipt_path is null or length(p_receipt_path) > 500
     or split_part(p_receipt_path,'/',1) <> v_user::text then
    raise exception 'Invalid receipt path';
  end if;
  update public.payments p
    set receipt_path = p_receipt_path
    from public.orders o
    where p.order_id = p_order_id and o.id = p.order_id
      and o.user_id = v_user and o.status = 'pending_review'
      and p.status = 'pending';
  if not found then raise exception 'Pending order not found'; end if;
end;
$$;

create or replace function public.admin_review_cash_order(
  p_order_id uuid,
  p_approve boolean,
  p_rejection_reason text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid := auth.uid();
  v_order public.orders%rowtype;
  v_payment public.payments%rowtype;
  v_plan public.subscription_plans%rowtype;
  v_package public.vcoin_packages%rowtype;
  v_balance bigint;
  v_expiry timestamptz;
  v_credit bigint;
begin
  if v_admin is null or not (
    public.is_voidcore_admin('manage_payments')
    or public.is_voidcore_admin('manage_accounts')
  ) then raise exception 'Manage payments permission required'; end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.status <> 'pending_review' then
    raise exception 'Order is not awaiting review';
  end if;
  select * into v_payment from public.payments where order_id = p_order_id for update;
  if not found or v_payment.status <> 'pending' then raise exception 'Payment is not awaiting review'; end if;
  if p_approve and (v_payment.receipt_path is null or length(v_payment.receipt_path) = 0) then
    raise exception 'A receipt must be uploaded before approval';
  end if;

  if not p_approve then
    update public.payments set status='rejected', reviewed_by=v_admin,
      reviewed_at=now(), rejection_reason=coalesce(nullif(trim(p_rejection_reason),''),'Payment rejected')
      where order_id=p_order_id;
    update public.orders set status='rejected' where id=p_order_id;
    insert into public.notifications(user_id,title,body,icon,reference_id)
      values(v_order.user_id,'Payment rejected',
        coalesce(nullif(trim(p_rejection_reason),''),'Your payment could not be verified.'),'payments',p_order_id);
    insert into public.admin_audit_logs(admin_id,target_user_id,action,details)
      values(v_admin,v_order.user_id,'cash_payment_rejected',
        jsonb_build_object('order_id',p_order_id,'reason',p_rejection_reason));
    return jsonb_build_object('order_id',p_order_id,'status','rejected');
  end if;

  if v_order.item_type = 'subscription' then
    select * into v_plan from public.subscription_plans where id=v_order.plan_id;
    if not found then raise exception 'Subscription plan no longer exists'; end if;
    select greatest(coalesce(max(expires_at),now()),now()) into v_expiry
      from public.user_subscriptions
      where user_id=v_order.user_id and status='active';
    update public.user_subscriptions set status='expired'
      where user_id=v_order.user_id and status='active' and expires_at <= now();
    insert into public.user_subscriptions(user_id,plan_id,starts_at,expires_at,status)
      values(v_order.user_id,v_plan.id,now(),
        v_expiry + make_interval(days => v_order.duration_days),'active');
    insert into public.notifications(user_id,title,body,icon,reference_id)
      values(v_order.user_id,v_plan.name || ' activated',
        v_order.duration_days || ' days of ' || v_plan.name || ' activated','crown',p_order_id);
  elsif v_order.item_type = 'vcoin_package' then
    select * into v_package from public.vcoin_packages where id=v_order.package_id;
    if not found then raise exception 'VCoin package no longer exists'; end if;
    v_credit := v_package.base_vcoins + v_package.bonus_vcoins;
    insert into public.wallets(user_id) values(v_order.user_id) on conflict(user_id) do nothing;
    select balance into v_balance from public.wallets where user_id=v_order.user_id for update;
    v_balance := v_balance + v_credit;
    update public.wallets set balance=v_balance,updated_at=now() where user_id=v_order.user_id;
    insert into public.wallet_transactions(user_id,amount,balance_after,transaction_type,description,reference_id,created_by)
      values(v_order.user_id,v_credit,v_balance,'purchase',v_package.name || ' purchase',p_order_id,v_admin);
    insert into public.notifications(user_id,title,body,icon,reference_id)
      values(v_order.user_id,'VCoin Added',
        v_credit || ' VCoins added to your wallet','coins',p_order_id);
  else
    raise exception 'Unsupported order type';
  end if;

  update public.payments set status='approved',reviewed_by=v_admin,reviewed_at=now()
    where order_id=p_order_id;
  update public.orders set status='completed',completed_at=now() where id=p_order_id;
  insert into public.admin_audit_logs(admin_id,target_user_id,action,details)
    values(v_admin,v_order.user_id,'cash_payment_approved',
      jsonb_build_object('order_id',p_order_id,'item_type',v_order.item_type));
  return jsonb_build_object('order_id',p_order_id,'status','completed');
end;
$$;

grant execute on function public.create_manual_cash_order(text,uuid,uuid,uuid) to authenticated;
grant execute on function public.submit_cash_order_receipt(uuid,text) to authenticated;
grant execute on function public.admin_review_cash_order(uuid,boolean,text) to authenticated;
