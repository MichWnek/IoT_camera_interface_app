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
      locationService: useFakeCameras
          ? FakeLocationService.demo()
          : const GeolocatorLocationService(),
      compassService: useFakeCameras
          ? FakeCompassService.demo()
          : const FlutterCompassService(),
    ),
  );
}
