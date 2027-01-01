-- Permit trusted PostgREST service_role sessions when the legacy JWT role claim is absent.
-- current_setting('role') reflects the actual database role selected by PostgREST.
CREATE OR REPLACE FUNCTION public.voidcore_get_entitlement(p_user_id uuid)
 RETURNS user_entitlements
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  e public.user_entitlements;
  iran_today date := (now() at time zone 'Asia/Tehran')::date;
  caller_role text := coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), nullif(current_setting('role', true), ''));
begin
  if caller_role is distinct from 'service_role' and auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;

  insert into public.user_entitlements(user_id,plan_name,volume_bytes,used_bytes,quota_day,free_quota_blocked)
  values(p_user_id,'Free',524288000,0,iran_today,false)
  on conflict(user_id) do nothing;
  select * into e from public.user_entitlements where user_id=p_user_id for update;

  if e.plan_name <> 'Free' and (
       (e.expires_at is not null and e.expires_at <= now())
       or (e.volume_bytes > 0 and e.used_bytes >= e.volume_bytes)
     ) then
    update public.user_entitlements
      set plan_name='Free', volume_bytes=524288000, used_bytes=0,
          starts_at=null, expires_at=null, quota_day=iran_today,
          free_quota_blocked=true, updated_at=now()
      where user_id=p_user_id returning * into e;
  elsif e.plan_name = 'Free' and (e.quota_day is null or e.quota_day < iran_today) then
    update public.user_entitlements
      set used_bytes=0, volume_bytes=524288000, quota_day=iran_today,
          free_quota_blocked=false, updated_at=now()
      where user_id=p_user_id returning * into e;
  end if;
  return e;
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
  v_ent public.user_entitlements%rowtype;
  v_current_volume bigint := 0;
  v_order public.store_orders%rowtype;
begin
  if coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), nullif(current_setting('role', true), '')) is distinct from 'service_role' then
    raise exception 'not authorized';
  end if;

  if p_user_id is null
     or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) < 1
     or jsonb_array_length(p_items) > 20
     or length(trim(coalesce(p_full_name, ''))) < 2
     or p_email is null
     or p_email !~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or p_receipt_path is null
     or left(p_receipt_path, length(p_user_id::text) + 1) <> p_user_id::text || '/'
     or length(p_receipt_path) > 500 then
    raise exception 'INVALID_CART_DETAILS';
  end if;

  v_ent := public.voidcore_get_entitlement(p_user_id);
  if v_ent.plan_name <> 'Free'
     and v_ent.expires_at is not null
     and v_ent.expires_at > now() then
    v_current_volume := coalesce(v_ent.volume_bytes, 0);
  end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_count := v_count + 1;
    v_months := coalesce((v_item->>'months')::integer, 0);
    v_quantity := coalesce((v_item->>'quantity')::integer, 1);

    if v_quantity < 1 or v_quantity > 99 then
      raise exception 'INVALID_CART_QUANTITY';
    end if;

    select * into v_product
    from public.store_products
    where id = coalesce(v_item->>'productId', '') and enabled = true
    for share;

    if not found then
      raise exception 'PRODUCT_UNAVAILABLE';
    end if;

    if v_product.type = 'coin' then
      if v_months <> 0 then raise exception 'INVALID_PRODUCT_PERIOD'; end if;
      v_unit_price := coalesce(v_product.price_toman, 0);
    elsif v_product.type = 'subscription' then
      if v_months not in (1, 3, 6, 12) or v_quantity <> 1 then
        raise exception 'INVALID_PRODUCT_PERIOD_OR_QUANTITY';
      end if;
      v_unit_price := coalesce((v_product.prices->>v_months::text)::bigint, 0);
      if v_current_volume > coalesce(v_product.volume_bytes, 0) then
        raise exception 'ACTIVE_PLAN_DOWNGRADE_NOT_ALLOWED';
      end if;
    else
      raise exception 'INVALID_PRODUCT_TYPE';
    end if;

    if v_unit_price <= 0 then raise exception 'PRODUCT_PRICE_NOT_CONFIGURED'; end if;
    v_price := v_unit_price * v_quantity;
    v_total := v_total + v_price;
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'id', v_product.id,
      'name', v_product.name,
      'type', v_product.type,
      'months', v_months,
      'quantity', v_quantity,
      'price', v_price
    ));
  end loop;

  v_discount := greatest(0, least(v_total, coalesce(p_discount_toman, 0)));
  v_discount_left := v_discount;

  for v_item in
    select value from jsonb_array_elements(v_lines) with ordinality as x(value, ord)
    order by ord
  loop
    v_index := v_index + 1;
    v_price := (v_item->>'price')::bigint;
    v_quantity := (v_item->>'quantity')::integer;

    if v_index = v_count then
      v_item_discount := least(v_price, v_discount_left);
    else
      v_item_discount := least(
        v_price,
        round(v_discount::numeric * v_price / v_total)::bigint,
        v_discount_left
      );
    end if;

    v_discount_left := v_discount_left - v_item_discount;
    v_final := v_price - v_item_discount;

    insert into public.store_orders(
      user_id, product_id, product_name, product_type, quantity, months,
      full_name, email, payment_method, receipt_path,
      original_price_toman, discount_toman, final_price_toman,
      status, payment_status
    )
    values(
      p_user_id, v_item->>'id', v_item->>'name', v_item->>'type', v_quantity,
      (v_item->>'months')::integer, trim(p_full_name), lower(trim(p_email)),
      'card_to_card', p_receipt_path, v_price, v_item_discount, v_final,
      'Pending payment', 'Awaiting payment'
    )
    returning * into v_order;

    insert into public.store_payments(order_id, user_id, amount_toman, method, status)
    values(v_order.id, p_user_id, v_final, 'card_to_card', 'Awaiting payment');

    v_orders := v_orders || jsonb_build_array(to_jsonb(v_order));
  end loop;

  return jsonb_build_object(
    'orders', v_orders,
    'total_toman', v_total - v_discount,
    'discount_toman', v_discount
  );
end;
$function$
;
