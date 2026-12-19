# VOIDCORE Windows parity and UI audit

Audit baseline: Windows WPF client on the `default` branch, compared with the Android UI and services in the same repository.

## Current Windows implementation

- Shared VOIDCORE sign-in, email verification/recovery, and online presence.
- Xray TUN and Proxy Only modes; supported share links and JSON profiles.
- V2Ray profile import, DNS resolver profiles, raw Xray routing JSON.
- Connection history, public-IP lookup/reconnect, automatic reconnect.
- Live ICMP ping, packet-loss/jitter estimates, and TUN adapter throughput.
- Cloudflare setup helpers.

## Work added in this audit

- Native WPF Admin Center entry, visible only when the authenticated session reports `full_access` or `show_admin_panel`.
- Admin Services page: enable/disable service, maintenance mode, force-update policy, and user notice.
- Admin DNS catalog: list, add, edit, and delete providers.
- Admin Accounts page: list users, online/disabled status, enable/disable, edit account details, delete accounts, set tags, and manage permissions when the current administrator has Full Access.
- Shared authenticated Edge Function request support for `admin-users`, `admin-services`, and `dns-catalog`.
- Shared purple/black WPF styling, rounded button surfaces, animated button hover/pressed states, and animated navigation hover states.

## Android parity gaps

| Android capability / setting | Windows status |
|---|---|
| Theme mode and theme color | Missing; Windows currently uses a fixed dark-purple palette. |
| Per-app proxy | Missing; Windows Proxy Only requires manual proxy configuration in each app. |
| Domain fronting and ECH | Missing. |
| TCP fragments and packet-mode tuning | Missing. |
| UDP obfuscation | Missing. |
| Clean IP and endpoint scanners | Missing. |
| MASQUE H2 TCP fragments and H3 UDP obfuscation | Missing. |
| Tor bridge management and fresh bridge retrieval | Missing. |
| DNS mode/catalog | Partial; Xray resolver profiles exist, but no full Android-equivalent DNS mode UI. |
| Structured bypass, sanction, and block routing rules | Partial; Windows currently exposes raw Xray routing JSON. |
| WARP account registration and tunnel | Partial; setup/registration helpers are not a live WARP tunnel. |
| MASQUE account registration and tunnel | Partial; no live MASQUE tunnel implementation. |
| Psiphon | Missing. |
| WireGuard | Missing. |
| Hysteria2 | Missing. |
| Chain proxy | Missing. |
| Subscription sync | Missing. |
| Certificate install and MITM controls | Missing. |
| Custom domain management | Missing. |
| Import/export all app settings | Missing. |
| Geo asset updates | Missing. |
| Android-style version/core details and update UX | Partial. |
| Admin Services, DNS, Accounts | Added in WPF; needs runtime testing against the configured Supabase Edge Functions and permission combinations. |

## Windows-specific correctness and security limitations

- The current TUN route is IPv4-focused; IPv6 bypass is possible. Do not advertise a kill switch or leak protection.
- DNS profiles change Xray's resolver, not Windows system-wide DNS.
- Proxy Only does not automatically set the Windows system proxy.
- An IP reconnect cannot guarantee a different public exit IP.
- ICMP telemetry can be unavailable on networks that block ICMP.
- A started Xray process does not prove that all application traffic is routed through it.
- The Windows runtime must bundle the matching architecture's Xray executable and Wintun library.

## UI / installer work still outstanding

- The main WPF shell and navigation now have shared hover/pressed styling, but every secondary dialog and feature window still needs a visual pass for consistent spacing, focus states, validation, loading states, empty states, and keyboard accessibility.
- The Settings window currently exposes only Proxy Only, TUN MTU, and automatic reconnect/retry controls. It needs a consolidated settings experience with clearly separated General, Appearance, Connection, DNS, and Advanced sections.
- The current release installer is still based on Inno Setup. The requested fully custom animated WPF installer/bootstrapper has not yet replaced it.
- The installer needs a real app icon for the installed executable, Start Menu shortcut, optional desktop shortcut, and uninstaller; these should be verified in both x86 and x64 packages.

## Recommended implementation order

1. Validate Admin Center end-to-end with real admin, limited-admin, and ordinary-user accounts.
2. Consolidate Windows Settings and implement Windows-appropriate equivalents only where the underlying platform supports them.
3. Complete a consistent UI pass across every window: hover, pressed, focus, disabled, loading, success/error, and transition states.
4. Replace the Inno Setup wizard with a WPF bootstrapper while retaining reliable install/upgrade/uninstall behavior and x86-then-x64 release packaging.
5. Port missing VPN engines and platform-specific tools individually, with independent traffic, routing, and leak tests before marking them supported.
