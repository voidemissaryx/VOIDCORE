# VOIDCORE Windows VPN backend

The native WPF client launches the official Xray Core Windows x64 runtime with a generated TUN inbound.

## Runtime layout

The Windows release workflow downloads the official Xray Core Windows x64 release archive and places its contents in:

`Windows/publish/Runtime/xray/`

The runtime must contain at least `xray.exe` and the official `wintun.dll`. The archive also carries the upstream license and data files. Do not replace these files with unofficial builds.

## Use

1. Launch VOIDCORE.
2. Paste a complete Xray JSON profile containing at least one outbound (for example VLESS, VMess, Trojan, or Shadowsocks).
3. Select Connect and approve the Windows Administrator prompt. Elevation is needed by Xray to create the Wintun adapter and install routes.
4. Select Disconnect to stop the Xray process. Xray removes the TUN interface, routes, DNS configuration and its temporary WFP rules on shutdown.

The app stores the profile locally in the current Windows user's LocalAppData under `%LOCALAPPDATA%\VOIDCORE\windows-config.json`. Treat this file as a secret because profiles can contain credentials.

## Current limitations

- The first implementation provides full-tunnel IPv4 routing and DNS through the TUN inbound. IPv6 is blocked by the TUN leak-protection setting rather than routed.
- The UI reports Xray process startup, not an independently verified external-IP check.
- DNS Changer, IP Changer, account sync, and live traffic statistics are not implemented in this first Windows backend milestone.
- If the UAC prompt is declined, no connection is started.
- Keep the Xray runtime and Wintun DLL together in the same directory.
