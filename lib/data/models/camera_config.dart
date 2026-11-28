import 'package:camera_trap_app/data/models/json_fields.dart';
import 'package:flutter/foundation.dart';

/// Settings stored on the camera (CONFIG characteristic, `SET_CONFIG`).
///
/// The motion sensor's sensitivity isn't here: on the HC-SR501 it's set with
/// a potentiometer, not in software.
@immutable
class CameraConfig {
  const CameraConfig({
    required this.aiThreshold,
    required this.framesToCheck,
    required this.requiredHits,
    required this.recordSeconds,
    required this.cooldownSeconds,
    required this.wakeIntervalMinutes,
    required this.advertiseSeconds,
  }) : assert(
         aiThreshold >= minAiThreshold && aiThreshold <= maxAiThreshold,
         'aiThreshold must be between 0 and 1',
       ),
       assert(
         framesToCheck >= minFrames && framesToCheck <= maxFrames,
         'framesToCheck must be 1–10',
       ),
       assert(
         requiredHits >= minRequiredHits && requiredHits <= framesToCheck,
         'requiredHits must be 1–framesToCheck',
       ),
       assert(
         recordSeconds >= minRecordSeconds && recordSeconds <= maxRecordSeconds,
         'recordSeconds must be 1–60',
       ),
       assert(
         cooldownSeconds >= minCooldownSeconds &&
             cooldownSeconds <= maxCooldownSeconds,
         'cooldownSeconds must be 0–3600',
       ),
       assert(
         wakeIntervalMinutes >= minWakeIntervalMinutes &&
             wakeIntervalMinutes <= maxWakeIntervalMinutes,
         'wakeIntervalMinutes must be 0–1440',
       ),
       assert(
         advertiseSeconds >= minAdvertiseSeconds &&
             advertiseSeconds <= maxAdvertiseSeconds,
         'advertiseSeconds must be 2–120',
       );

  /// Parses the camera's JSON, e.g.
  /// `{"ai":0.60,"frames":3,"hits":1,"rec":10,"cool":5,"adv":5,"win":8}`.
  /// Other fields (like `cmd` and `ok` in a reply) are ignored.
  factory CameraConfig.fromJson(Map<String, Object?> json) {
    final frames = json.intField('frames', min: minFrames, max: maxFrames);
    return CameraConfig(
      aiThreshold: json.doubleField(
        'ai',
        min: minAiThreshold,
        max: maxAiThreshold,
      ),
      framesToCheck: frames,
      requiredHits: json.intField('hits', min: minRequiredHits, max: frames),
      recordSeconds: json.intField(
        'rec',
        min: minRecordSeconds,
        max: maxRecordSeconds,
      ),
      cooldownSeconds: json.intField(
        'cool',
        min: minCooldownSeconds,
        max: maxCooldownSeconds,
      ),
      wakeIntervalMinutes: json.intField(
        'adv',
        min: minWakeIntervalMinutes,
        max: maxWakeIntervalMinutes,
      ),
      advertiseSeconds: json.intField(
        'win',
        min: minAdvertiseSeconds,
        max: maxAdvertiseSeconds,
      ),
    );
  }

  // Allowed ranges: the same ones the firmware checks (app_integration.md §3).
  static const minAiThreshold = 0.0;
  static const maxAiThreshold = 1.0;
  static const minFrames = 1;
  static const maxFrames = 10;
  static const minRequiredHits = 1; // the maximum is framesToCheck
  static const minRecordSeconds = 1;
  static const maxRecordSeconds = 60; // RECORD_MAX_S in the firmware
  static const minCooldownSeconds = 0;
  static const maxCooldownSeconds = 3600;
  static const minWakeIntervalMinutes = 0;
  static const maxWakeIntervalMinutes = 1440;
  static const minAdvertiseSeconds = 2;
  static const maxAdvertiseSeconds = 120;

  /// The firmware's defaults (`config.h`), shown until the camera's own
  /// configuration has been read.
  static const defaults = CameraConfig(
    aiThreshold: 0.6,
    framesToCheck: 3,
    requiredHits: 1,
    recordSeconds: 10,
    cooldownSeconds: 5,
    wakeIntervalMinutes: 5,
    advertiseSeconds: 8,
  );

  /// Minimum AI confidence (0–1) for a frame to count as an animal. `ai`.
  final double aiThreshold;

  /// Frames classified after the motion sensor fires. `frames`.
  final int framesToCheck;

  /// How many of those must show an animal to start recording. `hits`.
  final int requiredHits;

  /// Recording length; longer while motion continues. `rec`.
  final int recordSeconds;

  /// After an event, motion doesn't wake the camera for this long. `cool`.
  final int cooldownSeconds;

  /// How often the camera wakes up so the app can connect; 0 = never, then
  /// only motion wakes it. `adv`.
  final int wakeIntervalMinutes;

  /// How long it stays connectable after waking up. `win`.
  final int advertiseSeconds;

  bool get wakesPeriodically => wakeIntervalMinutes > 0;

  /// The firmware keeps [aiThreshold] with 2 decimals.
  int get _aiHundredths => (aiThreshold * 100).round();

  /// For `SET_CONFIG`.
  ///
  /// - Whole-number fields stay `int`s: the firmware silently skips a field
  ///   sent as `3.0` and still replies "ok".
  /// - [aiThreshold] is sent with 2 decimals, what the firmware keeps.
  Map<String, Object> toJson() => {
    'ai': _aiHundredths / 100,
    'frames': framesToCheck,
    'hits': requiredHits,
    'rec': recordSeconds,
    'cool': cooldownSeconds,
    'adv': wakeIntervalMinutes,
    'win': advertiseSeconds,
  };

  /// [aiThreshold] is compared at the camera's precision, so a value read
  /// back from the camera (0.35) equals the slider value that was sent
  /// (0.35000000000000003). Otherwise the screen would show unsaved changes
  /// forever.
  @override
  bool operator ==(Object other) =>
      other is CameraConfig &&
      other._aiHundredths == _aiHundredths &&
      other.framesToCheck == framesToCheck &&
      other.requiredHits == requiredHits &&
      other.recordSeconds == recordSeconds &&
      other.cooldownSeconds == cooldownSeconds &&
      other.wakeIntervalMinutes == wakeIntervalMinutes &&
      other.advertiseSeconds == advertiseSeconds;

  @override
  int get hashCode => Object.hash(
    _aiHundredths,
    framesToCheck,
    requiredHits,
    recordSeconds,
    cooldownSeconds,
    wakeIntervalMinutes,
    advertiseSeconds,
  );

  /// Lowering [framesToCheck] below [requiredHits] fails the assert; lower
  /// both together.
  CameraConfig copyWith({
    double? aiThreshold,
    int? framesToCheck,
    int? requiredHits,
    int? recordSeconds,
    int? cooldownSeconds,
    int? wakeIntervalMinutes,
    int? advertiseSeconds,
  }) => CameraConfig(
    aiThreshold: aiThreshold ?? this.aiThreshold,
    framesToCheck: framesToCheck ?? this.framesToCheck,
    requiredHits: requiredHits ?? this.requiredHits,
    recordSeconds: recordSeconds ?? this.recordSeconds,
    cooldownSeconds: cooldownSeconds ?? this.cooldownSeconds,
    wakeIntervalMinutes: wakeIntervalMinutes ?? this.wakeIntervalMinutes,
    advertiseSeconds: advertiseSeconds ?? this.advertiseSeconds,
  );
}
