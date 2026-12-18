# Windows VPN backend

A production backend still needs a Windows-native tunnel/service, lifecycle and permission handling, traffic counters, DNS handling, and Windows-compatible core integration.

Android `VpnService`, Kotlin bridges, and Android-packaged native binaries are not Windows implementations. Until a real Windows backend is implemented and tested, the app must reject connection requests and must never display a false connected state.
