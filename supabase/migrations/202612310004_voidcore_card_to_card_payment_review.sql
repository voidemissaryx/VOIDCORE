alter table public.store_orders
  add column if not exists payment_reference text,
  add column if not exists payment_reviewed_at timestamptz,
  add column if not exists payment_reviewed_by uuid references auth.users(id);
alter table public.store_payments
  add column if not exists payment_reference text,
  add column if not exists reviewed_at timestamptz,
  add column if not exists reviewed_by uuid references auth.users(id);

create or replace function public.voidcore_review_card_payment(
  p_order_id uuid,
  p_decision text,
  p_admin_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.store_orders%rowtype;
  v_product public.store_products%rowtype;
  v_wallet_after bigint;
  v_coins bigint;
begin
  if p_decision not in ('approve','reject') or p_admin_id is null then
    raise exception 'INVALID_REVIEW_REQUEST';
  end if;
  select * into v_order from public.store_orders where id = p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.payment_method <> 'card_to_card' then raise exception 'NOT_CARD_TO_CARD'; end if;
  if v_order.payment_status <> 'Awaiting payment' then raise exception 'PAYMENT_ALREADY_REVIEWED'; end if;

  if p_decision = 'reject' then
    update public.store_orders set status='Payment rejected',payment_status='Rejected',
      payment_reviewed_at=now(),payment_reviewed_by=p_admin_id where id=p_order_id;
    update public.store_payments set status='Rejected',reviewed_at=now(),reviewed_by=p_admin_id
      where order_id=p_order_id and method='card_to_card';
    return jsonb_build_object('decision','reject','order_id',p_order_id,'status','Rejected');
  end if;

  if v_order.product_type='subscription' then
    select * into v_product from public.store_products
      where id=v_order.product_id and type='subscription';
    if not found or v_order.months not in (1,3,6,12) then raise exception 'SUBSCRIPTION_PRODUCT_UNAVAILABLE'; end if;
    update public.user_entitlements set plan_name=v_product.name,
      volume_bytes=coalesce(v_product.volume_bytes,0),used_bytes=0,starts_at=now(),
      expires_at=now()+make_interval(months=>v_order.months),
      quota_day=(now() at time zone 'Asia/Tehran')::date,updated_at=now()
      where user_id=v_order.user_id;
    if not found then
      insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,starts_at,expires_at,quota_day,updated_at)
      values(v_order.user_id,v_product.name,coalesce(v_product.volume_bytes,0),0,now(),
        now()+make_interval(months=>v_order.months),(now() at time zone 'Asia/Tehran')::date,now());
    end if;
  elsif v_order.product_type='coin' then
    select * into v_product from public.store_products where id=v_order.product_id and type='coin';
    if not found then raise exception 'COIN_PRODUCT_UNAVAILABLE'; end if;
    v_coins:=coalesce(v_product.amount,0)+coalesce(v_product.bonus,0);
    if v_coins<=0 then raise exception 'INVALID_COIN_REWARD'; end if;
    insert into public.vcoin_wallets(user_id,balance) values(v_order.user_id,0)
      on conflict(user_id) do nothing;
    update public.vcoin_wallets set balance=balance+v_coins,updated_at=now()
      where user_id=v_order.user_id returning balance into v_wallet_after;
    insert into public.vcoin_ledger(user_id,amount,reason,reference_id)
      values(v_order.user_id,v_coins,'card_to_card_coin_purchase',p_order_id);
  else
    raise exception 'UNSUPPORTED_PRODUCT_TYPE';
  end if;

  update public.store_orders set status='Completed',payment_status='Paid',
    payment_reviewed_at=now(),payment_reviewed_by=p_admin_id where id=p_order_id;
  update public.store_payments set status='Paid',reviewed_at=now(),reviewed_by=p_admin_id
    where order_id=p_order_id and method='card_to_card';
  return jsonb_build_object('decision','approve','order_id',p_order_id,'status','Paid',
    'wallet_balance',v_wallet_after,'vcoins_credited',v_coins);
end;
$$;
revoke all on function public.voidcore_review_card_payment(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.voidcore_review_card_payment(uuid,text,uuid) to service_role;