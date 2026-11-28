import 'dart:convert';

import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, Object?> decode(String json) =>
      jsonDecode(json) as Map<String, Object?>;

  const custom = CameraConfig(
    aiThreshold: 0.75,
    framesToCheck: 5,
    requiredHits: 2,
    recordSeconds: 30,
    cooldownSeconds: 120,
    wakeIntervalMinutes: 15,
    advertiseSeconds: 20,
  );

  test('parses the firmware\'s format', () {
    final config = CameraConfig.fromJson(
      decode(
        '{"ai":0.75,"frames":5,"hits":2,"rec":30,"cool":120,"adv":15,"win":20}',
      ),
    );

    expect(config, custom);
    expect(config.aiThreshold, 0.75);
    expect(config.framesToCheck, 5);
    expect(config.requiredHits, 2);
    expect(config.recordSeconds, 30);
    expect(config.cooldownSeconds, 120);
    expect(config.wakeIntervalMinutes, 15);
    expect(config.advertiseSeconds, 20);
  });

  test('ignores other fields, e.g. in a command reply', () {
    final config = CameraConfig.fromJson(
      decode(
        '{"cmd":"GET_CONFIG","ok":1,"ai":0.60,"frames":3,"hits":1,"rec":10,'
        '"cool":5,"adv":5,"win":8}',
      ),
    );
    expect(config, CameraConfig.defaults);
  });

  test('round trip: fromJson(toJson()) gives the same config', () {
    expect(CameraConfig.fromJson(custom.toJson()), custom);
    expect(
      CameraConfig.fromJson(CameraConfig.defaults.toJson()),
      CameraConfig.defaults,
    );
  });

  test('toJson keeps whole numbers as ints, the firmware skips 3.0', () {
    final json = custom.toJson();
    for (final key in ['frames', 'hits', 'rec', 'cool', 'adv', 'win']) {
      expect(json[key], isA<int>(), reason: key);
    }
    expect(json['ai'], isA<double>());
  });

  test('toJson sends the AI threshold with 2 decimals, like the camera '
      'keeps it', () {
    final slider = custom.copyWith(aiThreshold: 0.35000000000000003);
    expect(slider.toJson()['ai'], 0.35);
    expect(jsonEncode(slider.toJson()), contains('"ai":0.35,'));
  });

  test('a threshold equal at 2 decimals counts as the same config', () {
    expect(
      custom.copyWith(aiThreshold: 0.35000000000000003),
      custom.copyWith(aiThreshold: 0.35),
    );
    expect(
      custom.copyWith(aiThreshold: 0.35),
      isNot(custom.copyWith(aiThreshold: 0.36)),
    );
  });

  test('out of range values from the camera are a FormatException', () {
    const valid = '"ai":0.5,"hits":1,"rec":10,"cool":5,"adv":5,"win":8';
    expect(
      () => CameraConfig.fromJson(decode('{"frames":11,$valid}')),
      throwsFormatException,
    );
    expect(
      () => CameraConfig.fromJson(decode('{"frames":0,$valid}')),
      throwsFormatException,
    );
    expect(
      () => CameraConfig.fromJson(
        decode(
          '{"ai":1.5,"frames":3,"hits":1,"rec":10,"cool":5,"adv":5,"win":8}',
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => CameraConfig.fromJson(
        decode(
          '{"ai":0.5,"frames":3,"hits":1,"rec":10,"cool":5,"adv":5,"win":1}',
        ),
      ),
      throwsFormatException,
    );
  });

  test('more required hits than frames is a FormatException', () {
    expect(
      () => CameraConfig.fromJson(
        decode(
          '{"ai":0.5,"frames":2,"hits":3,"rec":10,"cool":5,"adv":5,"win":8}',
        ),
      ),
      throwsFormatException,
    );
  });

  test('a fractional whole-number field is a FormatException', () {
    expect(
      () => CameraConfig.fromJson(
        decode(
          '{"ai":0.5,"frames":2.5,"hits":1,"rec":10,"cool":5,"adv":5,"win":8}',
        ),
      ),
      throwsFormatException,
    );
  });

  test('the constructor checks the ranges in debug builds', () {
    expect(
      () => CameraConfig.defaults.copyWith(framesToCheck: 1, requiredHits: 2),
      throwsA(isA<AssertionError>()),
    );
    expect(
      () => CameraConfig.defaults.copyWith(recordSeconds: 61),
      throwsA(isA<AssertionError>()),
    );
  });
}
