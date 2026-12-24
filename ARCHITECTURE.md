# Android App Modular Architecture (v1)

The Android app uses **MVVM + Clean Repository** with a strict `SwitchTransport` abstraction so UI, timers, configuration, and rules work identically over **Wi-Fi** and **Bluetooth (BLE)**.

---

## 1. High-Level Architecture

```mermaid
flowchart TB
    subgraph UI["UI Layer (Jetpack Compose)"]
        Screens["Home / Onboarding / Timers / Rules / Settings"]
        VM["ViewModels (StateFlow)"]
    end

    subgraph Domain["Domain Layer"]
        Repo["SwitchRepository"]
        Selector["TransportSelector (Wi-Fi -> BLE Auto-Fallback)"]
        Rules["SimpleRuleEvaluator"]
        Notif["NotificationDispatcher"]
        IFace["«interface» SwitchTransport"]
    end

    subgraph Data["Data / Transport Layer"]
        WiFi["WifiTransport (NsdManager + OkHttp REST/WS)"]
        BLE["BleTransport (BluetoothGatt Client)"]
        SoftAP["SoftApProvisioner (HTTP 192.168.4.1)"]
        Store["LocalStore (DataStore / Room)"]
    end

    Screens <--> VM
    VM <--> Repo
    VM <--> Rules
    Repo --> Selector
    Repo --> Store
    Repo --> Notif
    Rules --> Repo
    Selector --> IFace
    WiFi -.->|implements| IFace
    BLE -.->|implements| IFace
```

---

## 2. Core Modules & Interfaces

### `SwitchTransport` Interface
Both `WifiTransport` and `BleTransport` implement the same domain contract:
- `val type: TransportType` (`WIFI` or `BLE`)
- `val connectionState: StateFlow<ConnectionState>`
- `val switchState: Flow<SwitchState>`
- `val deviceEvents: Flow<DeviceEvent>` (`schedule_ran`, `timer_finished`, `restart_delay_active`)
- `setRelay(on: Boolean)` / `toggleRelay()`
- `getConfig()` / `updateConfig(config: SwitchConfig)`
- `getTimers()` / `upsertTimer(timer: TimerOrSchedule)` / `deleteTimer(id: Int)`
- `syncTime(epochSec: Long, timezoneOffsetMin: Int)`

### `TransportSelector` (Automatic Failover)
1. **Wi-Fi Primary**: Resolves device via `NsdManager` (`_smartswitch._tcp`) and opens `OkHttp` WebSocket + REST client.
2. **BLE Fallback**: If `WifiTransport` fails or drops (e.g., phone switches to mobile data or router offline), automatically switches to `BleTransport` using the stored BLE MAC address.
3. **Seamless Upgrade**: Periodically checks mDNS while on BLE and promotes back to Wi-Fi when available without losing UI state.

### Provisioning Modules (`SoftApProvisioner` & `BleTransport`)
- **BLE Provisioning**: Connects via GATT, subscribes to Provisioning Status notify, writes Wi-Fi credentials.
- **Access Point (SoftAP) Provisioning**: Uses `ConnectivityManager` (`WifiNetworkSpecifier` on Android 10+) to temporarily bind to `SmartSwitch-Setup-XXXX`, scans nearby networks via `GET /api/v1/wifi/scan`, and posts credentials to `POST /api/v1/wifi/provision`.

### `NotificationDispatcher` & Offline Monitor
- Listens to `deviceEvents` from the active transport to trigger Android notifications immediately for **`schedule_ran`** and **`timer_finished`**.
- Tracks last-seen timestamp and runs a lightweight `WorkManager` / active heartbeat check to fire **`device_offline`** notifications when a previously online switch becomes unreachable across both Wi-Fi and BLE beyond the grace threshold.

### `SimpleRuleEvaluator`
- Stores user-defined `SimpleRule` items (`trigger`, `condition`, `action`) in Room/DataStore.
- Evaluates incoming `SwitchState` / connectivity / time events and dispatches actions through `SwitchRepository`.

---

## 3. UI Screen Map (v1)

| Screen | Purpose | Key Contents |
| :--- | :--- | :--- |
| **Home / Control** | Primary switch toggle & status | Relay button, compressor restart countdown, auto-off countdown, Wi-Fi/BLE badge, last trigger source |
| **Guided Onboarding** | Pairing & Wi-Fi setup | Choose BLE or Access Point setup -> scan -> pick Wi-Fi -> watch connection -> timezone sync |
| **Timers & Schedules** | Manage all on-device timing | Countdown quick-create, one-shot timer, weekly schedule editor (days/time/action), auto-off setting |
| **Simple Rules** | Basic if-then automation | Create/toggle simple trigger -> action rules for the switch |
| **Switch Settings** | Hardware & priority config | Button mode (`Toggle`/`Momentary`/`Two-Way`), Double/Long press, Power-on state, Restart delay, Priority rules |
