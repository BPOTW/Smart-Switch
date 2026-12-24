# Android App Development Timeline (v1)

Estimated duration: **5 Weeks** aligned with the ESP32 firmware milestones.

---

## Phase 1: Project Setup, Domain Models & UI Shell (Week 1)
**Goal**: App navigation, domain models, and reactive UI verified with a mocked `SwitchTransport`.

- [ ] Initialize Kotlin + Jetpack Compose (Material 3) + Hilt project.
- [ ] Define domain models (`SwitchState`, `SwitchConfig`, `TimerOrSchedule`, `DeviceEvent`, `SimpleRule`) matching [PROTOCOL.md](../PROTOCOL.md).
- [ ] Implement `FakeSwitchTransport` for fast UI previews and ViewModel unit tests.
- [ ] Build Home Control, Timers & Schedules, Simple Rules, and Switch Settings screens.
- [ ] **Verification**: Exercise relay toggle, compressor countdown display, button mode selector, priority rules UI, and schedule creation against `FakeSwitchTransport`.

---

## Phase 2: BLE Transport & Dual Onboarding (BLE + SoftAP) (Week 2)
**Goal**: Real hardware pairing, Wi-Fi provisioning via both BLE and Access Point, and BLE control.

- [ ] Implement Android runtime permission flow (BLE, Wi-Fi/Location legacy, Notifications).
- [ ] Build `BleScanner` and serialized `BleGattClient` (MTU 247, CCCD notifications).
- [ ] Implement `BleTransport` (relay control, config sync, timer/schedule sync, event notifications).
- [ ] Implement `SoftApProvisioner` (`WifiNetworkSpecifier` + `/wifi/scan` + `/wifi/provision`).
- [ ] Build Guided Onboarding Wizard supporting both **Bluetooth** and **Access Point** setup + timezone sync.
- [ ] **Verification**: Provision ESP32 via BLE and via SoftAP; control relay and update button/delay settings over BLE.

---

## Phase 3: Wi-Fi Transport, mDNS & Auto-Fallback (Week 3)
**Goal**: Fast LAN Wi-Fi control with seamless automatic BLE fallback.

- [ ] Implement `NsdDiscovery` (`_smartswitch._tcp`) + `HttpApiClient` + `WsClient` (`OkHttp`).
- [ ] Implement `WifiTransport` handling REST commands, real-time state stream, and event stream.
- [ ] Implement `TransportSelector` (`Wi-Fi primary -> BLE fallback -> silent Wi-Fi recovery`).
- [ ] **Verification**: Toggle switch over Wi-Fi; disable phone Wi-Fi to verify automatic BLE fallback; verify physical switch changes update UI immediately on both transports.

---

## Phase 4: Simple If-Then Rules & Notifications (Week 4)
**Goal**: Complete v1 app intelligence and system alerts.

- [ ] Implement `SimpleRule` persistence (`Room` / `DataStore`) and `SimpleRuleEvaluator`.
- [ ] Implement `NotificationDispatcher` for **`schedule_ran`** and **`timer_finished`** events.
- [ ] Implement **`device_offline`** monitor (`WorkManager` + WebSocket/BLE reachability grace timer).
- [ ] **Verification**: Trigger countdown/schedule on ESP32 and confirm Android notification fires; unplug ESP32 and verify offline notification triggers after grace period.

---

## Phase 5: Integration Testing, Edge Cases & APK Build (Week 5)
**Goal**: End-to-end polish across Android versions and real-world network transitions.

- [ ] Test rapid toggle debouncing, compressor delay UI state during load-shedding recovery, and timezone/NTP fallback sync.
- [ ] Write unit tests for `TransportSelector`, `SimpleRuleEvaluator`, and JSON serialization.
- [ ] Test across Android 10–15 devices (BLE permissions, SoftAP `WifiNetworkSpecifier`, notification channels).
- [ ] Build release APK and run final end-to-end checklist against live ESP32 hardware.
