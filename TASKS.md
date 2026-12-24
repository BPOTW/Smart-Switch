# Flutter App Tasks (v1)

Work through these tasks in order. The app uses Flutter and Dart because the project already contains a Flutter app. Keep the code small, use plain screens and familiar names, and add packages only when Flutter's built-in tools are not enough.

The app controls one ESP32 switch locally. The ESP32 remains responsible for relay state, restart protection, timers, schedules, and saved switch settings. Features in [ROADMAP.md](../ROADMAP.md) are outside v1.

## App tasks

- [x] **Task 1 — App foundation**: Replace the Flutter demo with a simple Smart Switch app shell. Set a plain color theme, app name, and small folder layout.
- [x] **Task 2 — Basic data models**: Add small Dart models for switch state, switch settings, timers/schedules, and simple rules. Use field names and values that match the current ESP32 commands.
- [x] **Task 3 — Home screen**: Show relay state, control button, connection status, restart wait, auto-off time, and last control source. Start with local sample data and no animations.
- [x] **Task 4 — Navigation and settings screen**: Add simple navigation between Home, Timers, and Settings. Use ordinary text buttons, lists, and form fields; no pill controls.
- [x] **Task 5 — BLE relay control**: Scan for `SmartSwitch`, connect, read/write the relay byte, and listen for relay/status notifications. Ask for only the Android permissions needed to do this.
- [x] **Task 6 — BLE settings and time**: Read and write the current firmware's numeric config JSON and send the phone clock. Show clear errors when a device value is unsupported.
- [x] **Task 7 — BLE countdowns and schedules**: Create, stop, and show the five timer/schedule slots. Explain that current BLE firmware accepts writes but does not return a timer list.
- [x] **Task 8 — Wi-Fi setup and local control**: When ESP32 Wi-Fi is enabled, support SoftAP provisioning, local discovery, REST control, and live WebSocket updates. Keep this work aligned with the firmware's actual endpoints.
- [x] **Task 9 — Connection choice and recovery**: Show whether the app is connected by BLE, Wi-Fi, or offline. Add fallback only after both transports work on their own; do not assume a BLE address is available.
- [x] **Task 10 — Simple app rules**: Add a small local rule list and runner only for triggers the app can reliably observe. Do not duplicate the ESP32 scheduler.
- [x] **Task 11 — Notifications**: Add timer/schedule notifications from device events and an optional foreground offline alert. Do not promise background monitoring that Android cannot reliably provide.
- [ ] **Task 12 — Real-device integration**: Check pairing, relay changes, settings, timers, reconnects, and permissions with an ESP32 and Android phone. Record known gaps before release.

## Current progress

Tasks 1 through 11 are complete. The remaining task is open.
