# VOIDCORE Windows VPN backend

The Windows edition is a native WPF client that launches the official Xray Core Windows x64 runtime with a generated TUN inbound.

## Runtime layout

The release workflow places the official Xray Core Windows x64 runtime in:

`Windows/publish/Runtime/xray/`

The runtime directory must include `xray.exe` and the matching official `wintun.dll`. Keep the upstream license and data files with the runtime.

## Current Windows capabilities

- VOIDCORE account sign-in, email verification, recovery, and shared online presence (requires the configured Supabase project and matching Edge Function).
- Xray TUN connection from JSON profiles and supported VLESS, VMess, Trojan, Shadowsocks, SOCKS, and HTTP share links.
- Saved V2RayNG share-link profiles.
- DNS resolver profiles applied inside the Xray runtime configuration.
- User-defined Xray routing JSON, applied on the next connection.
- Local connection history and a public-IP lookup/reconnect helper.
- Configurable automatic reconnect after unexpected Xray exits, with bounded retry count and delay.
- Live ICMP ping, rolling packet-loss/jitter estimates, and Wintun adapter throughput on the overview screen.
- Proxy Only mode with local SOCKS5 (`127.0.0.1:10808`) and HTTP (`127.0.0.1:10809`) listeners, plus configurable TUN MTU.
- Cloudflare account setup and Worker/Pages deployment helpers.

## Important limitations

- Cloudflare WARP/MASQUE registration is not a live WARP/MASQUE tunnel implementation in this client.
- DNS profiles configure Xray's DNS resolver; they do not change Windows system-wide DNS settings.
- The IP Changer helper can reconnect the selected proxy. It cannot guarantee a different exit IP; that depends on the provider and server.
- The routing editor currently accepts raw Xray routing JSON, not the Android structured routing interface.
- The Windows build does not yet provide Android parity for Tor/bridges, Psiphon, WireGuard, Hysteria2, per-app VPN, chain proxy, fragment/noise tools, browser dialer, scanner tools, subscription sync, or full Android telemetry such as session-duration and per-flow statistics.
- The TUN configuration currently routes IPv4 only. This Windows implementation does not yet guarantee that IPv6 traffic is blocked; IPv6 may bypass the tunnel on dual-stack networks. Do not treat it as a kill switch or IPv6 leak protection.
- Proxy Only mode does not modify Windows system proxy settings; configure each application to use the displayed local SOCKS5 or HTTP endpoint. It requires a tagged proxy outbound in the Xray profile. TUN ping and adapter throughput metrics are unavailable in Proxy Only mode.
- Ping telemetry uses ICMP to 1.1.1.1; firewalls or networks that block ICMP can show missing replies even when application traffic works.
- Xray startup is not itself proof that traffic reaches the public internet. Validate a connection with an independent connectivity/IP check.

## Use

1. Launch VOIDCORE and sign in.
2. Paste an Xray JSON profile or a supported share link.
3. Select Connect and approve the Windows Administrator prompt.
4. Select Disconnect to stop the Xray process and remove its TUN interface and routes.

Profiles may contain credentials and are stored under `%LOCALAPPDATA%\VOIDCORE\windows-config.json`. Protect access to the Windows account and local profile files.
