create or replace function public.voidcore_admin_adjust_vcoins(
  p_user_id uuid,
  p_amount bigint,
  p_reason text,
  p_admin_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_balance bigint;
  v_reason text := trim(coalesce(p_reason, ''));
begin
  if p_user_id is null or p_admin_id is null then
    raise exception 'User and administrator are required';
  end if;
  if p_amount = 0 or abs(p_amount) > 1000000000 then
    raise exception 'Amount must be between 1 and 1,000,000,000 VCoins';
  end if;
  if length(v_reason) < 3 or length(v_reason) > 200 then
    raise exception 'Reason must be between 3 and 200 characters';
  end if;
  if not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'User not found';
  end if;

  insert into public.vcoin_wallets(user_id, balance)
  values (p_user_id, 0)
  on conflict (user_id) do nothing;

  select balance into v_balance
  from public.vcoin_wallets
  where user_id = p_user_id
  for update;

  if v_balance + p_amount < 0 then
    raise exception 'Insufficient VCoins: wallet balance cannot be negative';
  end if;

  update public.vcoin_wallets
  set balance = balance + p_amount, updated_at = now()
  where user_id = p_user_id
  returning balance into v_balance;

  insert into public.vcoin_ledger(user_id, amount, reason)
  values (
    p_user_id,
    p_amount,
    'admin_adjustment: ' || v_reason
  );

  insert into public.notifications(user_id, title, body, icon)
  values (
    p_user_id,
    case when p_amount > 0 then 'VCoin Added' else 'VCoin Deducted' end,
    abs(p_amount)::text || ' VCoins ' ||
      case when p_amount > 0 then 'were added to' else 'were deducted from' end ||
      ' your wallet. Reason: ' || v_reason,
    'coins'
  );

  insert into public.admin_audit_logs(admin_id, target_user_id, action, details)
  values (
    p_admin_id,
    p_user_id,
    'vcoin_wallet_adjustment',
    jsonb_build_object(
      'amount', p_amount,
      'balance_after', v_balance,
      'reason', v_reason
    )
  );

  return jsonb_build_object('balance', v_balance, 'amount', p_amount);
end;
$$;

revoke all on function public.voidcore_admin_adjust_vcoins(uuid, bigint, text, uuid) from public, anon, authenticated;
grant execute on function public.voidcore_admin_adjust_vcoins(uuid, bigint, text, uuid) to service_role;