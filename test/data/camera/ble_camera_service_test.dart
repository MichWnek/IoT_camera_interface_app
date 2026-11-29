import 'dart:async';
import 'dart:convert';

import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera/ble_camera_service.dart';
import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_ble_adapter.dart';
import '../../fakes/fake_camera_firmware.dart';

void main() {
  const cameraId = 'AA:BB:CC:DD:EE:FF';
  final now = DateTime.utc(2026, 11, 25, 12);
  final nowEpoch = now.millisecondsSinceEpoch ~/ 1000;

  late FakeBleAdapter adapter;
  late FakeCameraFirmware firmware;
  late BleCameraService service;

  setUp(() {
    adapter = FakeBleAdapter();
    firmware = FakeCameraFirmware(adapter);
    service = BleCameraService(
      adapter,
      commandTimeout: const Duration(milliseconds: 100),
      clock: () => now,
    );
  });

  group('connect', () {
    test(
      'subscribes to replies and status before sending any command',
      () async {
        final connection = await service.connect(cameraId);

        expect(adapter.calls.take(3), [
          'subscribe:${CameraProtocol.responseUuid}',
          'subscribe:${CameraProtocol.statusUuid}',
          'write:${CameraProtocol.commandUuid}',
        ]);
        await connection.close();
      },
    );

    test('sets the camera clock, then wakes it up', () async {
      final connection = await service.connect(cameraId);

      expect(firmware.commands, ['SET_TIME $nowEpoch', 'WAKE_UP']);
      await connection.close();
    });

    test('reads the status straight away', () async {
      final connection = await service.connect(cameraId);

      final status = connection.lastStatus!;
      expect(status.batteryPercent, isNull, reason: '"bat":-1 is unknown');
      expect(status.eventCount, 3);
      expect(status.lastSeen, now);
      await connection.close();
    });

    test(
      'rejects a device without the camera service, and disconnects',
      () async {
        adapter.services = const [
          BleServiceInfo(
            uuid: '0000180f-0000-1000-8000-00805f9b34fb',
            characteristics: [],
          ),
        ];

        await expectLater(
          service.connect(cameraId),
          throwsA(isA<NotACameraException>()),
        );
        expect(adapter.disconnectCalls, 1);
      },
    );

    test('fails, and disconnects, when the camera does not answer', () async {
      firmware.silent.add('WAKE_UP');

      await expectLater(
        service.connect(cameraId),
        throwsA(isA<TimeoutException>()),
      );
      expect(adapter.disconnectCalls, 1);
    });
  });

  group('commands', () {
    late BleCameraConnection connection;

    setUp(() async {
      connection = await service.connect(cameraId) as BleCameraConnection;
      firmware.commands.clear();
    });

    tearDown(() => connection.close());

    test('ping measures the round trip', () async {
      final rtt = await connection.ping();

      expect(firmware.commands, ['PING']);
      expect(rtt, isA<Duration>());
    });

    test('readConfig parses the reply', () async {
      expect(await connection.readConfig(), CameraConfig.defaults);
    });

    test('applyConfig sends whole numbers as ints and returns what the '
        'camera stored', () async {
      const config = CameraConfig(
        aiThreshold: 0.35000000000000003, // what a slider gives
        framesToCheck: 4,
        requiredHits: 2,
        recordSeconds: 20,
        cooldownSeconds: 60,
        wakeIntervalMinutes: 10,
        advertiseSeconds: 15,
      );

      final stored = await connection.applyConfig(config);

      expect(
        firmware.commands.single,
        'SET_CONFIG {"ai":0.35,"frames":4,"hits":2,"rec":20,"cool":60,'
        '"adv":10,"win":15}',
      );
      expect(stored, config);
    });

    test('a refused command throws with the camera\'s reason', () async {
      firmware.refuse['SET_CONFIG'] = 'hits must be 1..frames';

      await expectLater(
        connection.applyConfig(CameraConfig.defaults),
        throwsA(
          isA<CameraCommandException>()
              .having((e) => e.command, 'command', 'SET_CONFIG')
              .having((e) => e.message, 'message', 'hits must be 1..frames'),
        ),
      );
    });

    test('no reply times out', () async {
      firmware.silent.add('PING');

      await expectLater(connection.ping(), throwsA(isA<TimeoutException>()));
    });

    test('a reply to a different command is not taken as the answer', () async {
      firmware.silent.add('PING');
      final ping = connection.ping();
      firmware.reply('{"cmd":"GET_STATUS","ok":1}');

      await expectLater(ping, throwsA(isA<TimeoutException>()));
    });

    test('GET_EVENT is not an error although its last "ok" is 0', () async {
      final event = await connection.lastEvent();

      expect(event!.id, 4);
      expect(event.className, 'fox');
    });

    test('GET_EVENT with no event yet gives null', () async {
      firmware.eventJson = '"valid":0';

      expect(await connection.lastEvent(), isNull);
    });

    test('commands go one at a time, each after the previous reply', () async {
      firmware.silent.add('PING');
      final ping = connection.ping();
      final config = connection.readConfig();
      await Future<void>.delayed(Duration.zero);

      expect(firmware.commands, ['PING'], reason: 'waits for the reply');

      firmware.reply('{"cmd":"PING","ok":1}');
      await ping;
      await config;
      expect(firmware.commands, ['PING', 'GET_CONFIG']);
    });

    test('a timed-out command doesn\'t block the next one', () async {
      firmware.silent.add('PING');
      await expectLater(connection.ping(), throwsA(isA<TimeoutException>()));

      expect(await connection.readConfig(), CameraConfig.defaults);
    });

    test('sleep sends SLEEP and disconnects', () async {
      await connection.sleep();
      await pumpEventQueue();

      expect(firmware.commands, ['SLEEP']);
      expect(adapter.disconnectCalls, 1);
    });

    test('sleep doesn\'t wait for a slow disconnect', () async {
      final gate = adapter.disconnectGate = Completer<void>();

      // Would time out if sleep waited for the disconnect to finish.
      await connection.sleep().timeout(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(adapter.disconnectCalls, 1);

      gate.complete();
    });

    test('reboot doesn\'t wait for a slow disconnect', () async {
      final gate = adapter.disconnectGate = Completer<void>();

      await connection.reboot().timeout(const Duration(seconds: 1));
      expect(firmware.commands, ['REBOOT']);

      gate.complete();
    });

    test('enableWifi sends ENABLE_WIFI and returns how to connect', () async {
      final access = await connection.enableWifi();

      expect(firmware.commands, ['ENABLE_WIFI']);
      expect(access.ssid, 'CamTrap-A1B2');
      expect(access.password, 'camtrap123');
      expect(access.streamUri, Uri.parse('http://192.168.4.1:81/stream'));
    });

    test('enableWifi waits longer than other commands', () async {
      // The camera module powers on first, which takes seconds.
      firmware.silent.add('ENABLE_WIFI');
      final access = connection.enableWifi();
      await Future<void>.delayed(service.commandTimeout * 2);
      firmware.wifiOn = true;
      firmware.reply(
        '{"cmd":"ENABLE_WIFI","ok":1,"wifi":1,"mode":"ap",'
        '"ssid":"CamTrap-A1B2","pass":"camtrap123","ip":"192.168.4.1",'
        '"url":"http://192.168.4.1:81/stream"}',
      );

      expect((await access).ip, '192.168.4.1');
    });

    test('enableWifi throws with the camera\'s reason when refused', () async {
      firmware.refuse['ENABLE_WIFI'] = 'softAP start failed';

      await expectLater(
        connection.enableWifi(),
        throwsA(
          isA<CameraCommandException>()
              .having((e) => e.command, 'command', 'ENABLE_WIFI')
              .having((e) => e.message, 'message', 'softAP start failed'),
        ),
      );
    });

    test('enableWifi throws when the reply says Wi-Fi is off', () async {
      firmware.silent.add('ENABLE_WIFI');
      final access = connection.enableWifi();
      await Future<void>.delayed(Duration.zero);
      firmware.reply('{"cmd":"ENABLE_WIFI","ok":1,"wifi":0}');

      await expectLater(access, throwsA(isA<CameraCommandException>()));
    });

    test('disableWifi sends DISABLE_WIFI', () async {
      await connection.enableWifi();
      await connection.disableWifi();

      expect(firmware.commands, ['ENABLE_WIFI', 'DISABLE_WIFI']);
      expect(firmware.wifiOn, isFalse);
    });

    test('wifiInfo gives null while off, the access while on', () async {
      expect(await connection.wifiInfo(), isNull);

      final enabled = await connection.enableWifi();

      expect(await connection.wifiInfo(), enabled);
    });
  });

  group('notifications', () {
    late BleCameraConnection connection;

    setUp(() async {
      connection = await service.connect(cameraId) as BleCameraConnection;
    });

    tearDown(() => connection.close());

    test('status notifications become DeviceStatus', () async {
      final next = connection.status.first;
      firmware.sendStatus(
        '{"bat":15,"sd":2.50,"wifi":0,"cli":0,"cam":0,"awake":1,"err":5,'
        '"up":30,"ev":4,"pir":1,"wake":"adv","time":0}',
      );

      final status = await next;
      expect(status.batteryPercent, 15);
      expect(status.errors, {DeviceError.camera, DeviceError.lowBattery});
      expect(status.wakeReason, WakeReason.periodic);
      expect(connection.lastStatus, status);
    });

    test('an unreadable status is skipped, not fatal', () async {
      final next = connection.status.first;
      firmware.sendStatus('{"bat":"lots"}');
      firmware.sendStatus();

      expect((await next).eventCount, 3);
    });

    test('EVENT notifications become CameraEvents', () async {
      final next = connection.events.first;
      firmware.sendEvent();

      final event = await next;
      expect(event, isA<CameraEvent>());
      expect(event.isAnimal, isTrue);
      expect(event.scorePercent, 87);
    });

    test('an EVENT is not mistaken for a reply', () async {
      firmware.silent.add('TRIGGER');
      final trigger = connection.trigger();
      firmware.sendEvent();

      await expectLater(trigger, throwsA(isA<TimeoutException>()));
    });
  });

  group('connection loss', () {
    test('completes lost, and fails the command in flight', () async {
      final connection = await service.connect(cameraId);
      firmware.silent.add('PING');
      final ping = connection.ping();

      adapter.loseConnection();

      await expectLater(ping, throwsA(isA<CameraDisconnectedException>()));
      await expectLater(connection.lost, completes);
      await connection.close();
    });

    test('closing on purpose is not reported as lost', () async {
      final connection = await service.connect(cameraId);
      var lost = false;
      unawaited(connection.lost.then((_) => lost = true));

      await connection.close();
      await Future<void>.delayed(Duration.zero);

      expect(lost, isFalse);
      expect(adapter.disconnectCalls, 1);
    });

    test('commands after closing fail straight away', () async {
      final connection = await service.connect(cameraId);
      await connection.close();

      await expectLater(
        connection.ping(),
        throwsA(isA<CameraDisconnectedException>()),
      );
    });
  });

  group('search', () {
    test('scans for the camera service only', () async {
      final search = service.search(cameraId).listen((_) {});
      await Future<void>.delayed(Duration.zero);

      expect(adapter.lastScanServices, [CameraProtocol.serviceUuid]);
      await search.cancel();
    });

    test('emits once the camera is found, and stops scanning', () async {
      final found = service.search(cameraId).toList();
      await Future<void>.delayed(Duration.zero);

      adapter.scanController.add([
        const BleScanResult(id: 'other', name: 'CT-0001', rssi: -50),
      ]);
      adapter.scanController.add([
        const BleScanResult(id: 'other', name: 'CT-0001', rssi: -50),
        const BleScanResult(id: cameraId, name: 'CT-ABCD', rssi: -60),
      ]);

      expect(await found, hasLength(1));
      expect(adapter.scanCancelled, isTrue);
    });

    test('ends without finding it when the scan times out', () async {
      final found = service.search(cameraId).toList();
      await Future<void>.delayed(Duration.zero);

      await adapter.finishScan();

      expect(await found, isEmpty);
    });
  });

  test('protocol decode rejects anything but a JSON object', () {
    expect(
      () => CameraProtocol.decode(utf8.encode('[1,2]')),
      throwsFormatException,
    );
    expect(
      () => CameraProtocol.decode(utf8.encode('{"cmd":')),
      throwsFormatException,
    );
  });
}
