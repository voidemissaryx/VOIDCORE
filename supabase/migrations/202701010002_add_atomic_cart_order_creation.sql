create or replace function public.voidcore_create_cart_orders(
  p_user_id uuid,
  p_items jsonb,
  p_full_name text,
  p_email text,
  p_receipt_path text,
  p_discount_toman bigint default 0
) returns jsonb
language plpgsql
security invoker
set search_path = public, pg_temp
as $$
declare
  v_item jsonb;
  v_product public.store_products%rowtype;
  v_lines jsonb := '[]'::jsonb;
  v_orders jsonb := '[]'::jsonb;
  v_price bigint;
  v_total bigint := 0;
  v_discount bigint := 0;
  v_discount_left bigint := 0;
  v_item_discount bigint := 0;
  v_final bigint;
  v_months integer;
  v_count integer := 0;
  v_index integer := 0;
  v_ent public.user_entitlements%rowtype;
  v_current_rank integer := 0;
  v_target_rank integer := 0;
  v_order public.store_orders%rowtype;
begin
  if current_setting('request.jwt.claim.role', true) is distinct from 'service_role' then
    raise exception 'not authorized';
  end if;
  if p_user_id is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 20
     or length(trim(coalesce(p_full_name, ''))) < 2
     or p_email is null or p_email !~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or p_receipt_path is null or left(p_receipt_path, length(p_user_id::text) + 1) <> p_user_id::text || '/'
     or length(p_receipt_path) > 500 then
    raise exception 'INVALID_CART_DETAILS';
  end if;

  v_ent := public.voidcore_get_entitlement(p_user_id);
  if v_ent.plan_name <> 'Free' and v_ent.expires_at is not null and v_ent.expires_at > now() then
    v_current_rank := case lower(v_ent.plan_name) when 'pro' then 2 when 'plus' then 1 else 0 end;
  end if;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_count := v_count + 1;
    v_months := coalesce((v_item->>'months')::integer, 0);
    select * into v_product
    from public.store_products
    where id = coalesce(v_item->>'productId', '') and enabled = true
    for share;
    if not found then raise exception 'PRODUCT_UNAVAILABLE'; end if;

    if v_product.type = 'coin' then
      if v_months <> 0 then raise exception 'INVALID_PRODUCT_PERIOD'; end if;
      v_price := coalesce(v_product.price_toman, 0);
    elsif v_product.type = 'subscription' then
      if v_months not in (1,3,6,12) then raise exception 'INVALID_PRODUCT_PERIOD'; end if;
      v_price := coalesce((v_product.prices->>v_months::text)::bigint, 0);
      v_target_rank := case lower(v_product.name) when 'pro' then 2 when 'plus' then 1 else 0 end;
      if v_current_rank > v_target_rank and v_target_rank > 0 then
        raise exception 'ACTIVE_PLAN_DOWNGRADE_NOT_ALLOWED';
      end if;
    else
      raise exception 'INVALID_PRODUCT_TYPE';
    end if;
    if v_price <= 0 then raise exception 'PRODUCT_PRICE_NOT_CONFIGURED'; end if;
    v_total := v_total + v_price;
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'id', v_product.id, 'name', v_product.name, 'type', v_product.type,
      'months', v_months, 'price', v_price
    ));
  end loop;

  v_discount := greatest(0, least(v_total, coalesce(p_discount_toman, 0)));
  v_discount_left := v_discount;

  for v_item in select value from jsonb_array_elements(v_lines) with ordinality as x(value, ord) order by ord
  loop
    v_index := v_index + 1;
    v_price := (v_item->>'price')::bigint;
    if v_index = v_count then
      v_item_discount := least(v_price, v_discount_left);
    else
      v_item_discount := least(v_price, round(v_discount::numeric * v_price / v_total)::bigint, v_discount_left);
    end if;
    v_discount_left := v_discount_left - v_item_discount;
    v_final := v_price - v_item_discount;

    insert into public.store_orders(
      user_id, product_id, product_name, product_type, quantity, months,
      full_name, email, payment_method, receipt_path, original_price_toman,
      discount_toman, final_price_toman, status, payment_status
    ) values (
      p_user_id, v_item->>'id', v_item->>'name', v_item->>'type', 1,
      (v_item->>'months')::integer, trim(p_full_name), lower(trim(p_email)),
      'card_to_card', p_receipt_path, v_price, v_item_discount, v_final,
      'Pending payment', 'Awaiting payment'
    ) returning * into v_order;

    insert into public.store_payments(order_id, user_id, amount_toman, method, status)
    values (v_order.id, p_user_id, v_final, 'card_to_card', 'Awaiting payment');

    v_orders := v_orders || jsonb_build_array(to_jsonb(v_order));
  end loop;

  return jsonb_build_object('orders', v_orders, 'total_toman', v_total - v_discount, 'discount_toman', v_discount);
end;
$$;

revoke all on function public.voidcore_create_cart_orders(uuid, jsonb, text, text, text, bigint) from public, anon, authenticated;
grant execute on function public.voidcore_create_cart_orders(uuid, jsonb, text, text, text, bigint) to service_role;
