create table if not exists public.user_subscription_queue (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  plan_name text not null,
  volume_bytes bigint not null check (volume_bytes > 0),
  priority_volume_bytes bigint not null check (priority_volume_bytes > 0),
  duration interval not null check (duration > interval '0'),
  activation_source text not null default 'purchase',
  source_order_id uuid references public.store_orders(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists user_subscription_queue_priority_idx on public.user_subscription_queue(user_id,priority_volume_bytes desc,created_at asc);
alter table public.user_subscription_queue enable row level security;
revoke all on public.user_subscription_queue from public,anon,authenticated;
grant select,insert,update,delete on public.user_subscription_queue to service_role;

CREATE OR REPLACE FUNCTION public.voidcore_activate_next_subscription(p_user_id uuid)
 RETURNS user_entitlements
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_ent public.user_entitlements%rowtype;
  v_next public.user_subscription_queue%rowtype;
  v_today date := (now() at time zone 'Asia/Tehran')::date;
begin
  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,quota_day,free_quota_blocked,activation_source)
  values(p_user_id,'Free',524288000,0,v_today,true,'free')
  on conflict(user_id) do nothing;

  select * into v_ent from public.user_entitlements where user_id=p_user_id for update;

  select * into v_next
  from public.user_subscription_queue
  where user_id=p_user_id
  order by priority_volume_bytes desc, created_at asc, id asc
  for update skip locked
  limit 1;

  if not found then
    return v_ent;
  end if;

  delete from public.user_subscription_queue where id=v_next.id;

  update public.user_entitlements
  set plan_name=v_next.plan_name,
      volume_bytes=v_next.volume_bytes,
      used_bytes=0,
      starts_at=now(),
      expires_at=now()+v_next.duration,
      quota_day=v_today,
      free_quota_blocked=false,
      activation_source=v_next.activation_source,
      updated_at=now()
  where user_id=p_user_id
  returning * into v_ent;

  return v_ent;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_cancel_gift_card_plan(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_ent public.user_entitlements%rowtype;
  v_today date := (now() at time zone 'Asia/Tehran')::date;
begin
  if auth.uid() is distinct from p_user_id then raise exception 'not authorized'; end if;

  update public.user_entitlements
  set plan_name='Free',volume_bytes=524288000,used_bytes=0,starts_at=null,expires_at=null,
      quota_day=v_today,free_quota_blocked=false,activation_source='free',updated_at=now()
  where user_id=p_user_id and activation_source='gift_card' and plan_name<>'Free'
    and (expires_at is null or expires_at>now());

  if not found then raise exception 'No active gift-card subscription can be cancelled'; end if;

  v_ent := public.voidcore_activate_next_subscription(p_user_id);

  return jsonb_build_object('success',true,'entitlement',to_jsonb(v_ent));
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_create_cart_orders(p_user_id uuid, p_items jsonb, p_full_name text, p_email text, p_receipt_path text, p_discount_toman bigint DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_item jsonb;
  v_product public.store_products%rowtype;
  v_lines jsonb := '[]'::jsonb;
  v_orders jsonb := '[]'::jsonb;
  v_unit_price bigint;
  v_price bigint;
  v_total bigint := 0;
  v_discount bigint := 0;
  v_discount_left bigint := 0;
  v_item_discount bigint := 0;
  v_final bigint;
  v_months integer;
  v_quantity integer;
  v_count integer := 0;
  v_index integer := 0;
  v_order public.store_orders%rowtype;
begin
  if coalesce(nullif(current_setting('request.jwt.claim.role',true),''),
              nullif(current_setting('role',true),'')) is distinct from 'service_role' then
    raise exception 'not authorized';
  end if;
  if p_user_id is null or jsonb_typeof(p_items)<>'array'
    or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20
    or length(trim(coalesce(p_full_name,'')))<2
    or p_email is null or p_email !~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    or p_receipt_path is null
    or left(p_receipt_path,length(p_user_id::text)+1)<>p_user_id::text||'/'
    or length(p_receipt_path)>500 then
    raise exception 'INVALID_CART_DETAILS';
  end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_count:=v_count+1;
    v_months:=coalesce((v_item->>'months')::integer,0);
    v_quantity:=coalesce((v_item->>'quantity')::integer,1);
    if v_quantity<1 or v_quantity>99 then raise exception 'INVALID_CART_QUANTITY'; end if;

    select * into v_product from public.store_products
    where id=coalesce(v_item->>'productId','') and enabled=true for share;
    if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;

    if v_product.type='coin' then
      if v_months<>0 then raise exception 'INVALID_PRODUCT_PERIOD'; end if;
      v_unit_price:=coalesce(v_product.price_toman,0);
    elsif v_product.type='subscription' then
      if v_months not in (1,3,6,12) or v_quantity<>1 then
        raise exception 'INVALID_PRODUCT_PERIOD_OR_QUANTITY';
      end if;
      v_unit_price:=coalesce((v_product.prices->>v_months::text)::bigint,0);
    else
      raise exception 'INVALID_PRODUCT_TYPE';
    end if;
    if v_unit_price<=0 then raise exception 'PRODUCT_PRICE_NOT_CONFIGURED'; end if;
    v_price:=v_unit_price*v_quantity;
    v_total:=v_total+v_price;
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
      'id',v_product.id,'name',v_product.name,'type',v_product.type,
      'months',v_months,'quantity',v_quantity,'price',v_price
    ));
  end loop;

  v_discount:=greatest(0,least(v_total,coalesce(p_discount_toman,0)));
  v_discount_left:=v_discount;
  for v_item in
    select value from jsonb_array_elements(v_lines) with ordinality as x(value,ord) order by ord
  loop
    v_index:=v_index+1;
    v_price:=(v_item->>'price')::bigint;
    v_quantity:=(v_item->>'quantity')::integer;
    if v_index=v_count then
      v_item_discount:=least(v_price,v_discount_left);
    else
      v_item_discount:=least(v_price,round(v_discount::numeric*v_price/v_total)::bigint,v_discount_left);
    end if;
    v_discount_left:=v_discount_left-v_item_discount;
    v_final:=v_price-v_item_discount;

    insert into public.store_orders(
      user_id,product_id,product_name,product_type,quantity,months,full_name,email,
      payment_method,receipt_path,original_price_toman,discount_toman,final_price_toman,status,payment_status
    ) values (
      p_user_id,v_item->>'id',v_item->>'name',v_item->>'type',v_quantity,
      (v_item->>'months')::integer,trim(p_full_name),lower(trim(p_email)),
      'card_to_card',p_receipt_path,v_price,v_item_discount,v_final,'Pending payment','Awaiting payment'
    ) returning * into v_order;

    insert into public.store_payments(order_id,user_id,amount_toman,method,status)
    values(v_order.id,p_user_id,v_final,'card_to_card','Awaiting payment');
    v_orders:=v_orders||jsonb_build_array(to_jsonb(v_order));
  end loop;

  return jsonb_build_object('orders',v_orders,'total_toman',v_total-v_discount,'discount_toman',v_discount);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_enqueue_subscription(p_user_id uuid, p_plan_name text, p_volume_bytes bigint, p_duration interval, p_activation_source text DEFAULT 'purchase'::text, p_source_order_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_ent public.user_entitlements%rowtype;
  v_queue_id uuid;
  v_remaining_volume bigint;
  v_remaining_duration interval;
  v_today date := (now() at time zone 'Asia/Tehran')::date;
  v_queued boolean;
begin
  if p_user_id is null or coalesce(trim(p_plan_name),'')='' or
     coalesce(p_volume_bytes,0)<=0 or p_duration is null or p_duration<=interval '0' then
    raise exception 'INVALID_SUBSCRIPTION_QUEUE_ITEM';
  end if;

  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,quota_day,free_quota_blocked,activation_source)
  values(p_user_id,'Free',524288000,0,v_today,true,'free')
  on conflict(user_id) do nothing;

  select * into v_ent from public.user_entitlements where user_id=p_user_id for update;

  if v_ent.plan_name <> 'Free'
     and v_ent.expires_at is not null
     and v_ent.expires_at > now()
     and coalesce(v_ent.used_bytes,0) < coalesce(v_ent.volume_bytes,0) then
    if p_volume_bytes > coalesce(v_ent.volume_bytes,0) then
      v_remaining_volume := greatest(coalesce(v_ent.volume_bytes,0)-coalesce(v_ent.used_bytes,0),0);
      v_remaining_duration := v_ent.expires_at-now();
      if v_remaining_volume > 0 and v_remaining_duration > interval '0' then
        insert into public.user_subscription_queue(
          user_id,plan_name,volume_bytes,priority_volume_bytes,duration,activation_source,source_order_id
        ) values (
          p_user_id,v_ent.plan_name,v_remaining_volume,coalesce(v_ent.volume_bytes,0),
          v_remaining_duration,v_ent.activation_source,null
        );
      end if;
      update public.user_entitlements
      set plan_name='Free',volume_bytes=524288000,used_bytes=0,starts_at=null,expires_at=null,
          quota_day=v_today,free_quota_blocked=true,activation_source='free',updated_at=now()
      where user_id=p_user_id;
    end if;
  else
    update public.user_entitlements
    set plan_name='Free',volume_bytes=524288000,used_bytes=0,starts_at=null,expires_at=null,
        quota_day=v_today,free_quota_blocked=true,activation_source='free',updated_at=now()
    where user_id=p_user_id;
  end if;

  insert into public.user_subscription_queue(
    user_id,plan_name,volume_bytes,priority_volume_bytes,duration,activation_source,source_order_id
  ) values (
    p_user_id,trim(p_plan_name),p_volume_bytes,p_volume_bytes,p_duration,
    coalesce(nullif(p_activation_source,''),'purchase'),p_source_order_id
  ) returning id into v_queue_id;

  select * into v_ent from public.user_entitlements where user_id=p_user_id for update;
  if v_ent.plan_name='Free' then
    perform public.voidcore_activate_next_subscription(p_user_id);
  end if;

  select exists(select 1 from public.user_subscription_queue where id=v_queue_id) into v_queued;
  return v_queued;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_get_entitlement(p_user_id uuid)
 RETURNS user_entitlements
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  e public.user_entitlements%rowtype;
  iran_today date := (now() at time zone 'Asia/Tehran')::date;
  caller_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(current_setting('role', true), '')
  );
  has_queued boolean;
begin
  if caller_role is distinct from 'service_role' and auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;

  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,quota_day,free_quota_blocked,activation_source)
  values(p_user_id,'Free',524288000,0,iran_today,false,'free')
  on conflict(user_id) do nothing;

  select * into e from public.user_entitlements where user_id=p_user_id for update;

  if e.plan_name <> 'Free' and (
       (e.expires_at is not null and e.expires_at <= now())
       or (e.expires_at is null)
       or (e.volume_bytes > 0 and e.used_bytes >= e.volume_bytes)
     ) then
    update public.user_entitlements
      set plan_name='Free', volume_bytes=524288000, used_bytes=0,
          starts_at=null, expires_at=null, quota_day=iran_today,
          free_quota_blocked=true, activation_source='free', updated_at=now()
      where user_id=p_user_id returning * into e;
    e := public.voidcore_activate_next_subscription(p_user_id);
  elsif e.plan_name = 'Free' then
    select exists(select 1 from public.user_subscription_queue where user_id=p_user_id) into has_queued;
    if has_queued then
      e := public.voidcore_activate_next_subscription(p_user_id);
    elsif e.quota_day is null or e.quota_day < iran_today then
      update public.user_entitlements
        set used_bytes=0, volume_bytes=524288000, quota_day=iran_today,
            free_quota_blocked=false, activation_source='free', updated_at=now()
        where user_id=p_user_id returning * into e;
    end if;
  end if;

  return e;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_purchase_cart_vcoin(p_user_id uuid, p_items jsonb, p_full_name text, p_email text, p_discount_toman bigint DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_item jsonb;
  v_product public.store_products%rowtype;
  v_lines jsonb := '[]'::jsonb;
  v_orders jsonb := '[]'::jsonb;
  v_order public.store_orders%rowtype;
  v_total bigint:=0;
  v_discount bigint:=0;
  v_discount_left bigint:=0;
  v_item_discount bigint:=0;
  v_price bigint;
  v_final bigint;
  v_months integer;
  v_count integer:=0;
  v_index integer:=0;
  v_charge bigint;
  v_balance bigint;
  v_wallet_after bigint;
  v_first_order_id uuid;
  v_queued boolean;
  caller_role text:=coalesce(
    nullif(current_setting('request.jwt.claim.role',true),''),
    nullif(current_setting('role',true),'')
  );
begin
  if caller_role is distinct from 'service_role' and auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;
  if p_user_id is null or jsonb_typeof(p_items)<>'array'
    or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20
    or length(trim(coalesce(p_full_name,'')))<2
    or p_email is null or p_email !~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then
    raise exception 'INVALID_CART_DETAILS';
  end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_count:=v_count+1;
    v_months:=coalesce((v_item->>'months')::integer,0);
    if coalesce((v_item->>'quantity')::integer,1)<>1 or v_months not in (1,3,6,12) then
      raise exception 'VCoin cart supports one unit per subscription';
    end if;
    select * into v_product from public.store_products
    where id=coalesce(v_item->>'productId','') and enabled=true and type='subscription' for share;
    if not found then raise exception 'VCoin cart only supports enabled subscriptions'; end if;
    v_price:=coalesce((v_product.prices->>v_months::text)::bigint,0);
    if v_price<=0 then raise exception 'PRODUCT_PRICE_NOT_CONFIGURED'; end if;
    v_total:=v_total+v_price;
    v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
      'id',v_product.id,'name',v_product.name,'volume_bytes',coalesce(v_product.volume_bytes,0),
      'months',v_months,'price',v_price
    ));
  end loop;

  v_discount:=greatest(0,least(v_total,coalesce(p_discount_toman,0)));
  v_charge:=ceil((v_total-v_discount)::numeric/1000)::bigint;
  insert into public.vcoin_wallets(user_id,balance) values(p_user_id,0)
  on conflict(user_id) do nothing;
  select balance into v_balance from public.vcoin_wallets where user_id=p_user_id for update;
  if v_balance<v_charge then raise exception 'INSUFFICIENT_VCOINS'; end if;
  update public.vcoin_wallets set balance=balance-v_charge,updated_at=now()
  where user_id=p_user_id returning balance into v_wallet_after;

  v_discount_left:=v_discount;
  for v_item in
    select value from jsonb_array_elements(v_lines) with ordinality as x(value,ord) order by ord
  loop
    v_index:=v_index+1;
    v_price:=(v_item->>'price')::bigint;
    if v_index=v_count then
      v_item_discount:=least(v_price,v_discount_left);
    else
      v_item_discount:=least(v_price,round(v_discount::numeric*v_price/v_total)::bigint,v_discount_left);
    end if;
    v_discount_left:=v_discount_left-v_item_discount;
    v_final:=v_price-v_item_discount;

    insert into public.store_orders(
      user_id,product_id,product_name,product_type,quantity,months,full_name,email,
      payment_method,original_price_toman,discount_toman,final_price_toman,status,payment_status
    ) values (
      p_user_id,v_item->>'id',v_item->>'name','subscription',1,(v_item->>'months')::integer,
      trim(p_full_name),lower(trim(p_email)),'buy_with_vcoin',v_price,v_item_discount,v_final,'Completed','Paid'
    ) returning * into v_order;

    if v_first_order_id is null then v_first_order_id:=v_order.id; end if;
    insert into public.store_payments(order_id,user_id,amount_toman,method,status)
    values(v_order.id,p_user_id,v_final,'buy_with_vcoin','Paid');

    v_queued:=public.voidcore_enqueue_subscription(
      p_user_id,v_item->>'name',(v_item->>'volume_bytes')::bigint,
      make_interval(months=>(v_item->>'months')::integer),'purchase',v_order.id
    );
    v_orders:=v_orders||jsonb_build_array(jsonb_build_object(
      'order',to_jsonb(v_order),'subscription_queued',v_queued
    ));
  end loop;

  if v_charge>0 then
    insert into public.vcoin_ledger(user_id,amount,reason,reference_id)
    values(p_user_id,-v_charge,'subscription_cart_purchase',v_first_order_id);
  end if;

  return jsonb_build_object(
    'orders',v_orders,'wallet_balance',v_wallet_after,'vcoins_charged',v_charge,
    'total_toman',v_total-v_discount,'discount_toman',v_discount
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_purchase_subscription_vcoin(p_user_id uuid, p_product_id text, p_months integer, p_full_name text, p_email text, p_discount_toman bigint DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_product public.store_products%rowtype;
  v_price bigint;
  v_discount bigint;
  v_final_toman bigint;
  v_charge bigint;
  v_balance bigint;
  v_wallet_after bigint;
  v_order public.store_orders%rowtype;
  v_queued boolean;
  caller_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role',true),''),
    nullif(current_setting('role',true),'')
  );
begin
  if caller_role is distinct from 'service_role' and auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;
  if p_user_id is null or p_full_name is null or length(trim(p_full_name))<2
    or p_email is null or p_email !~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
    or p_months not in (1,3,6,12) then raise exception 'INVALID_ORDER_DETAILS'; end if;

  select * into v_product from public.store_products
  where id=p_product_id and enabled=true and type='subscription' for share;
  if not found then raise exception 'VCoin can only purchase an enabled subscription'; end if;

  v_price:=coalesce((v_product.prices->>p_months::text)::bigint,0);
  if v_price<=0 then raise exception 'PRODUCT_PRICE_NOT_CONFIGURED'; end if;
  v_discount:=greatest(0,least(v_price,coalesce(p_discount_toman,0)));
  v_final_toman:=v_price-v_discount;
  v_charge:=ceil(v_final_toman::numeric/1000)::bigint;

  insert into public.vcoin_wallets(user_id,balance) values(p_user_id,0)
  on conflict(user_id) do nothing;
  select balance into v_balance from public.vcoin_wallets where user_id=p_user_id for update;
  if v_balance<v_charge then raise exception 'INSUFFICIENT_VCOINS'; end if;
  update public.vcoin_wallets set balance=balance-v_charge,updated_at=now()
  where user_id=p_user_id returning balance into v_wallet_after;

  insert into public.store_orders(
    user_id,product_id,product_name,product_type,quantity,months,full_name,email,
    payment_method,original_price_toman,discount_toman,final_price_toman,status,payment_status
  ) values (
    p_user_id,v_product.id,v_product.name,'subscription',1,p_months,trim(p_full_name),
    lower(trim(p_email)),'buy_with_vcoin',v_price,v_discount,v_final_toman,'Completed','Paid'
  ) returning * into v_order;

  insert into public.store_payments(order_id,user_id,amount_toman,method,status)
  values(v_order.id,p_user_id,v_final_toman,'buy_with_vcoin','Paid');
  insert into public.vcoin_ledger(user_id,amount,reason,reference_id)
  values(p_user_id,-v_charge,'subscription_purchase',v_order.id);

  v_queued:=public.voidcore_enqueue_subscription(
    p_user_id,v_product.name,coalesce(v_product.volume_bytes,0),
    make_interval(months=>p_months),'purchase',v_order.id
  );

  return jsonb_build_object(
    'order',to_jsonb(v_order),'wallet_balance',v_wallet_after,
    'vcoins_charged',v_charge,'subscription_queued',v_queued
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_redeem_gift_card(p_user_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_card public.store_gift_cards%rowtype;
  v_balance bigint;
  v_volume bigint;
  v_rows integer;
  v_queued boolean;
begin
  if auth.uid() is distinct from p_user_id then raise exception 'not authorized'; end if;
  if p_code is null or length(trim(p_code))<3 or length(trim(p_code))>64 then
    raise exception 'Invalid gift card code';
  end if;

  select * into v_card
  from public.store_gift_cards
  where code=upper(regexp_replace(trim(p_code),'\s+','','g'))
  for update;
  if not found or not v_card.enabled then raise exception 'Gift card is invalid or unavailable'; end if;
  if v_card.expires_at is not null and v_card.expires_at<=now() then raise exception 'Gift card has expired'; end if;
  if v_card.max_uses>0 and v_card.used_count>=v_card.max_uses then raise exception 'Gift card has reached its redemption limit'; end if;

  insert into public.store_gift_card_redemptions(code,user_id)
  values(v_card.code,p_user_id) on conflict(code,user_id) do nothing;
  get diagnostics v_rows=row_count;
  if v_rows=0 then raise exception 'This gift card has already been redeemed by this account'; end if;

  if v_card.reward_type='coins' then
    if coalesce(v_card.amount,0)<=0 then raise exception 'Gift card reward is not configured'; end if;
    insert into public.vcoin_wallets(user_id,balance) values(p_user_id,0)
    on conflict(user_id) do nothing;
    select balance into v_balance from public.vcoin_wallets where user_id=p_user_id for update;
    update public.vcoin_wallets set balance=balance+v_card.amount,updated_at=now()
    where user_id=p_user_id returning balance into v_balance;
    insert into public.vcoin_ledger(user_id,amount,reason)
    values(p_user_id,v_card.amount,'gift_card_redemption: '||v_card.code);
    update public.store_gift_cards set used_count=used_count+1 where code=v_card.code;
    return jsonb_build_object('rewardType','coins','amount',v_card.amount,'balance',v_balance,'code',v_card.code);
  elsif v_card.reward_type='subscription' then
    v_volume:=coalesce(v_card.volume_bytes,0);
    if coalesce(v_card.plan_name,'')='' or v_volume<=0 or coalesce(v_card.duration_days,0)<=0 then
      raise exception 'Gift card plan reward is not configured';
    end if;
    v_queued := public.voidcore_enqueue_subscription(
      p_user_id,v_card.plan_name,v_volume,make_interval(days=>v_card.duration_days),'gift_card',null
    );
    update public.store_gift_cards set used_count=used_count+1 where code=v_card.code;
    return jsonb_build_object(
      'rewardType','subscription','name',v_card.plan_name,'volume',v_card.volume_bytes,
      'days',v_card.duration_days,'queued',v_queued,'code',v_card.code
    );
  end if;
  raise exception 'Unsupported gift card reward type';
end;
$function$
;

CREATE OR REPLACE FUNCTION public.voidcore_review_card_payment(p_order_id uuid, p_decision text, p_admin_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.store_orders%rowtype;
  v_product public.store_products%rowtype;
  v_wallet_after bigint;
  v_coins bigint;
  v_queued boolean := false;
begin
  if p_decision not in ('approve','reject') or p_admin_id is null then
    raise exception 'INVALID_REVIEW_REQUEST';
  end if;

  select * into v_order from public.store_orders where id=p_order_id for update;
  if not found then raise exception 'ORDER_NOT_FOUND'; end if;
  if v_order.payment_method <> 'card_to_card' then raise exception 'NOT_CARD_TO_CARD'; end if;
  if v_order.payment_status <> 'Awaiting payment' then raise exception 'PAYMENT_ALREADY_REVIEWED'; end if;

  if p_decision='reject' then
    update public.store_orders
    set status='Payment rejected',payment_status='Rejected',
        payment_reviewed_at=now(),payment_reviewed_by=p_admin_id
    where id=p_order_id;
    update public.store_payments
    set status='Rejected',reviewed_at=now(),reviewed_by=p_admin_id
    where order_id=p_order_id and method='card_to_card';
    return jsonb_build_object('decision','reject','order_id',p_order_id,'status','Rejected');
  end if;

  if v_order.product_type='subscription' then
    select * into v_product from public.store_products
    where id=v_order.product_id and type='subscription';
    if not found or v_order.months not in (1,3,6,12) then
      raise exception 'SUBSCRIPTION_PRODUCT_UNAVAILABLE';
    end if;
    v_queued := public.voidcore_enqueue_subscription(
      v_order.user_id,v_product.name,coalesce(v_product.volume_bytes,0),
      make_interval(months=>v_order.months),'purchase',p_order_id
    );
  elsif v_order.product_type='coin' then
    select * into v_product from public.store_products
    where id=v_order.product_id and type='coin';
    if not found then raise exception 'COIN_PRODUCT_UNAVAILABLE'; end if;
    v_coins := (coalesce(v_product.amount,0)+coalesce(v_product.bonus,0))
      * greatest(coalesce(v_order.quantity,1),1);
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

  update public.store_orders
  set status='Completed',payment_status='Paid',
      payment_reviewed_at=now(),payment_reviewed_by=p_admin_id
  where id=p_order_id;
  update public.store_payments
  set status='Paid',reviewed_at=now(),reviewed_by=p_admin_id
  where order_id=p_order_id and method='card_to_card';

  return jsonb_build_object(
    'decision','approve','order_id',p_order_id,'status','Paid',
    'wallet_balance',v_wallet_after,'vcoins_credited',v_coins,'subscription_queued',v_queued
  );
end;
$function$
;

revoke all on function public.voidcore_activate_next_subscription(uuid) from public,anon,authenticated;
revoke all on function public.voidcore_enqueue_subscription(uuid,text,bigint,interval,text,uuid) from public,anon,authenticated;
grant execute on function public.voidcore_activate_next_subscription(uuid) to service_role;
grant execute on function public.voidcore_enqueue_subscription(uuid,text,bigint,interval,text,uuid) to service_role;
revoke all on function public.voidcore_purchase_cart_vcoin(uuid,jsonb,text,text,bigint) from public,anon,authenticated;
grant execute on function public.voidcore_purchase_cart_vcoin(uuid,jsonb,text,text,bigint) to service_role;