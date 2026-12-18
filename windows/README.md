# VOIDCORE for Windows

This directory contains the Windows desktop packaging configuration for VOIDCORE.

## Build locally

1. Install Flutter stable and the Visual Studio 2022 Desktop development with C++ workload.
2. From the repository root, generate the Flutter Windows runner if it is not present:

   `flutter create --platforms=windows --project-name bpb .`

3. Run `flutter pub get`.
4. Build the 64-bit desktop application:

   `flutter build windows --release`

The executable and runtime files are written to `build/windows/x64/runner/Release`.

## Release packages

The Release workflow creates:

- `VOIDCORE-<version>-Windows-x64-Setup.exe`
- `VOIDCORE-<version>-Windows-x64-Portable.zip`

The installer definition is in `installer/voidcore.iss`.

## Current platform scope

The Flutter desktop shell and packaging target Windows x64. The existing VPN engine, Android service bridge, Android certificate installation, per-app VPN controls, and Android-specific Tor/Psiphon integrations are not Windows implementations. The desktop bridge deliberately does not pretend those features are available. A native Windows tunnel/service and Windows-compatible core integration are still required before real system-wide VPN connectivity can be enabled.

Flutter's supported Windows desktop target is x64; this workflow does not publish a fake x86/32-bit build.
