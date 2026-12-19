# VOIDCORE for Windows

The native WPF client shares the existing VOIDCORE Supabase account system and VPN presence backend with Android.

## Shared Android + Windows account and presence

- Sign in with the same VOIDCORE email/password used by Android.
- The Windows client stores refresh/access tokens encrypted with Windows DPAPI for the current Windows user.
- Each installation has its own persistent device ID and reports a heartbeat every 30 seconds while its VPN tunnel is active.
- Android and Windows use the same protected `admin-users` Edge Function. Connected-user count is the number of distinct VOIDCORE accounts with a fresh heartbeat across both platforms. If one account is connected on multiple devices, it is counted once.
- A disconnected installation removes only its own presence row. Other active devices on the same account remain online.
- Stale heartbeats expire after 90 seconds, covering app crashes and lost internet.

The Windows package needs `supabase.json` beside `VOIDCORE.exe`:

```json
{ "url": "https://YOUR-PROJECT.supabase.co", "publishableKey": "YOUR_SUPABASE_PUBLISHABLE_KEY" }
```

This contains only the public Supabase URL and publishable key, never the service-role key. Release CI writes this file from the repository Actions variables `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.

## Required Supabase deployment

Before cross-platform presence can work, apply:

`supabase/migrations/202612180001_cross_platform_vpn_presence.sql`

and deploy the updated Edge Function:

`supabase/functions/admin-users/index.ts`

The function uses the existing server-side service-role/secret key. Never put that key in either app.

## Windows VPN runtime

The Windows app runs the official Xray Core Windows x64 runtime with Xray's native TUN inbound and Wintun adapter. The Windows release workflow downloads and SHA-256 verifies the pinned upstream Xray archive.

## Current limitations

- Windows uses the existing VOIDCORE email/password account system; account registration and email-code recovery are still handled on Android/web.
- IPv4 full-tunnel routing and DNS are configured by Xray TUN. IPv6 is protected against bypass but not routed.
- DNS Changer, IP Changer, live traffic counters, latency checks, and account sync beyond shared authentication/presence remain separate implementation work.
- A running Xray process is not yet a full external-IP reachability check.


## Windows feature port status

The Windows client is a native WPF/.NET 10 application. Android Flutter/Dart code is used as the behavioral reference; it is not executed inside the Windows process.

### Implemented in the Windows client
- Shared VOIDCORE account sign-in, sign-up, email verification, sign-in code and password recovery.
- Shared online-presence heartbeat.
- Xray Core Windows x64 TUN runtime with Wintun.
- Local Xray JSON profile editing and persistence.
- Import of one VLESS, VMess, Trojan, Shadowsocks, SOCKS or HTTP share link into an Xray profile. TCP, WebSocket, gRPC, HTTP/2, HTTPUpgrade, XHTTP, mKCP, TLS and Reality parameters are mapped where supplied.
- IP Changer: fetches the actual public exit IP through HTTPS and can reconnect the active Xray tunnel, then checks whether the exit IP changed.

### Not yet ported
The following Android areas still require dedicated Windows implementations and validation: WARP account enrollment and WireGuard runtime, MASQUE, Psiphon, Tor/bridges, Chain Proxy management, Cloudflare account/Worker deployment, DNS catalog and system DNS switching, scanner, connection history, routing/per-app controls, settings/theme persistence, update flow, and administration pages.

The share-link importer is intentionally limited to one profile at a time. WireGuard and Hysteria2 share links are not yet accepted by the Windows importer. A visible UI entry must not be treated as implemented until its Windows service is connected and tested.
