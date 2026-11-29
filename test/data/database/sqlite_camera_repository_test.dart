import 'package:camera_trap_app/data/database/app_database.dart';
import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:camera_trap_app/data/database/sqlite_camera_repository.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Every field differs from [CameraConfig.defaults], so a passing round trip
/// shows that all of them are stored.
const customConfig = CameraConfig(
  aiThreshold: 0.65,
  framesToCheck: 5,
  requiredHits: 2,
  recordSeconds: 20,
  cooldownSeconds: 30,
  wakeIntervalMinutes: 15,
  advertiseSeconds: 10,
);

void main() {
  sqfliteFfiInit();

  late AppDatabase db;
  late SqliteCameraRepository repository;

  setUp(() async {
    db = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
    repository = SqliteCameraRepository(CameraDatabaseRepository(db));
  });

  tearDown(() async {
    await db.close();
  });

  final north = CameraTrap(
    id: 'AA:BB:CC:DD:EE:01',
    name: 'North',
    bleMac: 'AA:BB:CC:DD:EE:01',
  );
  final south = CameraTrap(
    id: 'AA:BB:CC:DD:EE:02',
    name: 'South',
    bleMac: 'AA:BB:CC:DD:EE:02',
  );

  test('starts empty', () async {
    expect(await repository.loadCameras(), isEmpty);
  });

  test('a saved camera loads back with its status and config', () async {
    final camera = north.copyWith(
      // Battery and SD space unknown, as the firmware usually reports them.
      status: DeviceStatus(
        lastSeen: DateTime.fromMillisecondsSinceEpoch(1764000000000),
        errors: const {DeviceError.lowBattery},
        eventCount: 3,
      ),
      config: customConfig,
    );

    await repository.saveCamera(camera);

    expect(await repository.loadCameras(), [camera]);
  });

  test('saving with the same id replaces the camera', () async {
    await repository.saveCamera(north);

    await repository.saveCamera(north.copyWith(name: 'North ridge'));

    final cameras = await repository.loadCameras();
    expect(cameras.map((c) => c.name), ['North ridge']);
  });

  test('saving a camera without config keeps the stored config', () async {
    await repository.saveCamera(north.copyWith(config: customConfig));

    // A fresh CameraTrap with the same id and no config: as if the config
    // hasn't been read since the app started.
    await repository.saveCamera(
      CameraTrap(id: north.id, name: 'North ridge', bleMac: north.bleMac),
    );

    final loaded = (await repository.loadCameras()).single;
    expect(loaded.name, 'North ridge');
    expect(loaded.config, customConfig);
  });

  test('a stored location loads back', () async {
    final camera = north.copyWith(
      location: CameraLocation(
        latitude: 50.0647,
        longitude: 19.9450,
        // Whole milliseconds: that's what the database keeps.
        updatedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
      ),
    );

    await repository.saveCamera(camera);

    expect(await repository.loadCameras(), [camera]);
  });

  test('saving a camera without location keeps the stored one', () async {
    const location = CameraLocation(latitude: 50.0647, longitude: 19.9450);
    await repository.saveCamera(north.copyWith(location: location));

    // A status update from a session that knows nothing about the location.
    await repository.saveCamera(
      CameraTrap(
        id: north.id,
        name: north.name,
        bleMac: north.bleMac,
        status: const DeviceStatus(batteryPercent: 40),
      ),
    );

    final loaded = (await repository.loadCameras()).single;
    expect(loaded.status?.batteryPercent, 40);
    expect(loaded.location, location);
  });

  test('deleting removes only that camera', () async {
    await repository.saveCamera(north);
    await repository.saveCamera(south);

    await repository.deleteCamera(north.id);

    expect(await repository.loadCameras(), [south]);
  });

  test('a different camera with the same BLE address is rejected', () async {
    await repository.saveCamera(north);

    await expectLater(
      repository.saveCamera(south.copyWith(bleMac: north.bleMac)),
      throwsA(isA<DuplicateBleMacException>()),
    );
  });
}
