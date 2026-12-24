import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'wifi_client.dart';

class WifiSetupPanel extends StatefulWidget {
  const WifiSetupPanel({super.key});

  @override
  State<WifiSetupPanel> createState() => _WifiSetupPanelState();
}

class _WifiSetupPanelState extends State<WifiSetupPanel> {
  final TextEditingController passwordField = TextEditingController();
  List<Map<String, dynamic>> networks = [];
  String? selectedSsid;
  bool joined = false;
  String message = 'Join the switch setup network to choose your home Wi-Fi.';

  @override
  void dispose() {
    passwordField.dispose();
    super.dispose();
  }

  Future<void> joinSwitchNetwork() async {
    setState(
      () => message = 'Choose the SmartSwitch setup network in Android.',
    );
    try {
      await wifiClient.joinSetupNetwork();
      setState(() {
        joined = true;
        message = 'Connected to switch setup. Looking for home Wi-Fi...';
      });
      await loadNetworks();
    } on PlatformException catch (error) {
      setState(() => message = error.message ?? 'Could not join switch setup.');
    }
  }

  Future<void> loadNetworks() async {
    try {
      final found = await wifiClient.scanHomeNetworks();
      final usedNames = <String>{};
      final uniqueNetworks = found.where((network) {
        final name = network['ssid'] as String? ?? '';
        return name.isNotEmpty && usedNames.add(name);
      }).toList();
      setState(() {
        networks = uniqueNetworks;
        selectedSsid = uniqueNetworks.isEmpty
            ? null
            : uniqueNetworks.first['ssid'] as String?;
        message = uniqueNetworks.isEmpty
            ? 'No Wi-Fi networks found.'
            : 'Choose your home Wi-Fi.';
      });
    } on Object catch (error) {
      setState(() => message = error.toString());
    }
  }

  Future<void> sendWifi() async {
    if (selectedSsid == null || selectedSsid!.isEmpty) {
      setState(() => message = 'Choose a Wi-Fi network first.');
      return;
    }
    try {
      await wifiClient.provisionWifi(selectedSsid!, passwordField.text);
      passwordField.clear();
      setState(() => message = 'Wi-Fi details sent. The switch is connecting.');
    } on Object catch (error) {
      setState(() => message = error.toString());
    }
  }

  Future<void> returnToHomeWifi() async {
    try {
      await wifiClient.leaveSetupNetwork();
      setState(() {
        joined = false;
        message = 'Returned to your phone’s Wi-Fi. Find the switch from Home.';
      });
    } on PlatformException catch (error) {
      setState(
        () => message = error.message ?? 'Could not leave setup network.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Set up switch Wi-Fi', style: TextStyle(fontSize: 20)),
        const SizedBox(height: 8),
        const Text(
          'The switch setup network is open and starts with SmartSwitch-Setup-.',
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: joined ? loadNetworks : joinSwitchNetwork,
          child: Text(joined ? 'Scan home Wi-Fi again' : 'Join switch setup'),
        ),
        if (joined && networks.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: selectedSsid,
            decoration: const InputDecoration(
              labelText: 'Home Wi-Fi network',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final network in networks)
                DropdownMenuItem(
                  value: network['ssid'] as String,
                  child: Text(
                    '${network['ssid']} (${network['auth'] ?? 'secured'})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) => setState(() => selectedSsid = value),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: passwordField,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Home Wi-Fi password',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: sendWifi,
            child: const Text('Send Wi-Fi details'),
          ),
        ],
        if (joined)
          TextButton(
            onPressed: returnToHomeWifi,
            child: const Text('Return to home Wi-Fi'),
          ),
        const SizedBox(height: 8),
        Text(message),
      ],
    );
  }
}
