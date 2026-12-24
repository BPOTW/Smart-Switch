# Smart Switch Android App (v1)

Companion Android application for pairing, provisioning, configuring, and controlling the standalone ESP32 single-relay smart switch over **Wi-Fi (LAN)** and **Bluetooth Low Energy (BLE)**.

---

## Documentation Index

- [FEATURES.md](./FEATURES.md) — Guided pairing/provisioning, dual-transport control, timers/schedules, switch configuration, simple if-then rules, and notifications.
- [TASKS.md](./TASKS.md) — Step-by-step 1-by-1 Flutter app task checklist.
- [ARCHITECTURE.md](./ARCHITECTURE.md) — Modular MVVM + Clean Repository architecture, `SwitchTransport` abstraction, rule evaluator, and screen map.
- [TIMELINE.md](./TIMELINE.md) — Phased v1 Android app implementation schedule.
- [../PROTOCOL.md](../PROTOCOL.md) — Shared BLE GATT, Wi-Fi REST/WebSocket, and SoftAP provisioning contract.
- [../ROADMAP.md](../ROADMAP.md) — Deferred future features (do not implement in v1).

---

## Recommended Tech Stack

| Layer | Recommended Choice | Notes |
| :--- | :--- | :--- |
| **Language** | Kotlin | Coroutines & `Flow` for reactive BLE/WebSocket streams |
| **UI** | Jetpack Compose (Material 3) | Clean declarative UI for controls, timers, and settings |
| **DI** | Hilt | Dependency injection for transports, rules, and storage |
| **BLE** | Android `BluetoothGatt` (or Nordic `BLE` library) | Serialized GATT queue, MTU 247, CCCD notifications |
| **Wi-Fi / WS** | `OkHttp` (REST + WebSocket) + `NsdManager` | SoftAP HTTP provisioning + STA mDNS & real-time WebSocket |
| **Background / Alerts** | `WorkManager` + Android `NotificationManager` | Offline health checks + schedule/timer local notifications |
| **Local Storage** | `DataStore` + `Room` | Stores paired switch metadata and simple if-then rules |

---

## Required Android Permissions (`AndroidManifest.xml`)

- **Bluetooth (Android 12+ / API 31+)**:
  - `BLUETOOTH_SCAN` (`neverForLocation`)
  - `BLUETOOTH_CONNECT`
- **Bluetooth (Android ≤ 11 / API ≤ 30)**:
  - `BLUETOOTH`, `BLUETOOTH_ADMIN`, `ACCESS_FINE_LOCATION`
- **Wi-Fi, SoftAP Provisioning & mDNS**:
  - `INTERNET`
  - `ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `ACCESS_NETWORK_STATE`, `CHANGE_NETWORK_STATE`
  - `CHANGE_WIFI_MULTICAST_STATE`
- **Notifications (Android 13+ / API 33+)**:
  - `POST_NOTIFICATIONS`

---

## Planned Project Structure

```text
Android App/
├── app/
│   └── src/main/
│       ├── AndroidManifest.xml
│       └── java/com/smartswitch/app/
│           ├── MainActivity.kt
│           ├── di/                      # Hilt dependency modules
│           ├── domain/
│           │   ├── model/               # SwitchState, SwitchConfig, TimerItem, SimpleRule
│           │   ├── transport/           # SwitchTransport interface + TransportSelector
│           │   └── rules/               # Simple If-Then rule evaluator
│           ├── data/
│           │   ├── ble/                 # BleScanner, BleGattClient, BleTransport
│           │   ├── wifi/                # SoftApClient, NsdDiscovery, HttpApiClient, WsClient, WifiTransport
│           │   ├── notifications/       # Offline watchdog & event notification dispatcher
│           │   └── repository/          # SwitchRepository, RuleRepository & local DataStore/Room
│           └── ui/
│               ├── home/                # Dashboard: relay toggle, live delay countdown, link badge
│               ├── onboarding/          # Guided BLE or SoftAP Wi-Fi provisioning wizard
│               ├── timers/              # Countdowns, one-shot timers, auto-off & weekly schedules
│               ├── rules/               # Simple if-then rules editor
│               └── settings/            # Button behavior, power-on state, restart delay, priority rules
└── gradle/
```

---

## Setup & Build (Once Code Is Added)

1. Open `Android App/` in Android Studio (Min SDK 26 / Target SDK 35).
2. Sync Gradle and build onto a **physical Android phone** (physical BLE & Wi-Fi radios required).
3. Grant Bluetooth, Wi-Fi/Location (if API ≤ 30), and Notification permissions during onboarding.
