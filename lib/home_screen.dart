import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ble_client.dart';
import 'models.dart';
import 'notification_client.dart';
import 'rule_service.dart';
import 'timers_screen.dart';
import 'wifi_client.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final BleClient ble = BleClient();
  final WifiClient wifi = wifiClient;
  final NotificationClient notifications = NotificationClient();
  List<TimerItem> activeItems = [];
  SwitchState switchState = const SwitchState(isOn: false);
  StreamSubscription<Map<String, dynamic>>? bleEvents;
  StreamSubscription<Map<String, dynamic>>? wifiEvents;
  StreamSubscription<String>? ruleMessages;
  Timer? wifiRetryTimer;
  Timer? bleRetryTimer;
  Timer? offlineTimer;
  Completer<void>? bleScanCompleter;
  bool connected = false;
  bool wifiConnected = false;
  bool waitingForBle = false;
  bool autoConnecting = false;
  bool manualDisconnect = false;
  bool wifiSearchRunning = false;
  bool wifiPermissionDenied = false;
  bool wifiPausedByUser = false;
  bool hasConnected = false;
  bool offlineNotificationSent = false;
  final Map<String, DateTime> lastEventNotice = {};
  String connectionText = 'Offline';
  String message = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bleEvents = ble.events.listen(
      handleBleEvent,
      onError: (Object error) {
        if (mounted) setState(() => message = 'Could not read switch updates.');
      },
    );
    wifiEvents = wifi.events.listen(handleWifiEvent);
    ruleMessages = RuleService.instance.messages.listen((text) {
      if (mounted) setState(() => message = text);
    });
    unawaited(RuleService.instance.load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) startBleFallback();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    bleEvents?.cancel();
    wifiEvents?.cancel();
    ruleMessages?.cancel();
    wifiRetryTimer?.cancel();
    bleRetryTimer?.cancel();
    offlineTimer?.cancel();
    super.dispose();
  }

  void handleBleEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    setState(() {
      final type = event['type'];
      if (type == 'device') {
        final address = event['address'];
        if (waitingForBle && !autoConnecting && address is String) {
          waitingForBle = false;
          autoConnecting = true;
          bleRetryTimer?.cancel();
          Future<void>.microtask(() => connectToSwitch(address));
        }
      } else if (type == 'scanDone') {
        if (waitingForBle) {
          waitingForBle = false;
          message = 'Still looking for the switch...';
          scheduleBleRetry();
        }
        finishBleScan();
      } else if (type == 'scanFailed') {
        waitingForBle = false;
        message = 'Bluetooth scan failed. Try again.';
        scheduleBleRetry();
        finishBleScan();
      } else if (type == 'connection') {
        final state = event['state'];
        connected = state == 'connected';
        autoConnecting = state == 'connecting';
        if (connected) {
          manualDisconnect = false;
          bleRetryTimer?.cancel();
          waitingForBle = false;
          finishBleScan();
          hasConnected = true;
          offlineNotificationSent = false;
          unawaited(notifications.clearOffline());
          unawaited(syncDeviceTime());
          startWifiRetry();
        } else if (state == 'connecting') {
          manualDisconnect = false;
          bleRetryTimer?.cancel();
        } else if (event['reason'] == 'manual') {
          manualDisconnect = true;
          waitingForBle = false;
          bleRetryTimer?.cancel();
          message = 'Disconnected.';
        } else if (!wifiConnected) {
          wifiRetryTimer?.cancel();
          if (state == 'disconnected') {
            message = 'Connection lost. Looking for the switch...';
            scheduleBleRetry();
          }
        }
        updateConnectionText(state as String?);
        updateOfflineTimer();
      } else if (type == 'relay') {
        switchState = SwitchState(
          isOn: event['isOn'] == true,
          isWaiting: switchState.isWaiting,
          timeReady: switchState.timeReady,
          wifiReady: switchState.wifiReady,
          restartDelayRemainingSec: switchState.restartDelayRemainingSec,
          autoOffRemainingSec: switchState.autoOffRemainingSec,
          source: switchState.source,
        );
      } else if (type == 'status') {
        final status =
            jsonDecode(event['json'] as String) as Map<String, dynamic>;
        if (status.containsKey('relay')) {
          switchState = SwitchState.fromJson(status);
          if (switchState.source == 'unknown') {
            switchState = SwitchState(
              isOn: switchState.isOn,
              isWaiting: switchState.isWaiting,
              timeReady: switchState.timeReady,
              wifiReady: switchState.wifiReady,
              restartDelayRemainingSec: switchState.restartDelayRemainingSec,
              autoOffRemainingSec: switchState.autoOffRemainingSec,
              source: 'ESP32 update',
            );
          }
        } else if (status.containsKey('event')) {
          final eventName = status['event'] as String;
          message = 'Switch event: $eventName';
          runRules(eventName);
          notifyDeviceEvent(eventName);
        }
      }
    });
  }

  void handleWifiEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    var wifiWasLost = false;
    setState(() {
      if (event['type'] == 'connection') {
        final wasConnected = wifiConnected;
        wifiConnected = event['state'] == 'connected';
        updateConnectionText(event['state'] as String?);
        if (wifiConnected) {
          wifiPausedByUser = false;
          hasConnected = true;
          offlineNotificationSent = false;
          unawaited(notifications.clearOffline());
          wifiRetryTimer?.cancel();
        } else if (wasConnected && event['reason'] != 'manual') {
          wifiWasLost = true;
          startWifiRetry();
        }
        updateOfflineTimer();
      } else if (event['type'] == 'state') {
        final state = Map<String, dynamic>.from(event['value'] as Map);
        if (state.containsKey('relay')) {
          switchState = SwitchState.fromJson(state);
        } else if (state.containsKey('event')) {
          final eventName = state['event'] as String;
          message = 'Switch event: $eventName';
          runRules(eventName);
          notifyDeviceEvent(eventName);
        }
      }
    });
    if (wifiWasLost && !connected) startBleFallback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      updateOfflineTimer();
    } else {
      offlineTimer?.cancel();
      offlineTimer = null;
    }
  }

  void updateOfflineTimer() {
    if (connectionText == 'Connecting') {
      offlineTimer?.cancel();
      offlineTimer = null;
      return;
    }
    if (connected || wifiConnected) {
      offlineTimer?.cancel();
      offlineTimer = null;
      return;
    }
    if (!hasConnected ||
        offlineNotificationSent ||
        offlineTimer != null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    offlineTimer = Timer(const Duration(seconds: 15), () {
      offlineTimer = null;
      if (!mounted || connected || wifiConnected || offlineNotificationSent) {
        return;
      }
      offlineNotificationSent = true;
      unawaited(
        notifications.show(
          id: 303,
          title: 'Switch offline',
          text: 'The switch is not reachable over Wi-Fi or Bluetooth.',
        ),
      );
    });
  }

  void notifyDeviceEvent(String event) {
    final now = DateTime.now();
    final last = lastEventNotice[event];
    if (last != null && now.difference(last).inSeconds < 2) return;
    lastEventNotice[event] = now;

    if (event == 'schedule_ran') {
      unawaited(
        notifications.show(
          id: 301,
          title: 'Schedule ran',
          text: 'The switch followed a saved schedule.',
        ),
      );
    } else if (event == 'timer_finished') {
      unawaited(
        notifications.show(
          id: 302,
          title: 'Timer finished',
          text: 'A switch timer has finished.',
        ),
      );
    }
  }

  void runRules(String event) {
    unawaited(RuleService.instance.runEvent(event, setRelayFromRule));
  }

  Future<void> setRelayFromRule(bool isOn) async {
    if (wifiConnected) {
      final state = await wifi.setRelay(isOn);
      if (mounted) setState(() => switchState = SwitchState.fromJson(state));
    } else if (connected) {
      await ble.setRelay(isOn);
    } else {
      throw PlatformException(
        code: 'not_connected',
        message: 'Connect to the switch before running this rule.',
      );
    }
  }

  void updateConnectionText(String? state) {
    connectionText = wifiConnected
        ? 'Wi-Fi connected'
        : connected
        ? 'BLE connected'
        : state == 'connecting'
        ? 'Connecting'
        : 'Offline';
  }

  Future<void> startBleScan() async {
    if (bleScanCompleter != null) {
      await bleScanCompleter!.future;
      return;
    }

    final scanDone = Completer<void>();
    bleScanCompleter = scanDone;
    try {
      await ble.scan();
      await scanDone.future.timeout(const Duration(seconds: 10));
    } on PlatformException catch (error) {
      setState(() {
        waitingForBle = false;
        message = error.message ?? 'Could not scan for switches.';
      });
    } on TimeoutException {
      waitingForBle = false;
      if (mounted) setState(() => message = 'Scan timed out. Looking again...');
    } finally {
      finishBleScan();
      if (identical(bleScanCompleter, scanDone)) {
        bleScanCompleter = null;
      }
    }
  }

  void finishBleScan() {
    final scanDone = bleScanCompleter;
    if (scanDone != null && !scanDone.isCompleted) {
      scanDone.complete();
    }
  }

  Future<void> refreshDevices() async {
    if (connected || wifiConnected || autoConnecting) return;
    manualDisconnect = false;
    bleRetryTimer?.cancel();
    waitingForBle = true;
    setState(() => message = 'Checking for the switch...');
    await startBleScan();
  }

  Future<void> connectToSwitch(String address) async {
    setState(() => message = 'Connecting to switch...');
    try {
      await ble.connect(address);
      setState(() => message = 'Connected to switch.');
    } on PlatformException catch (error) {
      setState(() {
        autoConnecting = false;
        message = error.message ?? 'Could not connect to switch.';
      });
      scheduleBleRetry();
    }
  }

  Future<void> syncDeviceTime() async {
    final epoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    try {
      await ble.syncTime(epoch);
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => message = error.message ?? 'Could not set device time.');
      }
    }
  }

  Future<void> startBleFallback() async {
    if (connected ||
        wifiConnected ||
        waitingForBle ||
        autoConnecting ||
        manualDisconnect) {
      return;
    }
    waitingForBle = true;
    setState(() => message = 'Looking for the switch over Bluetooth...');
    await startBleScan();
  }

  void scheduleBleRetry() {
    if (connected ||
        wifiConnected ||
        waitingForBle ||
        autoConnecting ||
        manualDisconnect) {
      return;
    }
    bleRetryTimer?.cancel();
    bleRetryTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) startBleFallback();
    });
  }

  void startWifiRetry() {
    wifiRetryTimer?.cancel();
    if (!connected ||
        wifiConnected ||
        wifiPausedByUser ||
        wifiPermissionDenied ||
        wifi.onSetupNetwork) {
      return;
    }
    wifiRetryTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted ||
          !connected ||
          wifiConnected ||
          wifiPausedByUser ||
          wifiPermissionDenied ||
          wifi.onSetupNetwork) {
        wifiRetryTimer?.cancel();
        return;
      }
      findOnWifi(quiet: true);
    });
  }

  Future<void> findOnWifi({bool quiet = false}) async {
    if (wifiSearchRunning || (quiet && wifiPermissionDenied)) return;
    wifiSearchRunning = true;
    var searchFailed = false;
    if (!quiet) {
      wifiPausedByUser = false;
      wifiPermissionDenied = false;
      setState(() => message = 'Looking for the switch on home Wi-Fi...');
    }
    try {
      if (wifi.onSetupNetwork) await wifi.leaveSetupNetwork();
      final state = await wifi.findSwitch();
      setState(() {
        wifiConnected = true;
        switchState = SwitchState.fromJson(state);
        if (!quiet) message = 'Connected to the switch over Wi-Fi.';
      });
    } on PlatformException catch (error) {
      searchFailed = true;
      if (error.code == 'permission') wifiPermissionDenied = true;
      if (!quiet) {
        setState(
          () => message = error.message ?? 'Could not find switch on Wi-Fi.',
        );
      }
    } on IOException catch (error) {
      searchFailed = true;
      if (!quiet) setState(() => message = error.toString());
    } on FormatException {
      searchFailed = true;
      if (!quiet) {
        setState(
          () => message = 'The switch returned status the app could not read.',
        );
      }
    } finally {
      wifiSearchRunning = false;
    }
    if (searchFailed && !connected && !wifiConnected && !wifiPausedByUser) {
      await startBleFallback();
    }
  }

  Future<void> changeRelay() async {
    final nextState = !switchState.isOn;
    if (wifiConnected) {
      try {
        final state = await wifi.setRelay(nextState);
        setState(() {
          switchState = SwitchState.fromJson(state);
          message = '';
        });
      } on Object catch (error) {
        setState(() => message = error.toString());
      }
    } else if (connected) {
      try {
        await ble.setRelay(nextState);
        setState(() {
          switchState = SwitchState(
            isOn: nextState,
            isWaiting: switchState.isWaiting,
            timeReady: switchState.timeReady,
            wifiReady: switchState.wifiReady,
            restartDelayRemainingSec: switchState.restartDelayRemainingSec,
            autoOffRemainingSec: switchState.autoOffRemainingSec,
            source: 'App (BLE)',
          );
          message = '';
        });
      } on PlatformException catch (error) {
        setState(() => message = error.message ?? 'Could not send command.');
      }
    } else {
      setState(() {
        switchState = SwitchState(isOn: nextState, source: 'App preview');
      });
    }
  }

  Future<void> openTimerScreen(String kind) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => TimersScreen(
          kind: kind,
          initiallyConnected: connected,
          savedItems: activeItems,
          onItemsChanged: (items) {
            if (mounted) setState(() => activeItems = items);
          },
        ),
      ),
    );
  }

  String activeItemText(TimerItem item) {
    final action = item.turnOn ? 'On' : 'Off';
    if (item.kind == 'countdown') {
      final minutes = item.waitSec ~/ 60;
      final seconds = item.waitSec % 60;
      final wait = minutes > 0 ? '${minutes}m ${seconds}s' : '${seconds}s';
      return 'Timer ${item.slot + 1} · $action in $wait';
    }

    const dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final days = <String>[];
    for (var day = 0; day < dayNames.length; day++) {
      if ((item.daysMask & (1 << day)) != 0) days.add(dayNames[day]);
    }
    final hour = item.hour.toString().padLeft(2, '0');
    final minute = item.minute.toString().padLeft(2, '0');
    final repeat = days.length == dayNames.length
        ? 'Every day'
        : days.join(' ');
    return '${item.slot + 1} · $action · $repeat · $hour:$minute';
  }

  Future<void> disconnectFromSwitch() async {
    manualDisconnect = true;
    waitingForBle = false;
    autoConnecting = false;
    bleRetryTimer?.cancel();
    await ble.disconnect();
  }

  Future<void> disconnectWifi() async {
    wifiPausedByUser = true;
    wifiRetryTimer?.cancel();
    await wifi.disconnect();
  }

  String timeText(int seconds) {
    if (seconds <= 0) return 'Not active';
    final minutes = seconds ~/ 60;
    final leftSeconds = seconds % 60;
    return '${minutes}m ${leftSeconds}s';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final connectedNow = connected || wifiConnected;
    final restartText = switchState.isWaiting
        ? switchState.restartDelayRemainingSec > 0
              ? timeText(switchState.restartDelayRemainingSec)
              : 'Waiting'
        : 'None';
    final autoOffText = switchState.autoOffRemainingSec > 0
        ? timeText(switchState.autoOffRemainingSec)
        : connectedNow
        ? 'Set in Settings'
        : 'None';

    final content = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Your switch',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(
              Icons.circle,
              size: 10,
              color: connectedNow ? colors.primary : colors.outline,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                connectedNow ? connectionText : 'Not connected',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
            if (connected && !wifiConnected)
              TextButton(
                onPressed: disconnectFromSwitch,
                child: const Text('Disconnect'),
              ),
            if (wifiConnected)
              TextButton(
                onPressed: disconnectWifi,
                child: const Text('Disconnect'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (!connectedNow && !autoConnecting)
          Text(
            'Swipe down to check for a switch.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        // Container(
        //   padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        //   decoration: BoxDecoration(
        //     color: colors.surfaceContainerLow,
        //     borderRadius: BorderRadius.circular(8),
        //   ),
        //   child: Column(
        //     crossAxisAlignment: CrossAxisAlignment.start,
        //     children: [
        //       Row(
        //         children: [
        //           Expanded(child: Text('Restart wait: $restartText')),
        //           Expanded(child: Text('Auto-off: $autoOffText')),
        //         ],
        //       ),
        //       const SizedBox(height: 4),
        //       Text(
        //         'Clock: ${switchState.timeReady ? 'Synced' : 'Not synced'}'
        //         ' · Last control: ${switchState.source}',
        //       ),
        //     ],
        //   ),
        // ),
        // if (message.isNotEmpty)
        //   Padding(padding: const EdgeInsets.only(top: 8), child: Text(message)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                switchState.isOn ? 'ON' : 'OFF',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  color: switchState.isOn ? colors.primary : colors.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: changeRelay,
                  child: Text(switchState.isOn ? 'Turn off' : 'Turn on'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: connected
                    ? () => openTimerScreen('countdown')
                    : null,
                icon: const Icon(Icons.timer_outlined),
                label: const Text('Add timer'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: connected ? () => openTimerScreen('weekly') : null,
                icon: const Icon(Icons.event_outlined),
                label: const Text('Add schedule'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Active timers and schedules',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        if (activeItems.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'No timers or schedules added in this app session.',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          )
        else
          for (final item in activeItems)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                item.kind == 'countdown'
                    ? Icons.timer_outlined
                    : Icons.event_outlined,
              ),
              title: Text(activeItemText(item)),
            ),
      ],
    );

    if (!connectedNow && !autoConnecting) {
      return RefreshIndicator(onRefresh: refreshDevices, child: content);
    }
    return content;
  }
}
