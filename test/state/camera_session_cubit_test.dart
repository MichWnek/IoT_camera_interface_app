import 'dart:async';

import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera/ble_camera_service.dart';
import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_ble_adapter.dart';
import '../fakes/fake_camera_firmware.dart';

void main() {
  const cameraId = 'cam';
  const event = CameraEvent(
    id: 7,
    isAnimal: true,
    scorePercent: 90,
    className: 'deer',
    hits: 3,
    framesChecked: 3,
    framesRecorded: 30,
    duration: Duration(seconds: 10),
  );

  FakeCameraService service({
    bool failSearch = false,
    bool failConnect = false,
    bool unreachable = false,
    CameraEvent? lastEvent,
    Duration delay = Duration.zero,
  }) => FakeCameraService(
    delay: delay,
    statusInterval: const Duration(hours: 1), // no ticks unless a test wants
    failSearch: failSearch,
    failConnect: failConnect,
    unreachable: unreachable ? {cameraId} : const {},
    lastEvent: lastEvent,
    config: CameraConfig.defaults.copyWith(recordSeconds: 20),
  );

  /// Collects the phases the cubit goes through.
  List<SessionPhase> phasesOf(CameraSessionCubit cubit) {
    final phases = <SessionPhase>[];
    cubit.stream.listen((s) {
      if (phases.isEmpty || phases.last != s.phase) phases.add(s.phase);
    });
    return phases;
  }

  test('starts idle', () {
    expect(
      CameraSessionCubit(service(), cameraId).state.phase,
      SessionPhase.idle,
    );
  });

  test('connect searches, connects, and reads status, config and last '
      'event', () async {
    final cubit = CameraSessionCubit(service(lastEvent: event), cameraId);
    final phases = phasesOf(cubit);

    await cubit.connect();
    await Future<void>.delayed(Duration.zero); // stream delivers the last one

    expect(phases, [
      SessionPhase.searching,
      SessionPhase.connecting,
      SessionPhase.connected,
    ]);
    expect(cubit.state.status!.isOnline, isTrue);
    expect(cubit.state.config!.recordSeconds, 20);
    expect(cubit.state.lastEvent, event);
    expect(cubit.state.liveEventCount, 0, reason: 'not a new detection');
    await cubit.close();
  });

  test('a camera that is not found fails with advice to wake it', () async {
    final cubit = CameraSessionCubit(service(unreachable: true), cameraId);

    await cubit.connect();

    expect(cubit.state.phase, SessionPhase.failed);
    expect(cubit.state.message, CameraSessionCubit.notFoundMessage);
    await cubit.close();
  });

  test('a failed search says to check Bluetooth', () async {
    final cubit = CameraSessionCubit(service(failSearch: true), cameraId);

    await cubit.connect();

    expect(cubit.state.message, CameraSessionCubit.searchFailedMessage);
    await cubit.close();
  });

  test('a failed connection fails with a message', () async {
    final cubit = CameraSessionCubit(service(failConnect: true), cameraId);

    await cubit.connect();

    expect(cubit.state.phase, SessionPhase.failed);
    expect(cubit.state.message, CameraSessionCubit.connectFailedMessage);
    await cubit.close();
  });

  test('status updates arrive while connected', () async {
    final fake = FakeCameraService(
      delay: Duration.zero,
      statusInterval: const Duration(milliseconds: 5),
    );
    final cubit = CameraSessionCubit(fake, cameraId);
    await cubit.connect();
    final before = cubit.state.status!.batteryPercent!;

    await cubit.stream.firstWhere(
      (s) => s.status?.batteryPercent == before - 1,
    );
    await cubit.close();
  });

  test('losing the connection fails with "Connection lost" and keeps the '
      'config', () async {
    final fake = service();
    final cubit = CameraSessionCubit(fake, cameraId);
    await cubit.connect();

    await fake.connections.last.loseConnection();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.phase, SessionPhase.failed);
    expect(cubit.state.message, CameraSessionCubit.lostMessage);
    expect(cubit.state.status, isNull, reason: 'no longer live');
    expect(cubit.state.config, isNotNull);
    await cubit.close();
  });

  test('cancel stops searching and ends idle', () async {
    final cubit = CameraSessionCubit(
      service(delay: const Duration(milliseconds: 50)),
      cameraId,
    );

    final connecting = cubit.connect();
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.phase, SessionPhase.searching);

    await cubit.cancel();
    await connecting;
    // Wait past the fake's delay: the old attempt must not come back.
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(cubit.state.phase, SessionPhase.idle);
    await cubit.close();
  });

  test('sleep ends idle with a message, not as a lost connection', () async {
    final fake = service();
    final cubit = CameraSessionCubit(fake, cameraId);
    await cubit.connect();

    await cubit.sleep();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.phase, SessionPhase.idle);
    expect(cubit.state.message, contains('sleep'));
    expect(fake.connections.last.closed, isTrue);
    await cubit.close();
  });

  test('sleep goes idle without waiting for a slow disconnect', () async {
    // The real BLE stack over a fake adapter: the fake service's disconnect
    // is instant, so it couldn't show the wait.
    final adapter = FakeBleAdapter();
    FakeCameraFirmware(adapter);
    final cubit = CameraSessionCubit(BleCameraService(adapter), cameraId);

    final connecting = cubit.connect();
    await pumpEventQueue();
    adapter.scanController.add(const [
      BleScanResult(id: cameraId, name: 'CT-0001', rssi: -50),
    ]);
    await connecting;
    expect(cubit.state.phase, SessionPhase.connected);

    final gate = adapter.disconnectGate = Completer<void>();
    await cubit.sleep().timeout(const Duration(seconds: 1));

    expect(cubit.state.phase, SessionPhase.idle);
    expect(cubit.state.message, contains('sleep'));
    gate.complete();
    await cubit.close();
  });

  test(
    'applyConfig returns what the camera stored and updates the state',
    () async {
      final cubit = CameraSessionCubit(service(), cameraId);
      await cubit.connect();
      final next = CameraConfig.defaults.copyWith(cooldownSeconds: 60);

      expect(await cubit.applyConfig(next), next);
      expect(cubit.state.config, next);
      await cubit.close();
    },
  );

  test('commands while not connected throw', () async {
    final cubit = CameraSessionCubit(service(), cameraId);

    await expectLater(
      cubit.ping(),
      throwsA(isA<CameraDisconnectedException>()),
    );
    await expectLater(
      cubit.enableWifi(),
      throwsA(isA<CameraDisconnectedException>()),
    );
    await expectLater(
      cubit.disableWifi(),
      throwsA(isA<CameraDisconnectedException>()),
    );
    await cubit.close();
  });

  test('enableWifi and disableWifi go to the camera', () async {
    final fake = service();
    final cubit = CameraSessionCubit(fake, cameraId);
    await cubit.connect();

    expect(await cubit.enableWifi(), FakeCameraService.wifi);
    await cubit.disableWifi();

    expect(fake.connections.single.commands, ['ENABLE_WIFI', 'DISABLE_WIFI']);
    await cubit.close();
  });

  group('detection', () {
    test('trigger marks the camera busy until the result arrives', () async {
      final cubit = CameraSessionCubit(service(), cameraId);
      await cubit.connect();

      await cubit.trigger();
      expect(cubit.state.detecting, isTrue);
      expect(cubit.state.canCommand, isFalse);

      // The fake reports a fox right after the trigger.
      await cubit.stream.firstWhere((s) => s.lastEvent != null);

      expect(cubit.state.detecting, isFalse);
      expect(cubit.state.canCommand, isTrue);
      expect(cubit.state.lastEvent!.className, 'fox');
      expect(cubit.state.liveEventCount, 1);
      await cubit.close();
    });

    test('stops waiting when no result comes', () async {
      final cubit = CameraSessionCubit(
        service(),
        cameraId,
        detectionTimeout: const Duration(milliseconds: 20),
      );
      await cubit.connect();

      await cubit.trigger();
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(cubit.state.detecting, isFalse);
      await cubit.close();
    });

    test('a detection the camera reports by itself counts as new', () async {
      final fake = service();
      final cubit = CameraSessionCubit(fake, cameraId);
      await cubit.connect();

      fake.connections.last.detect(event);
      fake.connections.last.detect(event);
      await Future<void>.delayed(Duration.zero);

      expect(cubit.state.liveEventCount, 2);
      await cubit.close();
    });
  });

  test('closing disconnects', () async {
    final fake = service();
    final cubit = CameraSessionCubit(fake, cameraId);
    await cubit.connect();

    await cubit.close();

    expect(fake.connections.last.closed, isTrue);
  });

  test('closing while searching does not connect afterwards', () async {
    final fake = service(delay: const Duration(milliseconds: 20));
    final cubit = CameraSessionCubit(fake, cameraId);

    unawaited(cubit.connect());
    await Future<void>.delayed(Duration.zero);
    await cubit.close();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(fake.connections, isEmpty);
  });
}
