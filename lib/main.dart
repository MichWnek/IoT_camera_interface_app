import 'package:flutter/material.dart';
import 'package:camera_trap_app/app.dart';
import 'package:camera_trap_app/data/ble/flutter_blue_plus_adapter.dart';
import 'package:camera_trap_app/data/camera/ble_camera_service.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/settings_repository.dart';

/// `flutter run --dart-define=FAKE_CAMERAS=true` runs with simulated cameras,
/// for working on the screens without hardware.
const useFakeCameras = bool.fromEnvironment('FAKE_CAMERAS');

void main() {
  final bleAdapter = FlutterBluePlusAdapter();
  runApp(
    CameraTrapApp(
      cameraService: useFakeCameras
          ? FakeCameraService()
          : BleCameraService(bleAdapter),
      cameraRepository: InMemoryCameraRepository(
        useFakeCameras ? FakeCameraService.sampleCameras() : const [],
      ),
      settingsRepository: InMemorySettingsRepository(),
      bleAdapter: bleAdapter,
    ),
  );
}
