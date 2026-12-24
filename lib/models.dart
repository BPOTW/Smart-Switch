/// Current switch status reported by the ESP32.
class SwitchState {
  const SwitchState({
    required this.isOn,
    this.isWaiting = false,
    this.timeReady = false,
    this.wifiReady = false,
    this.restartDelayRemainingSec = 0,
    this.autoOffRemainingSec = 0,
    this.source = 'unknown',
  });

  final bool isOn;
  final bool isWaiting;
  final bool timeReady;
  final bool wifiReady;
  final int restartDelayRemainingSec;
  final int autoOffRemainingSec;
  final String source;

  factory SwitchState.fromJson(Map<String, dynamic> json) {
    return SwitchState(
      isOn: json['relay'] == true,
      isWaiting: json['waiting'] == true,
      timeReady: json['timeReady'] == true,
      wifiReady: json['wifiReady'] == true,
      restartDelayRemainingSec: json['restartDelayRemainingSec'] as int? ?? 0,
      autoOffRemainingSec: json['autoOffRemainingSec'] as int? ?? 0,
      source: json['source'] as String? ?? 'unknown',
    );
  }
}

/// Settings use the numeric keys accepted by the current ESP32 firmware.
class SwitchSettings {
  const SwitchSettings({
    this.powerOn = 0,
    this.buttonMode = 0,
    this.doublePressAction = 0,
    this.longPressAction = 0,
    this.longPressMs = 1500,
    this.restartDelaySec = 0,
    this.autoOffMinutes = 0,
    this.timezoneMinutes = 0,
    this.priority = 0,
  });

  final int powerOn;
  final int buttonMode;
  final int doublePressAction;
  final int longPressAction;
  final int longPressMs;
  final int restartDelaySec;
  final int autoOffMinutes;
  final int timezoneMinutes;
  final int priority;

  factory SwitchSettings.fromJson(Map<String, dynamic> json) {
    return SwitchSettings(
      powerOn: json['powerOn'] as int? ?? 0,
      buttonMode: json['btnMode'] as int? ?? 0,
      doublePressAction: json['dblAct'] as int? ?? 0,
      longPressAction: json['lngAct'] as int? ?? 0,
      longPressMs: json['lngMs'] as int? ?? 1500,
      restartDelaySec: json['delaySec'] as int? ?? 0,
      autoOffMinutes: json['autoOff'] as int? ?? 0,
      timezoneMinutes: json['tzMin'] as int? ?? 0,
      priority: json['whoWins'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'powerOn': powerOn,
    'btnMode': buttonMode,
    'dblAct': doublePressAction,
    'lngAct': longPressAction,
    'lngMs': longPressMs,
    'delaySec': restartDelaySec,
    'autoOff': autoOffMinutes,
    'tzMin': timezoneMinutes,
    'whoWins': priority,
  };
}

/// One countdown timer or weekly schedule slot on the ESP32.
class TimerItem {
  const TimerItem({
    required this.kind,
    required this.slot,
    this.waitSec = 0,
    this.daysMask = 0,
    this.hour = 0,
    this.minute = 0,
    this.turnOn = false,
  });

  final String kind;
  final int slot;
  final int waitSec;
  final int daysMask;
  final int hour;
  final int minute;
  final bool turnOn;

  /// Make the compact command understood by the current ESP32 firmware.
  Map<String, dynamic> toCommand() {
    if (kind == 'countdown') {
      return {
        'kind': kind,
        'slot': slot,
        'waitSec': waitSec,
        'turnOn': turnOn ? 1 : 0,
      };
    }
    return {
      'kind': kind,
      'slot': slot,
      'daysMask': daysMask,
      'hour': hour,
      'minute': minute,
      'turnOn': turnOn ? 1 : 0,
    };
  }
}

/// A simple rule saved by the app. Rules are not sent to the ESP32.
class SimpleRule {
  const SimpleRule({
    required this.name,
    required this.trigger,
    required this.action,
    this.enabled = true,
  });

  final String name;
  final String trigger;
  final String action;
  final bool enabled;

  factory SimpleRule.fromJson(Map<String, dynamic> json) {
    return SimpleRule(
      name: json['name'] as String? ?? 'Rule',
      trigger: json['trigger'] as String? ?? 'schedule_ran',
      action: json['action'] as String? ?? 'alert',
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'trigger': trigger,
    'action': action,
    'enabled': enabled,
  };
}
