-- VOIDCORE AI roles and permanent Free quota.
-- The first authenticated app entry initializes a one-time 72-hour access window.
-- Free users receive at most five successful/attempted requests in that window.
-- Expiry or quota exhaustion is permanent; neither app reinstall nor time passage resets it.

alter table public.profiles drop constraint if exists profiles_role_check;
update public.profiles set role = 'free' where role = 'user';
alter table public.profiles alter column role set default 'free';
alter table public.profiles add constraint profiles_role_check
  check (role in ('free', 'premium', 'admin'));

update public.profiles
set role = 'admin'
where id = '94b075d7-2d97-40d0-86d8-22a1b075d473';

create table if not exists public.voidcore_ai_usage (
  user_id uuid primary key references auth.users(id) on delete cascade,
  first_used_at timestamptz not null default now(),
  expires_at timestamptz not null,
  messages_used integer not null default 0 check (messages_used between 0 and 5),
  created_at timestamptz not null default now()
);

alter table public.voidcore_ai_usage enable row level security;
revoke all on public.voidcore_ai_usage from anon, authenticated;
grant select, update on public.profiles to service_role;
grant select, insert, update, delete on public.voidcore_ai_usage to service_role;

create or replace function public.consume_voidcore_ai_message(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare usage_row public.voidcore_ai_usage%rowtype;
begin
  insert into public.voidcore_ai_usage (user_id, first_used_at, expires_at, messages_used)
  values (p_user_id, now(), now() + interval '72 hours', 0)
  on conflict (user_id) do nothing;

  select * into usage_row
  from public.voidcore_ai_usage
  where user_id = p_user_id
  for update;

  if now() >= usage_row.expires_at then
    return jsonb_build_object(
      'allowed', false, 'reason', 'expired',
      'used', usage_row.messages_used, 'limit', 5,
      'expires_at', usage_row.expires_at
    );
  end if;

  if usage_row.messages_used >= 5 then
    return jsonb_build_object(
      'allowed', false, 'reason', 'quota_exhausted',
      'used', usage_row.messages_used, 'limit', 5,
      'expires_at', usage_row.expires_at
    );
  end if;

  update public.voidcore_ai_usage
  set messages_used = messages_used + 1
  where user_id = p_user_id
  returning * into usage_row;

  return jsonb_build_object(
    'allowed', true, 'used', usage_row.messages_used, 'limit', 5,
    'expires_at', usage_row.expires_at
  );
end;
$$;

create or replace function public.refund_voidcore_ai_message(p_user_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.voidcore_ai_usage
  set messages_used = greatest(messages_used - 1, 0)
  where user_id = p_user_id;
$$;


create or replace function public.get_voidcore_ai_status(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare usage_row public.voidcore_ai_usage%rowtype;
begin
  insert into public.voidcore_ai_usage (user_id, first_used_at, expires_at, messages_used)
  values (p_user_id, now(), now() + interval '72 hours', 0)
  on conflict (user_id) do nothing;

  select * into usage_row
  from public.voidcore_ai_usage
  where user_id = p_user_id;

  return jsonb_build_object(
    'allowed', now() < usage_row.expires_at and usage_row.messages_used < 5,
    'used', usage_row.messages_used,
    'limit', 5,
    'expires_at', usage_row.expires_at
  );
end;
$$;

revoke all on function public.get_voidcore_ai_status(uuid) from public, anon, authenticated;
grant execute on function public.get_voidcore_ai_status(uuid) to service_role;

revoke all on function public.consume_voidcore_ai_message(uuid) from public, anon, authenticated;
revoke all on function public.refund_voidcore_ai_message(uuid) from public, anon, authenticated;
grant execute on function public.consume_voidcore_ai_message(uuid) to service_role;
grant execute on function public.refund_voidcore_ai_message(uuid) to service_role;
