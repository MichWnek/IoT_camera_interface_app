import 'dart:async';

import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fastTick = Duration(milliseconds: 1);

  test('sample cameras have unique ids and only last known status', () {
    final cameras = FakeCameraService.sampleCameras();

    expect(cameras.map((c) => c.name), ['Camera 1', 'Camera 2', 'Camera 3']);
    expect(cameras.map((c) => c.id).toSet(), hasLength(3));
    expect(cameras.every((c) => c.status?.isOnline != true), isTrue);
  });

  test('search finds a camera, but not an unreachable one', () async {
    final service = FakeCameraService(delay: Duration.zero, unreachable: {'b'});

    expect(await service.search('a').toList(), hasLength(1));
    expect(await service.search('b').toList(), isEmpty);
  });

  test('search fails when set to', () async {
    final service = FakeCameraService(delay: Duration.zero, failSearch: true);

    await expectLater(service.search('a').toList(), throwsException);
  });

  test('connect fails when set to', () async {
    final service = FakeCameraService(delay: Duration.zero, failConnect: true);

    await expectLater(service.connect('a'), throwsException);
  });

  test('a connection starts online, then loses 1% per tick', () async {
    final service = FakeCameraService(
      delay: Duration.zero,
      statusInterval: fastTick,
      status: const DeviceStatus(batteryPercent: 67),
    );
    final connection = await service.connect('a');

    expect(connection.lastStatus!.isOnline, isTrue);
    final first3 = await connection.status.take(3).toList();
    expect(first3.map((s) => s.batteryPercent), [66, 65, 64]);
    await connection.close();
  });

  test('battery stops at 0% instead of going negative', () async {
    final service = FakeCameraService(
      delay: Duration.zero,
      statusInterval: fastTick,
      status: const DeviceStatus(batteryPercent: 1),
    );
    final connection = await service.connect('a');

    final two = await connection.status.take(2).toList();
    expect(two.map((s) => s.batteryPercent), [0, 0]);
    await connection.close();
  });

  test('ping takes the ping delay', () async {
    final service = FakeCameraService(
      delay: Duration.zero,
      pingDelay: const Duration(milliseconds: 50),
    );
    final connection = await service.connect('a');

    expect(
      await connection.ping(),
      greaterThanOrEqualTo(const Duration(milliseconds: 50)),
    );
    await connection.close();
  });

  test('applyConfig stores the config, or is refused when set to', () async {
    final config = CameraConfig.defaults.copyWith(recordSeconds: 30);
    final ok = await FakeCameraService(delay: Duration.zero).connect('a');

    expect(await ok.applyConfig(config), config);
    expect(await ok.readConfig(), config);
    await ok.close();

    final refusing = await FakeCameraService(
      delay: Duration.zero,
      failApply: true,
    ).connect('a');
    await expectLater(
      refusing.applyConfig(config),
      throwsA(isA<CameraCommandException>()),
    );
    await refusing.close();
  });

  test('trigger reports a detection after the delay', () async {
    final service = FakeCameraService(delay: const Duration(milliseconds: 1));
    final connection = await service.connect('a');
    final event = connection.events.first;

    await connection.trigger();

    expect((await event).isAnimal, isTrue);
    expect(await connection.lastEvent(), await event);
    await connection.close();
  });

  test('enableWifi turns Wi-Fi on in the status, disableWifi off', () async {
    final service = FakeCameraService(delay: Duration.zero);
    final connection = await service.connect('a');
    final statuses = <DeviceStatus>[];
    final subscription = connection.status.listen(statuses.add);

    expect(await connection.enableWifi(), FakeCameraService.wifi);
    expect(await connection.wifiInfo(), FakeCameraService.wifi);
    await connection.disableWifi();
    expect(await connection.wifiInfo(), isNull);

    await pumpEventQueue();
    expect(statuses.map((s) => s.wifiOn), [true, false]);
    expect(service.connections.last.commands, ['ENABLE_WIFI', 'DISABLE_WIFI']);
    await subscription.cancel();
    await connection.close();
  });

  test('enableWifi is refused when set to', () async {
    final connection = await FakeCameraService(
      delay: Duration.zero,
      failWifi: true,
    ).connect('a');

    await expectLater(
      connection.enableWifi(),
      throwsA(isA<CameraCommandException>()),
    );
    expect(await connection.wifiInfo(), isNull);
    await connection.close();
  });

  test('commands after closing fail', () async {
    final connection = await FakeCameraService(delay: Duration.zero)
        .connect('a');
    await connection.close();

    await expectLater(
      connection.ping(),
      throwsA(isA<CameraDisconnectedException>()),
    );
  });

  test('loseConnection completes lost', () async {
    final service = FakeCameraService(delay: Duration.zero);
    await service.connect('a');

    unawaited(service.connections.last.loseConnection());

    await expectLater(service.connections.last.lost, completes);
  });
}
