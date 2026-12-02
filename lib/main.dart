import 'package:flutter/material.dart';
import 'package:camera_trap_app/app.dart';
import 'package:camera_trap_app/data/ble/flutter_blue_plus_adapter.dart';
import 'package:camera_trap_app/data/camera/ble_camera_service.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_stream_client.dart';
import 'package:camera_trap_app/data/fake/fake_compass_service.dart';
import 'package:camera_trap_app/data/fake/fake_location_service.dart';
import 'package:camera_trap_app/data/location/flutter_compass_service.dart';
import 'package:camera_trap_app/data/location/geolocator_location_service.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/wifi_network.dart';
import 'package:camera_trap_app/data/database/app_database.dart';
import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:camera_trap_app/data/database/sqlite_camera_repository.dart';
import 'package:camera_trap_app/data/database/sqlite_settings_repository.dart';

/// `flutter run --dart-define=FAKE_CAMERAS=true` runs with simulated cameras,
/// for working on the screens without hardware.
const useFakeCameras = bool.fromEnvironment('FAKE_CAMERAS');

/// With `FAKE_CAMERAS`, also `--dart-define=REAL_SENSORS=true` keeps the
/// phone's real GPS and compass instead of the demo ones: for testing the
/// navigation screen against the sample cameras, walking around or with a
/// mock location (emulator Extended Controls or a mock-location app).
/// Without `FAKE_CAMERAS` the sensors are real anyway.
const useRealSensors = bool.fromEnvironment('REAL_SENSORS');
const _useFakeSensors = useFakeCameras && !useRealSensors;

Future<void> main() async {
  // Plugins (sqflite) need the engine before runApp.
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.open();
  final bleAdapter = FlutterBluePlusAdapter();
  runApp(
    CameraTrapApp(
      cameraService: useFakeCameras
          ? FakeCameraService()
          : BleCameraService(bleAdapter),
      // Fake mode stays in memory so sample cameras never land in the real
      // database.
      cameraRepository: useFakeCameras
          ? InMemoryCameraRepository(FakeCameraService.sampleCameras())
          : SqliteCameraRepository(CameraDatabaseRepository(database)),
      settingsRepository: SqliteSettingsRepository(database),
      bleAdapter: bleAdapter,
      streamClient: useFakeCameras
          ? FakeCameraStreamClient()
          : HttpCameraStreamClient(),
      wifiNetwork: useFakeCameras
          ? const NoopWifiNetwork()
          : const PlatformWifiNetwork(),
      locationService: _useFakeSensors
          ? FakeLocationService.demo()
          : const GeolocatorLocationService(),
      compassService: _useFakeSensors
          ? FakeCompassService.demo()
          : const FlutterCompassService(),
    ),
  );
}
