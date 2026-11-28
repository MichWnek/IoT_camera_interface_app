import 'package:camera_trap_app/app.dart';
import 'package:camera_trap_app/data/database/app_database.dart';
import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:camera_trap_app/data/database/sqlite_camera_service.dart';
import 'package:camera_trap_app/data/database/sqlite_settings_repository.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.open();
  final cameraRepository = CameraDatabaseRepository(database);

  runApp(
    CameraTrapApp(
      cameraService: SqliteCameraService(cameraRepository),
      settingsRepository: SqliteSettingsRepository(database),
    ),
  );
}
