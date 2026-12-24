import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ble_client.dart';
import 'models.dart';
import 'notification_client.dart';
import 'wifi_setup_panel.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final BleClient ble = BleClient();
  final NotificationClient notifications = NotificationClient();
  final delayField = TextEditingController(text: '0');
  final autoOffField = TextEditingController(text: '0');
  final longPressField = TextEditingController(text: '1500');
  final timezoneField = TextEditingController(
    text: DateTime.now().timeZoneOffset.inMinutes.toString(),
  );
  final List<Map<String, dynamic>> devices = [];
  StreamSubscription<Map<String, dynamic>>? bleEvents;
  int powerOn = 0;
  int buttonMode = 0;
  int doubleAction = 0;
  int longAction = 0;
  int priority = 0;
  bool connected = false;
  bool scanning = false;
  String message = 'Connect to the ESP32 to load or save settings.';
  String notificationMessage = 'Notifications are optional.';

  @override
  void initState() {
    super.initState();
    bleEvents = ble.events.listen(handleBleEvent);
  }

  void handleBleEvent(Map<String, dynamic> event) {
    if (!mounted) return;

    setState(() {
      if (event['type'] == 'device') {
        final address = event['address'];
        if (!devices.any((device) => device['address'] == address)) {
          devices.add(event);
        }
      } else if (event['type'] == 'scanDone') {
        scanning = false;
        if (devices.isEmpty) message = 'No switches found nearby.';
      } else if (event['type'] == 'scanFailed') {
        scanning = false;
        message = 'Bluetooth scan failed. Try again.';
      } else if (event['type'] == 'connection') {
        final state = event['state'];
        connected = state == 'connected';
        if (connected) {
          message = 'Connected to the ESP32.';
        } else if (state == 'connecting') {
          message = 'Connecting to the ESP32...';
        } else {
          message = 'Not connected.';
        }
      }
    });
  }

  Future<void> findDevices() async {
    setState(() {
      devices.clear();
      scanning = true;
      message = 'Looking for nearby switches...';
    });
    try {
      await ble.scan();
    } on PlatformException catch (error) {
      setState(() {
        scanning = false;
        message = error.message ?? 'Could not scan for switches.';
      });
    }
  }

  Future<void> connectToDevice(String address) async {
    setState(() => message = 'Connecting to the ESP32...');
    try {
      await ble.connect(address);
      setState(() => message = 'Connected to the ESP32.');
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not connect.');
    }
  }

  Future<void> disconnectFromDevice() async {
    await ble.disconnect();
  }

  @override
  void dispose() {
    bleEvents?.cancel();
    delayField.dispose();
    autoOffField.dispose();
    longPressField.dispose();
    timezoneField.dispose();
    super.dispose();
  }

  Future<void> loadSettings() async {
    try {
      final json = jsonDecode(await ble.readConfig()) as Map<String, dynamic>;
      final settings = SwitchSettings.fromJson(json);
      if (settings.powerOn < 0 ||
          settings.powerOn > 2 ||
          settings.buttonMode < 0 ||
          settings.buttonMode > 2 ||
          settings.doublePressAction < 0 ||
          settings.doublePressAction > 4 ||
          settings.longPressAction < 0 ||
          settings.longPressAction > 4 ||
          settings.priority < 0 ||
          settings.priority > 3) {
        throw const FormatException(
          'The switch uses a setting this app does not support.',
        );
      }
      setState(() {
        powerOn = settings.powerOn;
        buttonMode = settings.buttonMode;
        doubleAction = settings.doublePressAction;
        longAction = settings.longPressAction;
        priority = settings.priority;
        delayField.text = settings.restartDelaySec.toString();
        autoOffField.text = settings.autoOffMinutes.toString();
        longPressField.text = settings.longPressMs.toString();
        timezoneField.text = settings.timezoneMinutes.toString();
        message = 'Settings loaded from the ESP32.';
      });
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not load settings.');
    } on FormatException {
      setState(
        () => message = 'The switch sent settings this app does not support.',
      );
    }
  }

  Future<void> saveSettings() async {
    final delay = int.tryParse(delayField.text);
    final autoOff = int.tryParse(autoOffField.text);
    final longPress = int.tryParse(longPressField.text);
    final timezone = int.tryParse(timezoneField.text);
    if (delay == null ||
        delay < 0 ||
        delay > 1800 ||
        autoOff == null ||
        autoOff < 0 ||
        longPress == null ||
        longPress < 0 ||
        timezone == null) {
      setState(
        () => message = 'Enter valid numbers. Restart delay must be 0 to 1800.',
      );
      return;
    }

    final settings = SwitchSettings(
      powerOn: powerOn,
      buttonMode: buttonMode,
      doublePressAction: doubleAction,
      longPressAction: longAction,
      longPressMs: longPress,
      restartDelaySec: delay,
      autoOffMinutes: autoOff,
      timezoneMinutes: timezone,
      priority: priority,
    );
    try {
      await ble.writeConfig(settings.toJson());
      setState(() => message = 'Settings sent to the ESP32.');
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not save settings.');
    }
  }

  Future<void> syncTime() async {
    final epoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    try {
      await ble.syncTime(epoch);
      setState(() => message = 'Device clock updated from your phone.');
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not set device time.');
    }
  }

  Future<void> enableNotifications() async {
    try {
      await notifications.requestPermission();
      setState(
        () => notificationMessage = 'Switch event notifications are enabled.',
      );
    } on PlatformException catch (error) {
      setState(
        () => notificationMessage =
            error.message ?? 'Notifications were not enabled.',
      );
    }
  }

  Widget choiceField({
    required String label,
    required int value,
    required List<String> options,
    required ValueChanged<int?> onChanged,
  }) {
    return DropdownButtonFormField<int>(
      initialValue: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (var index = 0; index < options.length; index++)
          DropdownMenuItem(value: index, child: Text(options[index])),
      ],
      onChanged: onChanged,
    );
  }

  Widget numberField(
    String label,
    TextEditingController controller, {
    bool signed = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(signed: signed),
      inputFormatters: signed ? [] : [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Switch settings', style: TextStyle(fontSize: 22)),
        const SizedBox(height: 16),
        Text(connected ? 'Connected to the ESP32.' : 'Not connected.'),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: connected || scanning ? null : findDevices,
          child: Text(scanning ? 'Scanning...' : 'Find switches nearby'),
        ),
        if (!connected)
          for (final device in devices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(device['name'] as String? ?? 'Smart Switch'),
              subtitle: Text(device['address'] as String? ?? ''),
              trailing: TextButton(
                onPressed: () => connectToDevice(device['address'] as String),
                child: const Text('Connect'),
              ),
            ),
        if (connected)
          TextButton(
            onPressed: disconnectFromDevice,
            child: const Text('Disconnect'),
          ),
        const SizedBox(height: 16),
        // const WifiSetupPanel(),
        const SizedBox(height: 16),
        // OutlinedButton(
        //   onPressed: enableNotifications,
        //   child: const Text('Enable switch notifications'),
        // ),
        Text(notificationMessage),
        const Divider(height: 32),
        const SizedBox(height: 8),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: connected ? loadSettings : null,
          child: const Text('Load from switch'),
        ),
        const SizedBox(height: 16),
        choiceField(
          label: 'Power after an outage',
          value: powerOn,
          options: const ['Stay off', 'Turn on', 'Restore last state'],
          onChanged: (value) => setState(() => powerOn = value ?? 0),
        ),
        const SizedBox(height: 16),
        choiceField(
          label: 'Button behavior',
          value: buttonMode,
          options: const ['Toggle', 'Hold while pressed', 'Two-way switch'],
          onChanged: (value) => setState(() => buttonMode = value ?? 0),
        ),
        const SizedBox(height: 16),
        choiceField(
          label: 'Double press action',
          value: doubleAction,
          options: const [
            'None',
            'Turn on',
            'Turn off',
            'Toggle',
            'Clear timers',
          ],
          onChanged: (value) => setState(() => doubleAction = value ?? 0),
        ),
        const SizedBox(height: 16),
        choiceField(
          label: 'Long press action',
          value: longAction,
          options: const [
            'None',
            'Turn on',
            'Turn off',
            'Toggle',
            'Clear timers',
          ],
          onChanged: (value) => setState(() => longAction = value ?? 0),
        ),
        const SizedBox(height: 16),
        numberField('Long press time (milliseconds)', longPressField),
        const SizedBox(height: 16),
        numberField('Restart delay (seconds, 0 to 1800)', delayField),
        const SizedBox(height: 16),
        numberField('Auto-off (minutes, 0 disables)', autoOffField),
        const SizedBox(height: 16),
        numberField('Time zone offset (minutes)', timezoneField, signed: true),
        const SizedBox(height: 16),
        choiceField(
          label: 'Which control wins?',
          value: priority,
          options: const ['Last command', 'Button', 'App', 'Schedule'],
          onChanged: (value) => setState(() => priority = value ?? 0),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: connected ? saveSettings : null,
          child: const Text('Save settings'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: connected ? syncTime : null,
          child: const Text('Set device time from phone'),
        ),
        const SizedBox(height: 12),
        Text(message),
      ],
    );
  }
}
