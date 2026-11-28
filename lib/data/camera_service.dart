import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';

/// Everything the app needs from the cameras.
///
/// The UI and state only depend on this interface, so the fake can be
/// swapped for the database/BLE implementation without touching any screen.
abstract interface class CameraService {
  /// The cameras the user has added.
  Future<List<CameraTrap>> loadCameras();

  /// Adds a new camera and returns the stored [CameraTrap].
  Future<CameraTrap> addCamera({required String name, required String bleMac});

  /// Returns the last known configuration for a camera, or
  /// [CameraConfig.defaults] if none has been saved yet.
  Future<CameraConfig> loadConfig(String cameraId);

  /// Live status updates for one camera, for as long as it's listened to.
  Stream<DeviceStatus> watchStatus(String cameraId);

  /// Round trip time of a "hello" echo to the camera.
  Future<Duration> ping(String cameraId);

  /// Sends a new configuration to the camera (and persists it locally).
  Future<void> applyConfig(String cameraId, CameraConfig config);
}
