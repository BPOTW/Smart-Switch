import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ble_client.dart';
import 'models.dart';

class TimersScreen extends StatefulWidget {
  const TimersScreen({
    super.key,
    required this.kind,
    required this.initiallyConnected,
    required this.savedItems,
    required this.onItemsChanged,
  });

  final String kind;
  final bool initiallyConnected;
  final List<TimerItem> savedItems;
  final ValueChanged<List<TimerItem>> onItemsChanged;

  @override
  State<TimersScreen> createState() => _TimersScreenState();
}

class _TimersScreenState extends State<TimersScreen> {
  final BleClient ble = BleClient();
  final waitField = TextEditingController(text: '60');
  final List<TimerItem> timers = [];
  StreamSubscription<Map<String, dynamic>>? bleEvents;
  static const List<String> dayNames = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];
  final Set<int> selectedDays = {};
  TimeOfDay scheduleTime = const TimeOfDay(hour: 22, minute: 30);
  int slot = 0;
  bool turnOn = false;
  late bool connected;
  String message = 'Connect to the ESP32 to add or stop timers.';

  @override
  void initState() {
    super.initState();
    connected = widget.initiallyConnected;
    if (connected) {
      message = 'Choose the slot and set the timer.';
    }
    timers.addAll(widget.savedItems);
    bleEvents = ble.events.listen((event) {
      if (event['type'] == 'connection' && mounted) {
        setState(() {
          connected = event['state'] == 'connected';
          if (!connected) {
            message = 'Connect to the ESP32 to add or stop timers.';
          }
        });
      }
    });
  }

  @override
  void dispose() {
    bleEvents?.cancel();
    waitField.dispose();
    super.dispose();
  }

  Future<void> addTimer() async {
    final item = makeTimer();
    if (item == null) return;
    try {
      if (item.kind == 'weekly') {
        final epoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        await ble.syncTime(epoch);
      }
      await ble.writeTimer(item.toCommand());
      setState(() {
        timers.removeWhere(
          (saved) => saved.kind == item.kind && saved.slot == item.slot,
        );
        timers.add(item);
        message = 'Timer command sent to the ESP32.';
      });
      widget.onItemsChanged(List<TimerItem>.from(timers));
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not send timer.');
    }
  }

  TimerItem? makeTimer() {
    if (widget.kind == 'countdown') {
      final seconds = int.tryParse(waitField.text);
      if (seconds == null || seconds < 1) {
        setState(() => message = 'Enter a countdown longer than zero seconds.');
        return null;
      }
      return TimerItem(
        kind: widget.kind,
        slot: slot,
        waitSec: seconds,
        turnOn: turnOn,
      );
    }

    if (selectedDays.isEmpty) {
      setState(() => message = 'Choose at least one repeat day.');
      return null;
    }

    int daysMask = 0;
    for (final day in selectedDays) {
      daysMask |= 1 << day;
    }
    return TimerItem(
      kind: widget.kind,
      slot: slot,
      daysMask: daysMask,
      hour: scheduleTime.hour,
      minute: scheduleTime.minute,
      turnOn: turnOn,
    );
  }

  Future<void> pickScheduleTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: scheduleTime,
    );
    if (picked != null) {
      setState(() => scheduleTime = picked);
    }
  }

  String selectedDayText() {
    if (selectedDays.length == dayNames.length) return 'Every day';
    if (selectedDays.isEmpty) return 'Choose days';
    final names = selectedDays.toList()..sort();
    return names.map((day) => dayNames[day]).join(', ');
  }

  String scheduleText(TimerItem item) {
    final time = TimeOfDay(hour: item.hour, minute: item.minute);
    final days = <String>[];
    for (var day = 0; day < dayNames.length; day++) {
      if ((item.daysMask & (1 << day)) != 0) {
        days.add(dayNames[day]);
      }
    }
    final dayText = days.length == dayNames.length
        ? 'Every day'
        : days.map((day) => day.substring(0, 3)).join(', ');
    return 'Slot ${item.slot + 1}: ${item.turnOn ? 'Turn on' : 'Turn off'} '
        '${time.format(context)}, $dayText';
  }

  Future<void> stopTimer(TimerItem item) async {
    try {
      await ble.writeTimer({'kind': 'stop', 'slot': item.slot});
      setState(() {
        timers.removeWhere((saved) => saved.slot == item.slot);
        message = 'Timer stopped on the ESP32.';
      });
      widget.onItemsChanged(List<TimerItem>.from(timers));
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not stop timer.');
    }
  }

  Future<void> clearAllTimers() async {
    try {
      await ble.writeTimer({'kind': 'clear'});
      setState(() {
        timers.clear();
        message = 'All timers and schedules cleared.';
      });
      widget.onItemsChanged([]);
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not clear timers.');
    }
  }

  Widget numberField(String label, TextEditingController controller) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }

  String timerText(TimerItem item) {
    final action = item.turnOn ? 'Turn on' : 'Turn off';
    if (item.kind == 'countdown') {
      return 'Slot ${item.slot + 1}: $action in ${item.waitSec} seconds';
    }
    return scheduleText(item);
  }

  @override
  Widget build(BuildContext context) {
    final isCountdown = widget.kind == 'countdown';

    return Scaffold(
      appBar: AppBar(title: Text(isCountdown ? 'Add timer' : 'Add schedule')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 8),
          Text(connected ? 'Connected to the ESP32.' : 'Not connected.'),
          const SizedBox(height: 8),
          const Text(
            'The ESP32 does not send its saved timer list over BLE. This list shows timers added during this app session.',
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<int>(
            initialValue: slot,
            decoration: const InputDecoration(
              labelText: 'Slot',
              border: OutlineInputBorder(),
            ),
            items: [
              for (var number = 0; number < 5; number++)
                DropdownMenuItem(
                  value: number,
                  child: Text('Slot ${number + 1}'),
                ),
            ],
            onChanged: (value) => setState(() => slot = value ?? 0),
          ),
          const SizedBox(height: 16),
          if (isCountdown)
            numberField('Wait time (seconds)', waitField)
          else ...[
            OutlinedButton.icon(
              onPressed: pickScheduleTime,
              icon: const Icon(Icons.access_time),
              label: Text('Time · ${scheduleTime.format(context)}'),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Repeat days'),
              subtitle: Text(selectedDayText()),
              children: [
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Every day'),
                  value: selectedDays.length == dayNames.length,
                  onChanged: (selected) {
                    setState(() {
                      if (selected == true) {
                        selectedDays.addAll([0, 1, 2, 3, 4, 5, 6]);
                      } else {
                        selectedDays.clear();
                      }
                    });
                  },
                ),
                for (var day = 0; day < dayNames.length; day++)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(dayNames[day]),
                    value: selectedDays.contains(day),
                    onChanged: (selected) {
                      setState(() {
                        if (selected == true) {
                          selectedDays.add(day);
                        } else {
                          selectedDays.remove(day);
                        }
                      });
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          DropdownButtonFormField<bool>(
            initialValue: turnOn,
            decoration: const InputDecoration(
              labelText: 'When timer runs',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: true, child: Text('Turn on')),
              DropdownMenuItem(value: false, child: Text('Turn off')),
            ],
            onChanged: (value) => setState(() => turnOn = value ?? false),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: connected ? addTimer : null,
            child: const Text('Send timer to switch'),
          ),
          OutlinedButton(
            onPressed: connected ? clearAllTimers : null,
            child: const Text('Clear all timers and schedules'),
          ),
          const SizedBox(height: 16),
          const Divider(),
          for (final item in timers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(timerText(item)),
              trailing: TextButton(
                onPressed: connected ? () => stopTimer(item) : null,
                style: TextButton.styleFrom(
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(4)),
                  ),
                ),
                child: const Text('Stop'),
              ),
            ),
          const SizedBox(height: 8),
          Text(message),
        ],
      ),
    );
  }
}
