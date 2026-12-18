# Windows VPN backend

This folder is reserved for the native Windows VPN implementation.

The Android implementation uses Android's `VpnService` and an Android-packaged Xray core. Neither can be reused as a Windows system tunnel. A production Windows backend must provide a Windows-native tunnel/service, lifecycle and permission handling, traffic counters, DNS handling, and a Windows-compatible core executable.

Until that backend is implemented and tested, the desktop build is a UI/desktop shell only. VPN start requests are rejected rather than being reported as connected.
