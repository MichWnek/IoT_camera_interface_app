import 'package:camera_trap_app/data/database/app_database.dart';
import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:camera_trap_app/data/database/camera_record.dart';
import 'package:camera_trap_app/data/database/sqlite_settings_repository.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/data/models/theme_preference.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:camera_trap_app/data/database/database_schema.dart';

import 'dart:io';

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
  late CameraDatabaseRepository cameraRepo;
  late SqliteSettingsRepository settingsRepo;

  setUp(() async {
    db = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
    cameraRepo = CameraDatabaseRepository(db);
    settingsRepo = SqliteSettingsRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('CameraDatabaseRepository', () {
    test(
      'upserts and reads a full camera record with config and GPS',
      () async {
        final seenAt = DateTime.fromMillisecondsSinceEpoch(1700000000000);
        final trap = CameraTrap(
          id: 'cam-1',
          name: 'Polana Północna',
          bleMac: '00:11:22:33:44:01',
          status: DeviceStatus(
            batteryPercent: 84,
            sdFreeGb: 12.5,
            isOnline: true,
            lastSeen: seenAt,
          ),
        );

        final record = CameraRecord.fromCameraTrap(
          trap,
          lastConfig: customConfig,
          statusLabel: 'ok',
          location: const CameraLocation(latitude: 50.0647, longitude: 19.9450),
          notes: 'Na sośnie przy strumieniu',
          extra: const {'firmware': '1.0.0'},
        );

        await cameraRepo.upsert(record);

        final loaded = await cameraRepo.getById('cam-1');
        expect(loaded, isNotNull);
        expect(
          loaded!.toCameraTrap(),
          equals(
            trap.copyWith(
              config: customConfig,
              location: const CameraLocation(
                latitude: 50.0647,
                longitude: 19.9450,
              ),
            ),
          ),
        );
        expect(loaded.lastConfig, equals(customConfig));
        expect(loaded.statusLabel, equals('ok'));
        expect(loaded.location?.latitude, equals(50.0647));
        expect(loaded.location?.longitude, equals(19.9450));
        expect(loaded.notes, equals('Na sośnie przy strumieniu'));
        expect(loaded.extra['firmware'], equals('1.0.0'));
      },
    );

    test(
      'supports partial updates for name, status, config, and GPS',
      () async {
        await cameraRepo.upsert(
          CameraRecord(
            id: 'cam-2',
            name: 'Camera 2',
            bleMac: '00:11:22:33:44:02',
          ),
        );

        await cameraRepo.updateName('cam-2', 'Stara Leśniczówka');
        await cameraRepo.updateStatus(
          'cam-2',
          const DeviceStatus(
            batteryPercent: 42,
            sdFreeGb: 3.2,
            isOnline: false,
          ),
        );
        await cameraRepo.updateLastConfig('cam-2', CameraConfig.defaults);
        await cameraRepo.updateLocation(
          'cam-2',
          const CameraLocation(latitude: 49.2992, longitude: 19.9496),
        );
        await cameraRepo.updateStatusLabel('cam-2', 'low_signal');

        final loaded = await cameraRepo.getById('cam-2');
        expect(loaded!.name, equals('Stara Leśniczówka'));
        expect(loaded.status?.batteryPercent, equals(42));
        expect(loaded.lastConfig, equals(CameraConfig.defaults));
        expect(loaded.location?.latitude, equals(49.2992));
        expect(loaded.statusLabel, equals('low_signal'));
      },
    );

    test('deletes a camera by id', () async {
      await cameraRepo.upsert(
        CameraRecord(
          id: 'cam-3',
          name: 'Camera 3',
          bleMac: '00:11:22:33:44:03',
        ),
      );
      await cameraRepo.delete('cam-3');
      expect(await cameraRepo.getById('cam-3'), isNull);
    });

    test('saveCameraTrap updates name and status but keeps the rest', () async {
      final createdAt = DateTime.fromMillisecondsSinceEpoch(1600000000000);
      await cameraRepo.upsert(
        CameraRecord(
          id: 'cam-1',
          name: 'Camera 1',
          bleMac: '00:11:22:33:44:01',
          lastConfig: CameraConfig.defaults,
          location: const CameraLocation(latitude: 50, longitude: 19),
          notes: 'by the stream',
          createdAt: createdAt,
        ),
      );

      await cameraRepo.saveCameraTrap(
        CameraTrap(
          id: 'cam-1',
          name: 'Renamed',
          bleMac: '00:11:22:33:44:01',
          status: const DeviceStatus(
            batteryPercent: 50,
            sdFreeGb: 1,
            isOnline: true,
          ),
        ),
      );

      final loaded = (await cameraRepo.getById('cam-1'))!;
      expect(loaded.name, 'Renamed');
      expect(loaded.status?.batteryPercent, 50);
      expect(loaded.lastConfig, CameraConfig.defaults);
      expect(loaded.location?.latitude, 50);
      expect(loaded.notes, 'by the stream');
      expect(loaded.createdAt, createdAt);
    });

    test('saveCameraTrap with a location replaces the stored one', () async {
      await cameraRepo.upsert(
        CameraRecord(
          id: 'cam-1',
          name: 'Camera 1',
          bleMac: '00:11:22:33:44:01',
          location: const CameraLocation(latitude: 50, longitude: 19),
          notes: 'by the stream',
        ),
      );
      final moved = CameraLocation(
        latitude: 50.0612,
        longitude: 19.9205,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
      );

      await cameraRepo.saveCameraTrap(
        CameraTrap(
          id: 'cam-1',
          name: 'Camera 1',
          bleMac: '00:11:22:33:44:01',
          location: moved,
        ),
      );

      final loaded = (await cameraRepo.getById('cam-1'))!;
      expect(loaded.location, moved);
      expect(loaded.notes, 'by the stream');
    });

    test('updateLocation without a time stamps it now', () async {
      await cameraRepo.upsert(
        CameraRecord(
          id: 'cam-1',
          name: 'Camera 1',
          bleMac: '00:11:22:33:44:01',
        ),
      );
      final before = DateTime.now().subtract(const Duration(seconds: 1));

      await cameraRepo.updateLocation(
        'cam-1',
        const CameraLocation(latitude: 50, longitude: 19),
      );

      final stored = (await cameraRepo.getById('cam-1'))!.location!;
      expect(stored.updatedAt, isNotNull);
      expect(stored.updatedAt!.isAfter(before), isTrue);
    });

    test('saveCameraTrap adds a camera that is not stored yet', () async {
      await cameraRepo.saveCameraTrap(
        CameraTrap(id: 'new', name: 'New', bleMac: '00:11:22:33:44:09'),
      );
      expect((await cameraRepo.getById('new'))?.name, 'New');
    });

    test('upsert of an existing camera keeps its createdAt', () async {
      final createdAt = DateTime.fromMillisecondsSinceEpoch(1600000000000);
      final record = CameraRecord(
        id: 'cam-1',
        name: 'Camera 1',
        bleMac: '00:11:22:33:44:01',
        createdAt: createdAt,
      );
      await cameraRepo.upsert(record);
      await cameraRepo.upsert(
        record.copyWith(name: 'Renamed', createdAt: DateTime.now()),
      );

      final loaded = (await cameraRepo.getById('cam-1'))!;
      expect(loaded.name, 'Renamed');
      expect(loaded.createdAt, createdAt);
    });

    test('a MAC used by another camera throws and deletes nothing', () async {
      await cameraRepo.upsert(
        CameraRecord(id: 'cam-1', name: 'One', bleMac: '00:11:22:33:44:01'),
      );

      await expectLater(
        cameraRepo.upsert(
          CameraRecord(id: 'cam-2', name: 'Two', bleMac: '00:11:22:33:44:01'),
        ),
        throwsA(isA<DuplicateBleMacException>()),
      );
      await expectLater(
        cameraRepo.saveCameraTrap(
          CameraTrap(id: 'cam-2', name: 'Two', bleMac: '00:11:22:33:44:01'),
        ),
        throwsA(isA<DuplicateBleMacException>()),
      );

      final all = await cameraRepo.getAll();
      expect(all.map((r) => r.id), ['cam-1']);
    });

    test('an unreadable stored config loads as unknown', () async {
      await cameraRepo.saveCameraTrap(
        CameraTrap(id: 'cam-1', name: 'North', bleMac: '00:11:22:33:44:01'),
      );
      // ai = 7 is out of range, as if saved before a firmware change.
      await db.raw.update(DatabaseSchema.camerasTable, {
        DatabaseSchema.colConfigJson: '{"ai": 7}',
      });

      final loaded = await cameraRepo.getById('cam-1');

      expect(loaded, isNotNull);
      expect(loaded!.lastConfig, isNull);
    });

    test(
      'a status with unknown battery and SD space survives a reload',
      () async {
        // Battery and SD space null, as the firmware's -1 is parsed.
        final status = DeviceStatus(
          lastSeen: DateTime.fromMillisecondsSinceEpoch(1764000000000),
          errors: const {DeviceError.sdCard, DeviceError.pirStuck},
          eventCount: 7,
        );
        await cameraRepo.saveCameraTrap(
          CameraTrap(
            id: 'cam-1',
            name: 'North',
            bleMac: '00:11:22:33:44:01',
            status: status,
          ),
        );

        final loaded = await cameraRepo.getById('cam-1');

        expect(loaded!.status, equals(status));
      },
    );

    test('upsertAll saves nothing if one record has a duplicate MAC', () async {
      await expectLater(
        cameraRepo.upsertAll([
          CameraRecord(id: 'a', name: 'A', bleMac: '00:11:22:33:44:01'),
          CameraRecord(id: 'b', name: 'B', bleMac: '00:11:22:33:44:01'),
        ]),
        throwsA(isA<DuplicateBleMacException>()),
      );
      expect(await cameraRepo.getAll(), isEmpty);
    });

    test('MAC addresses are case-insensitive', () async {
      await cameraRepo.upsert(
        CameraRecord(id: 'cam-1', name: 'One', bleMac: ' aa:bb:cc:dd:ee:ff '),
      );

      expect((await cameraRepo.getById('cam-1'))!.bleMac, 'AA:BB:CC:DD:EE:FF');
      expect((await cameraRepo.getByBleMac('aA:Bb:cc:DD:ee:FF'))?.id, 'cam-1');
      await expectLater(
        cameraRepo.upsert(
          CameraRecord(id: 'cam-2', name: 'Two', bleMac: 'AA:BB:CC:DD:EE:FF'),
        ),
        throwsA(isA<DuplicateBleMacException>()),
      );
    });
  });

  group('SqliteSettingsRepository', () {
    test('defaults to ThemePreference.system and persists changes', () async {
      expect(
        await settingsRepo.loadThemePreference(),
        equals(ThemePreference.system),
      );

      await settingsRepo.saveThemePreference(ThemePreference.night);
      expect(
        await settingsRepo.loadThemePreference(),
        equals(ThemePreference.night),
      );
    });
  });

  test('generates preview.db file on disk for inspection', () async {
    final dbPath =
        '${Directory.current.path}${Platform.pathSeparator}preview.db';
    // Always start from the current schema: an existing file keeps the
    // tables it was created with, since onCreate only runs for a new file.
    final file = File(dbPath);
    if (file.existsSync()) file.deleteSync();
    final previewDb = await AppDatabase.open(
      customPath: dbPath,
      factory: databaseFactoryFfi,
    );
    final repo = CameraDatabaseRepository(previewDb);
    final settings = SqliteSettingsRepository(previewDb);

    await repo.upsert(
      CameraRecord(
        id: 'cam-1',
        name: 'Polana Północna',
        bleMac: '00:11:22:33:44:01',
        status: const DeviceStatus(
          batteryPercent: 84,
          sdFreeGb: 12.5,
          isOnline: true,
        ),
        lastConfig: customConfig,
        statusLabel: 'ok',
        location: const CameraLocation(latitude: 50.0647, longitude: 19.9450),
        notes: 'Testowy wpis',
        extra: const {'firmware': '1.0.0'},
      ),
    );
    await settings.saveThemePreference(ThemePreference.night);

    final saved = await repo.getAll();
    // ignore: avoid_print
    print('Baza zapisana w: $dbPath');
    // ignore: avoid_print
    print('Rekordy w cameras: ${saved.map((r) => r.toMap()).toList()}');

    await previewDb.close();
  });
}
