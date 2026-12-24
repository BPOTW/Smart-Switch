# Android App Features (v1)

This document details all user-facing and configuration features in the v1 companion Android app. Future capabilities (scenes, multi-user roles, Urdu/English localization, dark mode, QR sharing, power graphs, etc.) are deferred in [ROADMAP.md](../ROADMAP.md).

---

## 1. Guided Device Pairing & Wi-Fi Provisioning
- **Two Setup Paths**:
  - **Bluetooth (BLE) Setup (Primary)**: Scans for `SmartSwitch-XXXX`, connects via GATT, sends Wi-Fi SSID/password, and displays real-time connection progress (`Connecting...` -> `Connected (IP)`).
  - **Access Point (SoftAP) Setup (Fallback)**: Guides the user to join `SmartSwitch-Setup-XXXX` (or binds via `WifiNetworkSpecifier`), scans available Wi-Fi networks via `GET /api/v1/wifi/scan`, and sends credentials over HTTP.
- **Timezone & Clock Assist**: Automatically sends the phone's timezone offset (`timezoneOffsetMin`) and current epoch time as an optional fallback if the target Wi-Fi has no internet for NTP.

---

## 2. Seamless Wi-Fi & Bluetooth Control
- **Automatic Transport Fallback**:
  - Prefers **Wi-Fi (LAN)** whenever the switch is reachable via mDNS (`_smartswitch._tcp`) or saved IP.
  - Automatically falls back to **Bluetooth (BLE)** when Wi-Fi is unavailable, the router is down, or the phone is offline from the local router.
- **Live Switch Control & Compressor Feedback**:
  - Single-tap power toggle with live connection badge (`Wi-Fi`, `BLE`, or `Offline`).
  - Displays live **compressor restart delay countdown** when the switch is waiting out a protection delay before energizing (`"Starting in 02:14 (Compressor Protection)"`).
  - Displays active **auto-off** or **countdown** remaining time and last trigger source (`Manual Button`, `Schedule`, `Timer`, `Wi-Fi`, `BLE`).

---

## 3. On-Device Timers, Countdowns & Weekly Schedules
All timing configurations are pushed to the ESP32 and stored in flash so they run without Wi-Fi or the phone:
- **Countdown Timers**: Quick presets or custom duration (`Turn OFF after X minutes` / `Turn ON after X minutes`).
- **Scheduled Timers (One-Shot)**: Set the relay to turn ON or OFF after a delay or at a specific time.
- **Weekly Schedules**: Pick days of the week (Mon–Sun), time (`HH:MM`), and `ON`/`OFF` action; toggle individual schedules on/off.
- **Auto-Off Timer**: Configure maximum ON duration so the switch always turns OFF automatically after being ON for *X* minutes.

---

## 4. Switch Behavior & Protection Settings (No Reflashing)
All hardware/firmware settings are editable directly from the app:
- **Push Button Behavior**:
  - Select primary mode: **Toggle**, **Momentary** (ON while held), or **Two-Way (Staircase Wiring)**.
  - Configure **Double-Press** and **Long-Press** actions (e.g., toggle, force OFF, cancel timers, toggle auto-off, or bypass schedule) plus hold duration.
- **Power-On State (Load-Shedding Recovery)**: Choose `ON`, `OFF`, or `Last State`.
- **Compressor Restart Delay**: Set per-switch protection delay (e.g., `0s` for lights, `180–300s` for fridge/AC).
- **Priority Rules**: Configure conflict resolution between **App**, **Schedule**, and **Manual Button** (`Last Wins`, `Button Overrides Schedule`, `App Overrides Schedule`, or `Schedule Strict`).

---

## 5. Simple If-Then Rules
Lightweight app-side automation rules for the standalone switch (within v1 scope):
- **Triggers**:
  - Time window / schedule condition, **OR**
  - Switch state event (e.g., *If switch turns ON* / *If phone connects to home Wi-Fi*), **OR**
  - Relay stays ON longer than *X* minutes.
- **Actions**:
  - Turn switch `ON` / `OFF`, start a countdown timer, or raise an app alert.

---

## 6. Notifications
The app delivers local Android system notifications for key events:
- **Device Offline**: Alerts when the switch stops responding to periodic reachability/WebSocket heartbeats for a configured grace period.
- **Schedule Ran**: Notifies when the ESP32 reports `"event": "schedule_ran"` over WebSocket or BLE Notify.
- **Timer Finished**: Notifies when a countdown, one-shot timer, or auto-off timer completes (`"event": "timer_finished"`).
