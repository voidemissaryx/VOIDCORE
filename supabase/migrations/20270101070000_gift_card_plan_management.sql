-- Track the source of an active entitlement so only gift-card plans can be cancelled by users.
alter table public.user_entitlements
  add column if not exists activation_source text not null default 'purchase';
alter table public.user_entitlements
  drop constraint if exists user_entitlements_activation_source_check;
alter table public.user_entitlements
  add constraint user_entitlements_activation_source_check
  check (activation_source in ('purchase','gift_card','free','admin'));

create or replace function public.voidcore_cancel_gift_card_plan(p_user_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp'
as $function$
declare v_today date := (now() at time zone 'Asia/Tehran')::date;
begin
  if auth.uid() is distinct from p_user_id then raise exception 'not authorized'; end if;
  update public.user_entitlements
  set plan_name='Free', volume_bytes=524288000, used_bytes=0, starts_at=now(),
      expires_at=null, quota_day=v_today, free_quota_blocked=false,
      activation_source='free', updated_at=now()
  where user_id=p_user_id and activation_source='gift_card'
    and plan_name<>'Free' and (expires_at is null or expires_at>now());
  if not found then raise exception 'No active gift-card subscription can be cancelled'; end if;
  return jsonb_build_object('success',true,'plan_name','Free','volume_bytes',524288000,'used_bytes',0);
end;
$function$;
revoke all on function public.voidcore_cancel_gift_card_plan(uuid) from public,anon;
grant execute on function public.voidcore_cancel_gift_card_plan(uuid) to authenticated;

-- Gift-card subscription redemptions are explicitly marked as gift_card.
create or replace function public.voidcore_redeem_gift_card(p_user_id uuid,p_code text)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp'
as $function$
declare
  v_card public.store_gift_cards%rowtype;
  v_balance bigint;
  v_today date := (now() at time zone 'Asia/Tehran')::date;
  v_rows integer;
begin
  if auth.uid() is distinct from p_user_id then raise exception 'not authorized'; end if;
  if p_code is null or length(trim(p_code))<3 or length(trim(p_code))>64 then raise exception 'Invalid gift card code'; end if;
  select * into v_card from public.store_gift_cards
    where code=upper(regexp_replace(trim(p_code),'\s+','','g')) for update;
  if not found or not v_card.enabled then raise exception 'Gift card is invalid or unavailable'; end if;
  if v_card.expires_at is not null and v_card.expires_at<=now() then raise exception 'Gift card has expired'; end if;
  if v_card.max_uses>0 and v_card.used_count>=v_card.max_uses then raise exception 'Gift card has reached its redemption limit'; end if;
  insert into public.store_gift_card_redemptions(code,user_id) values(v_card.code,p_user_id) on conflict(code,user_id) do nothing;
  get diagnostics v_rows=row_count;
  if v_rows=0 then raise exception 'This gift card has already been redeemed by this account'; end if;
  if v_card.reward_type='coins' then
    if coalesce(v_card.amount,0)<=0 then raise exception 'Gift card reward is not configured'; end if;
    insert into public.vcoin_wallets(user_id,balance) values(p_user_id,0) on conflict(user_id) do nothing;
    select balance into v_balance from public.vcoin_wallets where user_id=p_user_id for update;
    update public.vcoin_wallets set balance=balance+v_card.amount,updated_at=now()
      where user_id=p_user_id returning balance into v_balance;
    insert into public.vcoin_ledger(user_id,amount,reason)
      values(p_user_id,v_card.amount,'gift_card_redemption: '||v_card.code);
    update public.store_gift_cards set used_count=used_count+1 where code=v_card.code;
    return jsonb_build_object('rewardType','coins','amount',v_card.amount,'balance',v_balance,'code',v_card.code);
  elsif v_card.reward_type='subscription' then
    if coalesce(v_card.plan_name,'')='' or coalesce(v_card.volume_bytes,0)<=0 or coalesce(v_card.duration_days,0)<=0 then
      raise exception 'Gift card plan reward is not configured';
    end if;
    insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,starts_at,expires_at,quota_day,free_quota_blocked,activation_source,updated_at)
    values(p_user_id,v_card.plan_name,v_card.volume_bytes,0,now(),now()+make_interval(days=>v_card.duration_days),v_today,false,'gift_card',now())
    on conflict(user_id) do update set plan_name=excluded.plan_name,volume_bytes=excluded.volume_bytes,
      used_bytes=0,starts_at=excluded.starts_at,expires_at=excluded.expires_at,quota_day=excluded.quota_day,
      free_quota_blocked=false,activation_source='gift_card',updated_at=now();
    update public.store_gift_cards set used_count=used_count+1 where code=v_card.code;
    return jsonb_build_object('rewardType','subscription','name',v_card.plan_name,'volume',v_card.volume_bytes,
      'days',v_card.duration_days,'expiresAt',now()+make_interval(days=>v_card.duration_days),'code',v_card.code);
  end if;
  raise exception 'Unsupported gift card reward type';
end;
$function$;

-- A currently active entitlement with more bytes than a store plan cannot be downgraded.
create or replace function public.voidcore_create_cart_orders(
  p_user_id uuid,p_items jsonb,p_full_name text,p_email text,p_receipt_path text,p_discount_toman bigint default 0
) returns jsonb language plpgsql set search_path to 'public','pg_temp'
as $function$
declare
  v_item jsonb; v_product public.store_products%rowtype;
  v_lines jsonb:='[]'::jsonb; v_orders jsonb:='[]'::jsonb;
  v_price bigint; v_total bigint:=0; v_discount bigint:=0; v_discount_left bigint:=0;
  v_item_discount bigint:=0; v_final bigint; v_months integer;
  v_count integer:=0; v_index integer:=0; v_ent public.user_entitlements%rowtype;
  v_current_volume bigint:=0; v_order public.store_orders%rowtype;
begin
  if current_setting('request.jwt.claim.role',true) is distinct from 'service_role' then raise exception 'not authorized'; end if;
  if p_user_id is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20
    or length(trim(coalesce(p_full_name,'')))<2
    or p_email is null or p_email !~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    or p_receipt_path is null or left(p_receipt_path,length(p_user_id::text)+1)<>p_user_id::text||'/'
    or length(p_receipt_path)>500 then raise exception 'INVALID_CART_DETAILS'; end if;
  v_ent:=public.voidcore_get_entitlement(p_user_id);
  if v_ent.plan_name<>'Free' and v_ent.expires_at is not null and v_ent.expires_at>now() then
    v_current_volume:=coalesce(v_ent.volume_bytes,0);
  end if;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_count:=v_count+1; v_months:=coalesce((v_item->>'months')::integer,0);
    select * into v_product from public.store_products
      where id=coalesce(v_item->>'productId','') and enabled=true for share;
    if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;
    if v_product.type='coin' then
      if v_months<>0 then raise exception 'INVALID_PRODUCT_PERIOD'; end if;
      v_price:=coalesce(v_product.price_toman,0);
    elsif v_product.type='subscription' then
      if v_months not in (1,3,6,12) then raise exception 'INVALID_PRODUCT_PERIOD'; end if;
      v_price:=coalesce((v_product.prices->>v_months::text)::bigint,0);
      if v_current_volume>coalesce(v_product.volume_bytes,0) then raise exception 'ACTIVE_PLAN_DOWNGRADE_NOT_ALLOWED'; end if;
    else raise exception 'INVALID_PRODUCT_TYPE'; end if;
    if v_price<=0 then raise exception 'PRODUCT_PRICE_NOT_CONFIGURED'; end if;
    v_total:=v_total+v_price;
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object('id',v_product.id,'name',v_product.name,'type',v_product.type,'months',v_months,'price',v_price));
  end loop;
  v_discount:=greatest(0,least(v_total,coalesce(p_discount_toman,0))); v_discount_left:=v_discount;
  for v_item in select value from jsonb_array_elements(v_lines) with ordinality as x(value,ord) order by ord loop
    v_index:=v_index+1; v_price:=(v_item->>'price')::bigint;
    if v_index=v_count then v_item_discount:=least(v_price,v_discount_left);
    else v_item_discount:=least(v_price,round(v_discount::numeric*v_price/v_total)::bigint,v_discount_left); end if;
    v_discount_left:=v_discount_left-v_item_discount; v_final:=v_price-v_item_discount;
    insert into public.store_orders(user_id,product_id,product_name,product_type,quantity,months,full_name,email,payment_method,receipt_path,original_price_toman,discount_toman,final_price_toman,status,payment_status)
    values(p_user_id,v_item->>'id',v_item->>'name',v_item->>'type',1,(v_item->>'months')::integer,trim(p_full_name),lower(trim(p_email)),'card_to_card',p_receipt_path,v_price,v_item_discount,v_final,'Pending payment','Awaiting payment')
    returning * into v_order;
    insert into public.store_payments(order_id,user_id,amount_toman,method,status)
      values(v_order.id,p_user_id,v_final,'card_to_card','Awaiting payment');
    v_orders:=v_orders||jsonb_build_array(to_jsonb(v_order));
  end loop;
  return jsonb_build_object('orders',v_orders,'total_toman',v_total-v_discount,'discount_toman',v_discount);
end;
$function$;
revoke all on function public.voidcore_create_cart_orders(uuid,jsonb,text,text,text,bigint) from public,anon,authenticated;
grant execute on function public.voidcore_create_cart_orders(uuid,jsonb,text,text,text,bigint) to service_role;
