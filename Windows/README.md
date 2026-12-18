# VOIDCORE for Windows

This is a separate **native C# / WPF** Windows project. It does not use Flutter or Android SDK files.

## Build

Install the .NET 8 SDK and run:

```powershell
dotnet restore VOIDCORE.Windows.csproj
dotnet publish VOIDCORE.Windows.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o publish
```

The unified GitHub Actions release workflow packages the published app as a portable ZIP and an Inno Setup installer.

## Feature parity status

The current commit establishes the native WPF application and release pipeline. It is **not yet a complete Windows port** of the Android VPN client. Android `VpnService`, Kotlin bridges, and Android native binaries cannot run on Windows. The Windows VPN engine, DNS integration, configuration handling, authentication, and other feature integrations must be implemented with Windows-compatible APIs and tested before those controls can be enabled. The UI intentionally keeps connection controls disabled until a real backend exists.
