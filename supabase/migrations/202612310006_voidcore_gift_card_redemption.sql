create or replace function public.voidcore_redeem_gift_card(
  p_user_id uuid,
  p_code text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_card public.store_gift_cards%rowtype;
  v_balance bigint;
  v_volume bigint;
  v_today date := (now() at time zone 'Asia/Tehran')::date;
  v_rows integer;
begin
  if auth.uid() is distinct from p_user_id then
    raise exception 'not authorized';
  end if;

  if p_code is null or length(trim(p_code)) < 3 or length(trim(p_code)) > 64 then
    raise exception 'Invalid gift card code';
  end if;

  select * into v_card
  from public.store_gift_cards
  where code = upper(regexp_replace(trim(p_code), '\s+', '', 'g'))
  for update;

  if not found or not v_card.enabled then
    raise exception 'Gift card is invalid or unavailable';
  end if;
  if v_card.expires_at is not null and v_card.expires_at <= now() then
    raise exception 'Gift card has expired';
  end if;
  if v_card.max_uses > 0 and v_card.used_count >= v_card.max_uses then
    raise exception 'Gift card has reached its redemption limit';
  end if;

  insert into public.store_gift_card_redemptions(code, user_id)
  values (v_card.code, p_user_id)
  on conflict (code, user_id) do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then
    raise exception 'This gift card has already been redeemed by this account';
  end if;

  if v_card.reward_type = 'coins' then
    if coalesce(v_card.amount, 0) <= 0 then
      raise exception 'Gift card reward is not configured';
    end if;
    insert into public.vcoin_wallets(user_id, balance)
    values (p_user_id, 0)
    on conflict (user_id) do nothing;

    select balance into v_balance
    from public.vcoin_wallets
    where user_id = p_user_id
    for update;

    update public.vcoin_wallets
    set balance = balance + v_card.amount, updated_at = now()
    where user_id = p_user_id
    returning balance into v_balance;

    insert into public.vcoin_ledger(user_id, amount, reason)
    values (p_user_id, v_card.amount, 'gift_card_redemption: ' || v_card.code);

    update public.store_gift_cards
    set used_count = used_count + 1
    where code = v_card.code;

    return jsonb_build_object(
      'rewardType', 'coins',
      'amount', v_card.amount,
      'balance', v_balance,
      'code', v_card.code
    );
  elsif v_card.reward_type = 'subscription' then
    v_volume := coalesce(v_card.volume_bytes, 0);
    if coalesce(v_card.plan_name, '') = '' or v_volume <= 0 or coalesce(v_card.duration_days, 0) <= 0 then
      raise exception 'Gift card plan reward is not configured';
    end if;

    insert into public.user_entitlements(
      user_id, plan_name, volume_bytes, used_bytes, starts_at, expires_at,
      quota_day, free_quota_blocked, updated_at
    ) values (
      p_user_id, v_card.plan_name, v_volume, 0, now(),
      now() + make_interval(days => v_card.duration_days),
      v_today, false, now()
    )
    on conflict (user_id) do update set
      plan_name = excluded.plan_name,
      volume_bytes = excluded.volume_bytes,
      used_bytes = 0,
      starts_at = excluded.starts_at,
      expires_at = excluded.expires_at,
      quota_day = excluded.quota_day,
      free_quota_blocked = false,
      updated_at = now();

    update public.store_gift_cards
    set used_count = used_count + 1
    where code = v_card.code;

    return jsonb_build_object(
      'rewardType', 'subscription',
      'name', v_card.plan_name,
      'volume', v_card.volume_bytes,
      'days', v_card.duration_days,
      'expiresAt', now() + make_interval(days => v_card.duration_days),
      'code', v_card.code
    );
  end if;

  raise exception 'Unsupported gift card reward type';
end;
$$;

revoke all on function public.voidcore_redeem_gift_card(uuid, text) from public, anon;
grant execute on function public.voidcore_redeem_gift_card(uuid, text) to authenticated;