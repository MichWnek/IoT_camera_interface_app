import 'package:camera_trap_app/data/models/json_fields.dart';
import 'package:flutter/foundation.dart';

/// What woke the camera up the last time (status field `wake`).
enum WakeReason {
  powerOn('boot'),
  motion('pir'),
  periodic('adv'),
  rearm('rearm'),

  /// A value this app version doesn't know, e.g. from newer firmware.
  unknown('');

  const WakeReason(this.code);

  final String code;

  static WakeReason fromCode(String code) =>
      values.firstWhere((r) => r.code == code, orElse: () => unknown);
}

/// Problems the camera reports, one bit each in the status field `err`.
enum DeviceError {
  camera(1),
  sdCard(2),
  lowBattery(4),
  wifi(8),

  /// The motion sensor stays on, so the camera can't go to sleep.
  pirStuck(16);

  const DeviceError(this.bit);

  final int bit;

  static Set<DeviceError> fromMask(int mask) => {
    for (final error in values)
      if (mask & error.bit != 0) error,
  };
}

/// A camera's status, as sent on the STATUS characteristic.
///
/// Unknown values are `null` rather than the firmware's `-1`, so every screen
/// has to handle them.
@immutable
class DeviceStatus {
  const DeviceStatus({
    this.batteryPercent,
    this.sdFreeGb,
    this.isOnline = false,
    this.lastSeen,
    this.cameraOk = true,
    this.wifiOn = false,
    this.streamClients = 0,
    this.serviceMode = false,
    this.errors = const {},
    this.uptime = Duration.zero,
    this.eventCount = 0,
    this.motionDetected = false,
    this.wakeReason = WakeReason.unknown,
    this.deviceTime,
  }) : assert(
         batteryPercent == null ||
             (batteryPercent >= 0 && batteryPercent <= 100),
         'batteryPercent must be between 0 and 100',
       ),
       assert(
         sdFreeGb == null || sdFreeGb >= 0,
         'sdFreeGb must be non-negative',
       );

  /// Parses the STATUS JSON, e.g.
  /// `{"bat":-1,"sd":-1.00,"wifi":0,"cli":0,"cam":1,"awake":0,"err":0,
  /// "up":12,"ev":3,"pir":0,"wake":"pir","time":1764000000}`.
  ///
  /// [receivedAt] becomes [lastSeen]. It's passed in rather than read from
  /// the clock here, so tests control it.
  factory DeviceStatus.fromJson(
    Map<String, Object?> json, {
    required DateTime receivedAt,
  }) {
    final battery = json.intField('bat', min: -1, max: 100);
    final sd = json.doubleField('sd');
    final time = json.intField('time', min: 0);
    return DeviceStatus(
      batteryPercent: battery < 0 ? null : battery,
      sdFreeGb: sd < 0 ? null : sd,
      isOnline: true,
      lastSeen: receivedAt,
      cameraOk: json.flagField('cam'),
      wifiOn: json.flagField('wifi'),
      streamClients: json.intField('cli', min: 0),
      serviceMode: json.flagField('awake'),
      errors: DeviceError.fromMask(json.intField('err', min: 0)),
      uptime: Duration(seconds: json.intField('up', min: 0)),
      eventCount: json.intField('ev', min: 0),
      motionDetected: json.flagField('pir'),
      wakeReason: WakeReason.fromCode(json.stringField('wake')),
      // 0 means the camera's clock isn't set (it loses it without power).
      deviceTime: time == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true),
    );
  }

  /// Null when unknown, e.g. when powered from a power bank.
  final int? batteryPercent;

  /// Null when unknown: the SD card sits in the camera module, which the
  /// main chip can't ask.
  final double? sdFreeGb;

  /// Connected right now; otherwise this is the last known status.
  final bool isOnline;
  final DateTime? lastSeen;

  final bool cameraOk;
  final bool wifiOn;

  /// Phones watching the video stream.
  final int streamClients;

  /// Kept awake by the app (`WAKE_UP`) instead of sleeping between events.
  final bool serviceMode;
  final Set<DeviceError> errors;
  final Duration uptime;

  /// Recordings made so far.
  final int eventCount;
  final bool motionDetected;
  final WakeReason wakeReason;

  /// The camera's clock, in UTC; null when it isn't set.
  final DateTime? deviceTime;

  static const int lowBatteryPercent = 20;

  bool get isLowBattery {
    final battery = batteryPercent;
    return (battery != null && battery < lowBatteryPercent) ||
        errors.contains(DeviceError.lowBattery);
  }

  bool get hasErrors => errors.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is DeviceStatus &&
      other.batteryPercent == batteryPercent &&
      other.sdFreeGb == sdFreeGb &&
      other.isOnline == isOnline &&
      other.lastSeen == lastSeen &&
      other.cameraOk == cameraOk &&
      other.wifiOn == wifiOn &&
      other.streamClients == streamClients &&
      other.serviceMode == serviceMode &&
      setEquals(other.errors, errors) &&
      other.uptime == uptime &&
      other.eventCount == eventCount &&
      other.motionDetected == motionDetected &&
      other.wakeReason == wakeReason &&
      other.deviceTime == deviceTime;

  @override
  int get hashCode => Object.hash(
    batteryPercent,
    sdFreeGb,
    isOnline,
    lastSeen,
    cameraOk,
    wifiOn,
    streamClients,
    serviceMode,
    Object.hashAllUnordered(errors),
    uptime,
    eventCount,
    motionDetected,
    wakeReason,
    deviceTime,
  );

  /// Note: like most `copyWith`s, this can't set a field back to null.
  DeviceStatus copyWith({
    int? batteryPercent,
    double? sdFreeGb,
    bool? isOnline,
    DateTime? lastSeen,
    bool? cameraOk,
    bool? wifiOn,
    int? streamClients,
    bool? serviceMode,
    Set<DeviceError>? errors,
    Duration? uptime,
    int? eventCount,
    bool? motionDetected,
    WakeReason? wakeReason,
    DateTime? deviceTime,
  }) => DeviceStatus(
    batteryPercent: batteryPercent ?? this.batteryPercent,
    sdFreeGb: sdFreeGb ?? this.sdFreeGb,
    isOnline: isOnline ?? this.isOnline,
    lastSeen: lastSeen ?? this.lastSeen,
    cameraOk: cameraOk ?? this.cameraOk,
    wifiOn: wifiOn ?? this.wifiOn,
    streamClients: streamClients ?? this.streamClients,
    serviceMode: serviceMode ?? this.serviceMode,
    errors: errors ?? this.errors,
    uptime: uptime ?? this.uptime,
    eventCount: eventCount ?? this.eventCount,
    motionDetected: motionDetected ?? this.motionDetected,
    wakeReason: wakeReason ?? this.wakeReason,
    deviceTime: deviceTime ?? this.deviceTime,
  );
}
