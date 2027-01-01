
create or replace function public.voidcore_purchase_subscription_vcoin(
  p_user_id uuid,p_product_id text,p_months integer,p_full_name text,p_email text,p_discount_toman bigint default 0
) returns jsonb
language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_product public.store_products%rowtype;
  v_ent public.user_entitlements%rowtype;
  v_current_volume bigint:=0;
  v_price bigint; v_discount bigint; v_final_toman bigint; v_charge bigint;
  v_balance bigint; v_order public.store_orders%rowtype; v_wallet_after bigint;
begin
  if p_user_id is null or p_full_name is null or length(trim(p_full_name))<2
    or p_email is null or p_email !~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    or p_months not in (1,3,6,12) then raise exception 'INVALID_ORDER_DETAILS'; end if;
  select * into v_product from public.store_products
    where id=p_product_id and enabled=true and type='subscription' for share;
  if not found then raise exception 'VCoin can only purchase an enabled subscription'; end if;

  v_ent:=public.voidcore_get_entitlement(p_user_id);
  if v_ent.plan_name<>'Free' and v_ent.expires_at is not null and v_ent.expires_at>now() then
    v_current_volume:=coalesce(v_ent.volume_bytes,0);
  end if;
  if v_current_volume>coalesce(v_product.volume_bytes,0) then
    raise exception 'ACTIVE_PLAN_DOWNGRADE_NOT_ALLOWED';
  end if;

  v_price:=coalesce((v_product.prices->>p_months::text)::bigint,0);
  if v_price<=0 then raise exception 'PRODUCT_PRICE_NOT_CONFIGURED'; end if;
  v_discount:=greatest(0,least(v_price,coalesce(p_discount_toman,0)));
  v_final_toman:=v_price-v_discount;
  v_charge:=ceil(v_final_toman::numeric/1000)::bigint;

  insert into public.vcoin_wallets(user_id,balance) values(p_user_id,0) on conflict(user_id) do nothing;
  select balance into v_balance from public.vcoin_wallets where user_id=p_user_id for update;
  if v_balance<v_charge then raise exception 'INSUFFICIENT_VCOINS'; end if;
  update public.vcoin_wallets set balance=balance-v_charge,updated_at=now()
    where user_id=p_user_id returning balance into v_wallet_after;

  insert into public.store_orders(user_id,product_id,product_name,product_type,quantity,months,full_name,email,payment_method,original_price_toman,discount_toman,final_price_toman,status,payment_status)
  values(p_user_id,v_product.id,v_product.name,'subscription',1,p_months,trim(p_full_name),lower(trim(p_email)),'buy_with_vcoin',v_price,v_discount,v_final_toman,'Completed','Paid')
  returning * into v_order;
  insert into public.store_payments(order_id,user_id,amount_toman,method,status)
    values(v_order.id,p_user_id,v_final_toman,'buy_with_vcoin','Paid');
  insert into public.vcoin_ledger(user_id,amount,reason,reference_id)
    values(p_user_id,-v_charge,'subscription_purchase',v_order.id);

  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,starts_at,expires_at,quota_day,activation_source,updated_at)
  values(p_user_id,v_product.name,coalesce(v_product.volume_bytes,0),0,now(),now()+make_interval(months=>p_months),(now() at time zone 'Asia/Tehran')::date,'purchase',now())
  on conflict(user_id) do update set
    plan_name=excluded.plan_name,volume_bytes=excluded.volume_bytes,used_bytes=0,
    starts_at=excluded.starts_at,expires_at=excluded.expires_at,quota_day=excluded.quota_day,
    activation_source='purchase',updated_at=now();

  return jsonb_build_object('order',to_jsonb(v_order),'wallet_balance',v_wallet_after,'vcoins_charged',v_charge);
end;
$function$;
