import 'dart:convert';

import 'package:flutter/services.dart';

class BleClient {
  static const _methods = MethodChannel('smart_switch/ble');
  static const _events = EventChannel('smart_switch/ble_events');
  static final _updateStream = _events
      .receiveBroadcastStream()
      .map((event) => Map<String, dynamic>.from(event as Map))
      .asBroadcastStream();

  Stream<Map<String, dynamic>> get events => _updateStream;

  Future<void> scan() async {
    await _methods.invokeMethod<bool>('scan');
  }

  Future<void> connect(String address) async {
    await _methods.invokeMethod<bool>('connect', {'address': address});
  }

  Future<void> setRelay(bool isOn) async {
    await _methods.invokeMethod<bool>('setRelay', {'isOn': isOn});
  }

  Future<String> readConfig() async {
    return await _methods.invokeMethod<String>('readConfig') ?? '{}';
  }

  Future<void> writeConfig(Map<String, dynamic> config) async {
    await _methods.invokeMethod<bool>('writeConfig', {
      'json': jsonEncode(config),
    });
  }

  Future<void> writeTimer(Map<String, dynamic> command) async {
    await _methods.invokeMethod<bool>('writeTimer', {
      'json': jsonEncode(command),
    });
  }

  Future<void> syncTime(int epoch) {
    return writeTimer({
      'kind': 'time',
      'epoch': epoch,
      'tzMin': DateTime.now().timeZoneOffset.inMinutes,
    });
  }

  Future<void> disconnect() async {
    await _methods.invokeMethod<bool>('disconnect');
  }
}
