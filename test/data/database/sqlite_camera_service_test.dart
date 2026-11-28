import 'dart:async';

import 'package:camera_trap_app/data/database/app_database.dart';
import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:camera_trap_app/data/database/sqlite_camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;
  late SqliteCameraService service;

  setUp(() async {
    db = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
    service = SqliteCameraService(CameraDatabaseRepository(db));
  });

  tearDown(() async {
    await db.close();
  });

  test('starts with an empty camera list', () async {
    expect(await service.loadCameras(), isEmpty);
  });

  test('addCamera persists camera and normalizes name and MAC', () async {
    final added = await service.addCamera(
      name: '  North Clearing  ',
      bleMac: ' aa:bb:cc:dd:ee:01 ',
    );

    expect(added.name, 'North Clearing');
    expect(added.bleMac, 'AA:BB:CC:DD:EE:01');
    expect(added.status, isNull);

    final loaded = await service.loadCameras();
    expect(loaded, [added]);
  });

  test('addCamera rejects duplicate BLE MAC addresses', () async {
    await service.addCamera(name: 'First', bleMac: '00:11:22:33:44:01');

    await expectLater(
      service.addCamera(name: 'Second', bleMac: '00:11:22:33:44:01'),
      throwsA(isA<DuplicateBleMacException>()),
    );
    expect((await service.loadCameras()).length, 1);
  });

  test('loadConfig returns defaults before applyConfig and saved after', () async {
    final camera = await service.addCamera(
      name: 'Stream Trap',
      bleMac: '00:11:22:33:44:02',
    );

    expect(await service.loadConfig(camera.id), CameraConfig.defaults);

    const custom = CameraConfig(aiThreshold: 0.75, pirThreshold: 2.1);
    await service.applyConfig(camera.id, custom);

    expect(await service.loadConfig(camera.id), custom);
  });

  test('applyConfig throws for an unknown camera id', () async {
    await expectLater(
      service.applyConfig('missing-id', CameraConfig.defaults),
      throwsA(isA<StateError>()),
    );
  });

  test('ping reports timeout and watchStatus emits nothing without BLE', () async {
    await expectLater(service.ping('any'), throwsA(isA<TimeoutException>()));
    expect(service.watchStatus('any'), emitsDone);
  });
}
