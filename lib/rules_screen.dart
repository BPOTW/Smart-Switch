import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'rule_service.dart';

class RulesScreen extends StatefulWidget {
  const RulesScreen({super.key});

  @override
  State<RulesScreen> createState() => _RulesScreenState();
}

class _RulesScreenState extends State<RulesScreen> {
  final RuleService rulesService = RuleService.instance;
  final TextEditingController nameField = TextEditingController();
  StreamSubscription<List<SimpleRule>>? rulesEvents;
  StreamSubscription<String>? messages;
  List<SimpleRule> rules = [];
  String trigger = 'schedule_ran';
  String action = 'alert';
  String message =
      'Rules run when the ESP32 reports a schedule or timer event.';
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    rules = rulesService.rules;
    rulesEvents = rulesService.rulesChanged.listen((items) {
      if (mounted) setState(() => rules = items);
    });
    messages = rulesService.messages.listen((text) {
      if (mounted) setState(() => message = text);
    });
    loadRules();
  }

  Future<void> loadRules() async {
    try {
      await rulesService.load();
      if (mounted) {
        setState(() {
          rules = rulesService.rules;
          loaded = true;
        });
      }
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not load rules.');
    }
  }

  @override
  void dispose() {
    rulesEvents?.cancel();
    messages?.cancel();
    nameField.dispose();
    super.dispose();
  }

  Future<void> addRule() async {
    final name = nameField.text.trim();
    if (name.isEmpty) {
      setState(() => message = 'Enter a name for this rule.');
      return;
    }
    try {
      await rulesService.add(
        SimpleRule(name: name, trigger: trigger, action: action),
      );
      nameField.clear();
      setState(() => message = 'Rule saved on this phone.');
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not save rule.');
    }
  }

  Future<void> changeEnabled(int index, bool enabled) async {
    try {
      await rulesService.setEnabled(index, enabled);
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not update rule.');
    }
  }

  Future<void> removeRule(int index) async {
    try {
      await rulesService.remove(index);
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not remove rule.');
    }
  }

  String triggerText(String value) {
    return value == 'schedule_ran'
        ? 'When a schedule runs'
        : 'When a timer ends';
  }

  String actionText(String value) {
    return switch (value) {
      'turn_on' => 'Turn relay on',
      'turn_off' => 'Turn relay off',
      _ => 'Show a message',
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Simple rules', style: TextStyle(fontSize: 22)),
        const SizedBox(height: 8),
        const Text(
          'Rules run only when the ESP32 sends a schedule or timer event. They do not replace device timers.',
        ),
        const SizedBox(height: 20),
        TextField(
          controller: nameField,
          decoration: const InputDecoration(
            labelText: 'Rule name',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: trigger,
          decoration: const InputDecoration(
            labelText: 'When this happens',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(
              value: 'schedule_ran',
              child: Text('When a schedule runs'),
            ),
            DropdownMenuItem(
              value: 'timer_finished',
              child: Text('When a timer ends'),
            ),
          ],
          onChanged: (value) =>
              setState(() => trigger = value ?? 'schedule_ran'),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: action,
          decoration: const InputDecoration(
            labelText: 'Then do this',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'turn_on', child: Text('Turn relay on')),
            DropdownMenuItem(value: 'turn_off', child: Text('Turn relay off')),
            DropdownMenuItem(value: 'alert', child: Text('Show a message')),
          ],
          onChanged: (value) => setState(() => action = value ?? 'alert'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: loaded ? addRule : null,
          child: const Text('Add rule'),
        ),
        const Divider(height: 32),
        if (rules.isEmpty) const Text('No rules saved yet.'),
        for (var index = 0; index < rules.length; index++)
          Column(
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: rules[index].enabled,
                title: Text(rules[index].name),
                subtitle: Text(
                  '${triggerText(rules[index].trigger)} → ${actionText(rules[index].action)}',
                ),
                onChanged: (value) => changeEnabled(index, value ?? false),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => removeRule(index),
                  child: const Text('Remove'),
                ),
              ),
              const Divider(height: 1),
            ],
          ),
        const SizedBox(height: 12),
        Text(message),
      ],
    );
  }
}
