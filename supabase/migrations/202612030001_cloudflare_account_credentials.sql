-- Encrypted, account-scoped Cloudflare credential storage.
-- Only the cloudflare-credential Edge Function (service role) can read/write this column.
alter table public.profiles
  add column if not exists cloudflare_token_ciphertext text;

revoke select (cloudflare_token_ciphertext) on public.profiles from anon, authenticated;
revoke insert (cloudflare_token_ciphertext) on public.profiles from anon, authenticated;
revoke update (cloudflare_token_ciphertext) on public.profiles from anon, authenticated;
