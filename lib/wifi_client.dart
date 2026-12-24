import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class WifiClient {
  static const _channel = MethodChannel('smart_switch/wifi');
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6);
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();

  WebSocket? _socket;
  String? _baseUrl;
  bool _onSetupNetwork = false;

  bool get connected => _socket != null && !_onSetupNetwork;
  bool get onSetupNetwork => _onSetupNetwork;
  Stream<Map<String, dynamic>> get events => _events.stream;

  Future<Map<String, dynamic>> findSwitch() async {
    final address = await _channel.invokeMethod<String>('findSwitch');
    if (address == null) {
      throw const FormatException('No switch address was found.');
    }
    _baseUrl = 'http://$address';
    _onSetupNetwork = false;
    final state = await getStatus();
    await _openSocket(address);
    _events.add({'type': 'connection', 'state': 'connected'});
    return state;
  }

  Future<void> joinSetupNetwork() async {
    await _channel.invokeMethod<bool>('joinSetupNetwork');
    _baseUrl = 'http://192.168.4.1';
    _onSetupNetwork = true;
  }

  Future<void> leaveSetupNetwork() async {
    await _channel.invokeMethod<bool>('leaveSetupNetwork');
    _baseUrl = null;
    _onSetupNetwork = false;
  }

  Future<void> disconnect() async {
    final socket = _socket;
    _socket = null;
    await socket?.close();
    _baseUrl = null;
    _events.add({
      'type': 'connection',
      'state': 'disconnected',
      'reason': 'manual',
    });
  }

  Future<List<Map<String, dynamic>>> scanHomeNetworks() async {
    final result = await _request('GET', '/api/v1/wifi/scan') as List<dynamic>;
    return result
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<void> provisionWifi(String ssid, String password) async {
    await _request('POST', '/api/v1/wifi/provision', {
      'ssid': ssid,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> getStatus() async {
    return Map<String, dynamic>.from(
      await _request('GET', '/api/v1/status') as Map,
    );
  }

  Future<Map<String, dynamic>> setRelay(bool isOn) async {
    final state = Map<String, dynamic>.from(
      await _request('POST', '/api/v1/relay', {'action': 'set', 'relay': isOn})
          as Map,
    );
    _events.add({'type': 'state', 'value': state});
    return state;
  }

  Future<Map<String, dynamic>> getConfig() async {
    return Map<String, dynamic>.from(
      await _request('GET', '/api/v1/config') as Map,
    );
  }

  Future<Map<String, dynamic>> updateConfig(Map<String, dynamic> config) async {
    return Map<String, dynamic>.from(
      await _request('POST', '/api/v1/config', config) as Map,
    );
  }

  Future<Map<String, dynamic>> getTimers() async {
    return Map<String, dynamic>.from(
      await _request('GET', '/api/v1/timers') as Map,
    );
  }

  Future<Map<String, dynamic>> updateTimer(Map<String, dynamic> timer) async {
    return Map<String, dynamic>.from(
      await _request('POST', '/api/v1/timers', timer) as Map,
    );
  }

  Future<void> setTime(int epoch, int timezoneMinutes) async {
    await _request('POST', '/api/v1/time', {
      'epochSec': epoch,
      'timezoneOffsetMin': timezoneMinutes,
    });
  }

  Future<void> stopTimer(int id, String kind) async {
    await _request('DELETE', '/api/v1/timers?id=$id&kind=$kind');
  }

  Future<dynamic> _request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final baseUrl = _baseUrl;
    if (baseUrl == null) {
      throw const HttpException('Connect to the switch first.');
    }

    final request = await _http.openUrl(method, Uri.parse('$baseUrl$path'));
    request.headers.contentType = ContentType.json;
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close().timeout(const Duration(seconds: 8));
    final text = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Switch returned ${response.statusCode}: $text');
    }
    if (text.isEmpty) return null;
    return jsonDecode(text);
  }

  Future<void> _openSocket(String address) async {
    await _socket?.close();
    final socket = await WebSocket.connect('ws://$address/ws');
    _socket = socket;
    socket.pingInterval = const Duration(seconds: 10);
    socket.listen(
      (data) {
        try {
          _events.add({
            'type': 'state',
            'value': Map<String, dynamic>.from(
              jsonDecode(data as String) as Map,
            ),
          });
        } on FormatException {
          // Ignore messages that are not JSON.
        }
      },
      onError: (Object error) => _connectionLost(socket),
      onDone: () => _connectionLost(socket),
    );
  }

  void _connectionLost(WebSocket socket) {
    if (_socket != socket) return;
    _socket = null;
    _events.add({'type': 'connection', 'state': 'disconnected'});
  }

  Future<void> close() async {
    await _socket?.close();
    _socket = null;
    _http.close(force: true);
    await _events.close();
  }
}

final wifiClient = WifiClient();
