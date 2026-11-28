import 'package:camera_trap_app/data/models/camera_trap.dart';

/// Where the user's saved cameras are kept, with their last known status and
/// configuration.
///
/// The app only depends on this interface, so the local database
/// implementation can replace the in-memory one without changing any screen
/// or cubit.
abstract interface class CameraRepository {
  Future<List<CameraTrap>> loadCameras();

  /// Adds [camera], or replaces the saved one with the same id.
  Future<void> saveCamera(CameraTrap camera);

  Future<void> deleteCamera(String id);
}

/// Keeps cameras for as long as the app runs; they're gone after a restart.
// TODO: replace with a persistent implementation once the local database lands.
class InMemoryCameraRepository implements CameraRepository {
  InMemoryCameraRepository([List<CameraTrap> cameras = const []])
    : _cameras = [...cameras];

  final List<CameraTrap> _cameras;

  @override
  Future<List<CameraTrap>> loadCameras() async => List.unmodifiable(_cameras);

  @override
  Future<void> saveCamera(CameraTrap camera) async {
    final index = _cameras.indexWhere((c) => c.id == camera.id);
    if (index < 0) {
      _cameras.add(camera);
    } else {
      _cameras[index] = camera;
    }
  }

  @override
  Future<void> deleteCamera(String id) async {
    _cameras.removeWhere((c) => c.id == id);
  }
}
