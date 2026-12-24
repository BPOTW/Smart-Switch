import 'package:flutter/services.dart';

class NotificationClient {
  static const _channel = MethodChannel('smart_switch/notifications');

  Future<void> requestPermission() async {
    await _channel.invokeMethod<bool>('requestPermission');
  }

  Future<bool> show({
    required int id,
    required String title,
    required String text,
  }) async {
    return await _channel.invokeMethod<bool>('show', {
          'id': id,
          'title': title,
          'text': text,
        }) ??
        false;
  }

  Future<void> clearOffline() async {
    await _channel.invokeMethod<bool>('clearOffline');
  }
}
