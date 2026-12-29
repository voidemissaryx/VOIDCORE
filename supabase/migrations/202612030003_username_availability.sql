-- Public, non-sensitive username availability check for the VOIDCORE signup form.
-- The unique index on lower(username) remains the final protection against signup races.
create or replace function public.is_voidcore_username_available(p_username text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    p_username is not null
    and char_length(btrim(p_username)) between 3 and 24
    and btrim(p_username) ~ '^[A-Za-z0-9_]+$'
    and not exists (
      select 1
      from public.profiles
      where lower(username) = lower(btrim(p_username))
    );
$$;

revoke all on function public.is_voidcore_username_available(text) from public;
grant execute on function public.is_voidcore_username_available(text) to anon, authenticated;
