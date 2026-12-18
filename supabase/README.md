# VOIDCORE Supabase backend

This directory contains the database migration and Edge Function required by VOIDCORE's
independent user-account system.

## 1. Create a Supabase project

Create a project in the Supabase dashboard. Keep the project URL and publishable/anon key
available for the Flutter app configuration. Never put the service-role key in the app.

## 2. Apply the database migration

Run the SQL in `migrations/202611240001_voidcore_profiles.sql` in the Supabase SQL Editor,
or apply it with the Supabase CLI.

The migration creates:
- `public.profiles` linked to Supabase Auth users
- unique case-insensitive usernames
- row-level security so users can only modify their own profile
- a `profile-avatars` storage bucket with per-user upload permissions

## 3. Configure email verification

In Authentication → Providers → Email, enable email/password sign-in and email confirmation.
Configure the SMTP provider and add `voidcore://auth-callback` to the Redirect URLs allow-list in Authentication → URL Configuration. The Flutter Android app registers this URI scheme and completes the Supabase `token_hash` verification inside the app; do not use `http://localhost:3000` as the redirect target.
The app must not treat a newly registered account as verified until Supabase reports
`email_confirmed_at`.

## 4. Deploy the Cloudflare token verifier

Deploy `functions/validate-cloudflare-token/index.ts` as the
`validate-cloudflare-token` Supabase Edge Function. Keep JWT verification enabled.
The function validates the signed-in user's session and checks the supplied Cloudflare token
against Cloudflare's API. It does not store or log the token.

The Flutter app can then keep the token in Android Keystore via flutter_secure_storage for
the existing on-device Cloudflare operations. Do not store it in profiles or expose it in logs.

## 5. Flutter configuration

Configure the Supabase project URL and publishable/anon key through build-time configuration.
Only the publishable/anon key belongs in the client; never use the service-role key.


## 6. VOIDCORE administrator dashboard

Apply `migrations/202611240003_voidcore_admin.sql` in the Supabase SQL Editor. After the
owner has created and verified the account whose username is `voidemissaryx`, promote that
specific profile by running:

```sql
update public.profiles
set role = 'admin'
where lower(username) = 'voidemissaryx';
```

Deploy the protected Edge Function:

```sh
supabase functions deploy admin-users
```

Keep JWT verification enabled. The function uses the server-side
`SUPABASE_SERVICE_ROLE_KEY` environment variable and checks `profiles.role = 'admin'`
for every request. Never add the service-role key to Flutter or GitHub build variables.
The admin dashboard lists accounts vertically and supports disable/enable, edit username/email/
password, and permanent deletion. Admin accounts are protected from these actions.


## 7. Remote VPN service controls

Apply `migrations/202612010001_vpn_service_config.sql` in the Supabase SQL Editor.
Deploy the protected Edge Function with JWT verification enabled:

```sh
supabase functions deploy admin-services
```

The function reads the central `vpn_service_config` row for signed-in users and allows
only the immutable owner account or a profile with `role = 'admin'` to update it.
Keep the Supabase service-role/secret key server-side only.

The Admin Dashboard contains Services and Accounts tabs. Services saves the enabled,
maintenance, and user-notice settings to Supabase. These settings are the remote policy
source; they do not by themselves terminate an already-running VPN tunnel. Enforcing the
policy on every client connection and on the VPN server is a separate integration step.


## 8. Shared Android and Windows VPN presence

Apply `migrations/202612180001_cross_platform_vpn_presence.sql` after the existing VPN presence migration. Then deploy the updated `admin-users` Edge Function:

```sh
supabase db push
supabase functions deploy admin-users
```

The Windows desktop client signs in through the same Supabase Auth project and calls this same Edge Function. Each installation sends a unique device ID and platform with a 30-second heartbeat. The server counts distinct account IDs with a fresh session across Android and Windows; multiple active devices on one account count as one connected user. Disconnecting one device removes only that device's session. Heartbeats older than 90 seconds expire from the online count.

The Windows release workflow reads the same repository Actions variables as Android: `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. The publishable key is public client configuration; never put the service-role/secret key in the Windows package.
