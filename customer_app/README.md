# NetBuddy Customer — Remote Router Support (Flutter Android)

Production-structured Flutter Android application for **NetBuddy Router Support**, matching the dark UI design across all five customer screens and integrating with the Cloudflare Worker API (`https://netbuddy-router-support-api.cosmicnet515.workers.dev`).

## Implemented Capabilities

1. **All 5 UI Screens (Dark `#101114` / `#1C1D21` / `#2878E5` / `#22C55E` / `#EF4444`)**
   - **Remote Router Login**: 6 individual digit boxes (auto-advance, backspace, paste), dynamic Wi-Fi + detected gateway IP card, 30-minute policy info, `Start now` / `Cancel`, explicit authorization prompt.
   - **Connecting**: Bottom sheet with 3 live steps (`Finding your router`, `Internet for the connection`, `Connecting to technician`), error recovery & cleanup on failure/cancel.
   - **Active Remote Support**: Circular 30-minute countdown backed by persisted UTC expiration in `FlutterSecureStorage`, `Internet path` (`Wi-Fi`), live `Data used` counter (or `Unavailable`), 3 reminders, `Stop now` confirmation dialog.
   - **Session Finished**: Green completion summary (`Remote Router Login finished`) and `Done` cleanup.
   - **Wi-Fi Error**: `Connect to your home Wi-Fi` sheet with `Turn on Wi-Fi` (opens Android Wi-Fi settings) and automatic re-detection on resume.
2. **Native Android Integration (`android/app/src/main/kotlin/...`)**
   - `MainActivity.kt` (`MethodChannel: com.netbuddy.customer/network`): reads active Wi-Fi `LinkProperties` default IPv4 gateway (with DHCP fallback), verifies TCP reachability to the approved private gateway IP on ports `80`/`443`, opens `Settings.ACTION_WIFI_SETTINGS`, and manages foreground service lifecycle.
   - `NetBuddyForegroundService.kt`: `dataSync` foreground service with persistent notification during active support sessions.
3. **API & Relay Architecture**
   - Uses `Dio` against verified Worker endpoints (`/api/health`, `/api/app/redeem`, `/api/app/consent`, `/api/app/end`).
   - Includes `WebSocketRelayService` for WSS relay + local gateway-only HTTP(S) forwarding (`80`/`443`), strictly gated on `relayEnabled == true && relayUrl != null` (never simulates a successful technician connection while the backend relay is disabled).
   - See [../docs/API_INTEGRATION_REPORT.md](../docs/API_INTEGRATION_REPORT.md) for verified endpoints and missing backend relay components.

## Running & Testing

```bash
cd customer_app
flutter pub get
flutter analyze
flutter test
```

To point to a local Worker (`npm run cf:dev`) instead of production:

```bash
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8787
```

## Building Android APK / App Bundle (AAB)

Requires the Android SDK (`flutter doctor` must show Android toolchain ready) and a connected Android device/emulator for on-device verification:

### Debug APK
```bash
cd customer_app
flutter build apk --debug
```
Output: `customer_app/build/app/outputs/flutter-apk/app-debug.apk`

### Release APK / Play Store AAB
1. Create an upload keystore and configure `android/key.properties` + release `signingConfig` in `android/app/build.gradle.kts`.
2. Build:
   ```bash
   cd customer_app
   flutter build apk --release
   # or for Google Play Store:
   flutter build appbundle --release
   ```
