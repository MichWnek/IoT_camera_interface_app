import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:camera_trap_app/data/models/device_status.dart';

void main() {
  test('Two DeviceStatus objects with same values are equal', () {
    final status1 = const DeviceStatus(
      isOnline: true,
      batteryPercent: 80,
      sdFreeGb: 1.5,
      errors: {DeviceError.sdCard, DeviceError.wifi},
    );
    final status2 = const DeviceStatus(
      isOnline: true,
      batteryPercent: 80,
      sdFreeGb: 1.5,
      errors: {DeviceError.wifi, DeviceError.sdCard},
    );
    expect(status1, equals(status2));
    expect(status1.hashCode, status2.hashCode);
  });

  test('Two DeviceStatus objects with different values are not equal', () {
    final status1 = const DeviceStatus(
      isOnline: true,
      batteryPercent: 80,
      sdFreeGb: 1.5,
    );
    expect(status1, isNot(equals(status1.copyWith(isOnline: false))));
    expect(status1, isNot(equals(status1.copyWith(eventCount: 1))));
    expect(
      status1,
      isNot(equals(status1.copyWith(errors: {DeviceError.camera}))),
    );
  });

  test('CopyWith creates a new DeviceStatus with updated values', () {
    final status1 = const DeviceStatus(
      isOnline: true,
      batteryPercent: 80,
      sdFreeGb: 1.5,
    );
    final status2 = status1.copyWith(batteryPercent: 90);
    expect(status2.isOnline, equals(true));
    expect(status2.batteryPercent, equals(90));
    expect(status2.sdFreeGb, equals(1.5));
  });

  test('Battery percent bounds are respected', () {
    expect(
      () => DeviceStatus(isOnline: true, batteryPercent: 113, sdFreeGb: 2.0),
      throwsA(isA<AssertionError>()),
    );

    expect(
      () => DeviceStatus(isOnline: true, batteryPercent: -10, sdFreeGb: 2.0),
      throwsA(isA<AssertionError>()),
    );
  });

  test('Unknown battery and SD are allowed', () {
    const status = DeviceStatus();
    expect(status.batteryPercent, isNull);
    expect(status.sdFreeGb, isNull);
    expect(status.isLowBattery, isFalse);
  });

  test('isLowBattery returns true for batteryPercent < 20', () {
    expect(const DeviceStatus(batteryPercent: 19).isLowBattery, isTrue);
    expect(const DeviceStatus(batteryPercent: 20).isLowBattery, isFalse);
    expect(const DeviceStatus(batteryPercent: 21).isLowBattery, isFalse);
  });

  test('isLowBattery also follows the camera\'s low battery error', () {
    const status = DeviceStatus(errors: {DeviceError.lowBattery});
    expect(status.isLowBattery, isTrue);
  });

  group('fromJson', () {
    final receivedAt = DateTime(2026, 11, 25, 12);

    Map<String, Object?> decode(String json) =>
        jsonDecode(json) as Map<String, Object?>;

    test('parses every field of the example in app_integration.md §2', () {
      final status = DeviceStatus.fromJson(
        decode(
          '{"bat":-1,"sd":-1.00,"wifi":0,"cli":0,"cam":1,"awake":0,"err":0,'
          '"up":12,"ev":3,"pir":0,"wake":"pir","time":1764000000}',
        ),
        receivedAt: receivedAt,
      );

      expect(
        status,
        DeviceStatus(
          batteryPercent: null,
          sdFreeGb: null,
          isOnline: true,
          lastSeen: receivedAt,
          cameraOk: true,
          wifiOn: false,
          streamClients: 0,
          serviceMode: false,
          errors: const {},
          uptime: const Duration(seconds: 12),
          eventCount: 3,
          motionDetected: false,
          wakeReason: WakeReason.motion,
          deviceTime: DateTime.utc(2025, 11, 24, 16, 0),
        ),
      );
    });

    test('parses known values, the opposite of the example', () {
      final status = DeviceStatus.fromJson(
        decode(
          '{"bat":55,"sd":3.25,"wifi":1,"cli":2,"cam":0,"awake":1,"err":31,'
          '"up":3600,"ev":0,"pir":1,"wake":"adv","time":0}',
        ),
        receivedAt: receivedAt,
      );

      expect(status.batteryPercent, 55);
      expect(status.sdFreeGb, 3.25);
      expect(status.wifiOn, isTrue);
      expect(status.streamClients, 2);
      expect(status.cameraOk, isFalse);
      expect(status.serviceMode, isTrue);
      expect(status.errors, DeviceError.values.toSet());
      expect(status.uptime, const Duration(hours: 1));
      expect(status.motionDetected, isTrue);
      expect(status.wakeReason, WakeReason.periodic);
      expect(status.deviceTime, isNull, reason: '0 = clock not set');
    });

    test('decodes each error bit', () {
      expect(DeviceError.fromMask(5), {
        DeviceError.camera,
        DeviceError.lowBattery,
      });
      expect(DeviceError.fromMask(16), {DeviceError.pirStuck});
      expect(DeviceError.fromMask(0), isEmpty);
    });

    test('an unknown wake reason does not fail', () {
      expect(WakeReason.fromCode('solar'), WakeReason.unknown);
      expect(WakeReason.fromCode('boot'), WakeReason.powerOn);
      expect(WakeReason.fromCode('rearm'), WakeReason.rearm);
    });

    test('a missing field or a wrong type is a FormatException', () {
      const valid =
          '"sd":1.00,"wifi":0,"cli":0,"cam":1,"awake":0,"err":0,'
          '"up":12,"ev":3,"pir":0,"wake":"pir","time":0';

      expect(
        () => DeviceStatus.fromJson(decode('{$valid}'), receivedAt: receivedAt),
        throwsFormatException,
        reason: '"bat" missing',
      );
      expect(
        () => DeviceStatus.fromJson(
          decode('{"bat":"full",$valid}'),
          receivedAt: receivedAt,
        ),
        throwsFormatException,
      );
      expect(
        () => DeviceStatus.fromJson(
          decode('{"bat":150,$valid}'),
          receivedAt: receivedAt,
        ),
        throwsFormatException,
        reason: 'out of range',
      );
      expect(
        () => DeviceStatus.fromJson(
          decode('{"bat":50,${valid.replaceFirst('"cam":1', '"cam":2')}}'),
          receivedAt: receivedAt,
        ),
        throwsFormatException,
        reason: 'flags are 0 or 1',
      );
    });
  });
}
