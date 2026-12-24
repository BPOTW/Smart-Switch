import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'models.dart';

class RuleService {
  RuleService._();

  static final RuleService instance = RuleService._();
  static const _channel = MethodChannel('smart_switch/rules');

  final StreamController<List<SimpleRule>> _rulesChanged =
      StreamController<List<SimpleRule>>.broadcast();
  final StreamController<String> _messages =
      StreamController<String>.broadcast();
  List<SimpleRule> _rules = [];
  bool _loaded = false;
  final Map<String, DateTime> _lastEventTime = {};

  List<SimpleRule> get rules => List.unmodifiable(_rules);
  Stream<List<SimpleRule>> get rulesChanged => _rulesChanged.stream;
  Stream<String> get messages => _messages.stream;

  Future<void> load() async {
    if (_loaded) return;
    final text = await _channel.invokeMethod<String>('loadRules') ?? '[]';
    final data = jsonDecode(text) as List<dynamic>;
    _rules = data
        .map(
          (item) => SimpleRule.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
    _loaded = true;
    _publish();
  }

  Future<void> add(SimpleRule rule) async {
    _rules.add(rule);
    await _save();
  }

  Future<void> setEnabled(int index, bool enabled) async {
    final old = _rules[index];
    _rules[index] = SimpleRule(
      name: old.name,
      trigger: old.trigger,
      action: old.action,
      enabled: enabled,
    );
    await _save();
  }

  Future<void> remove(int index) async {
    _rules.removeAt(index);
    await _save();
  }

  Future<void> runEvent(
    String event,
    Future<void> Function(bool isOn) setRelay,
  ) async {
    final now = DateTime.now();
    final lastTime = _lastEventTime[event];
    if (lastTime != null && now.difference(lastTime).inSeconds < 2) return;
    _lastEventTime[event] = now;

    final matchingRules = List<SimpleRule>.from(
      _rules.where((item) => item.enabled && item.trigger == event),
    );
    for (final rule in matchingRules) {
      try {
        if (rule.action == 'turn_on') await setRelay(true);
        if (rule.action == 'turn_off') await setRelay(false);
        _messages.add('Rule ran: ${rule.name}');
      } on Object catch (error) {
        _messages.add('Rule failed: ${error.toString()}');
      }
    }
  }

  Future<void> _save() async {
    await _channel.invokeMethod<bool>('saveRules', {
      'json': jsonEncode(_rules.map((rule) => rule.toJson()).toList()),
    });
    _publish();
  }

  void _publish() {
    _rulesChanged.add(List.unmodifiable(_rules));
  }
}
