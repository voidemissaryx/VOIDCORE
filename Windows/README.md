# VOIDCORE for Windows

This is a native **C# / WPF** Windows client. It runs the official Xray Core Windows x64 runtime with Xray's native TUN inbound and Wintun adapter.

## Build locally

Install the .NET 10 SDK, then run:

```powershell
dotnet restore Windows/VOIDCORE.Windows.csproj
dotnet publish Windows/VOIDCORE.Windows.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o Windows/publish
```

For a working VPN package, also place the contents of the official Xray Core Windows x64 release archive in `Windows/publish/Runtime/xray/`. That folder must contain `xray.exe` and the matching official `wintun.dll`. The GitHub Actions release workflow downloads and SHA-256 verifies the pinned upstream archive automatically.

## Connect

1. Launch VOIDCORE and paste a complete Xray JSON profile containing at least one outbound.
2. Select **Connect** and approve the Windows Administrator prompt.
3. Xray creates the Wintun adapter and applies the IPv4 default route and DNS settings.
4. Select **Disconnect** to stop Xray and let it clean up the tunnel, routes, DNS and temporary WFP rules.

Profiles are saved under `%LOCALAPPDATA%\VOIDCORE\windows-config.json`; this file may contain credentials and should be treated as secret.

## Current implementation scope

- Xray TUN inbound, Wintun runtime, IPv4 full-tunnel routing and DNS are integrated.
- IPv6 is protected against bypass by the TUN leak-protection option, but is not yet routed through the tunnel.
- DNS Changer, IP Changer, live traffic counters, latency monitor, account sync and a dedicated Windows service are not part of this first backend milestone.
- The UI process remains unelevated; only Xray is launched with the Windows Administrator consent prompt.
- A running Xray process is shown as connected. A separate external-IP reachability check is still needed for end-to-end verification.
