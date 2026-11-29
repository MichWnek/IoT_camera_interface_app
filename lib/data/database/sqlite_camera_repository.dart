import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';

/// [CameraRepository] kept in the local SQLite database, so saved cameras
/// and their last known status and config survive a restart.
class SqliteCameraRepository implements CameraRepository {
  SqliteCameraRepository(this._cameras);

  final CameraDatabaseRepository _cameras;

  @override
  Future<List<CameraTrap>> loadCameras() => _cameras.getAllCameraTraps();

  @override
  Future<void> saveCamera(CameraTrap camera) => _cameras.saveCameraTrap(camera);

  @override
  Future<void> deleteCamera(String id) => _cameras.delete(id);
}
