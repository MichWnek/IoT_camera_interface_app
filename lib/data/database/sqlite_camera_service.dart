import 'dart:async';

import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:camera_trap_app/data/database/camera_record.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';

/// [CameraService] backed by the local SQLite database.
///
/// Stores cameras and their last known configuration persistently on device.
/// Live BLE operations ([watchStatus], [ping]) report no connection until
/// BLE transport is wired in.
class SqliteCameraService implements CameraService {
  SqliteCameraService(this._repository);

  final CameraDatabaseRepository _repository;

  static int _idCounter = 0;

  static String _generateId() =>
      'cam_${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}';

  @override
  Future<List<CameraTrap>> loadCameras() => _repository.getAllCameraTraps();

  @override
  Future<CameraTrap> addCamera({
    required String name,
    required String bleMac,
  }) async {
    final trap = CameraTrap(
      id: _generateId(),
      name: name.trim(),
      bleMac: CameraRecord.normalizeBleMac(bleMac),
    );
    await _repository.saveCameraTrap(trap);
    return trap;
  }

  @override
  Future<CameraConfig> loadConfig(String cameraId) async {
    final record = await _repository.getById(cameraId);
    return record?.lastConfig ?? CameraConfig.defaults;
  }

  @override
  Stream<DeviceStatus> watchStatus(String cameraId) => const Stream.empty();

  @override
  Future<Duration> ping(String cameraId) =>
      Future.error(TimeoutException('BLE not connected'));

  @override
  Future<void> applyConfig(String cameraId, CameraConfig config) async {
    final updated = await _repository.updateLastConfig(cameraId, config);
    if (updated == 0) {
      throw StateError('Camera $cameraId not found');
    }
  }
}
