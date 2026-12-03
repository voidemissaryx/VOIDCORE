-- Encrypted, account-scoped Cloudflare credential storage.
-- The ciphertext is accessible only through the authenticated Edge Function.
alter table public.profiles
  add column if not exists cloudflare_token_ciphertext text;

-- A table-level SELECT grant would override a column-level revoke, so replace it
-- with an explicit allowlist that excludes the encrypted credential.
revoke select on public.profiles from anon, authenticated;
grant select (id, username, avatar_path, created_at, updated_at, role, disabled_at)
  on public.profiles to authenticated;
revoke insert (cloudflare_token_ciphertext) on public.profiles from anon, authenticated;
revoke update (cloudflare_token_ciphertext) on public.profiles from anon, authenticated;
