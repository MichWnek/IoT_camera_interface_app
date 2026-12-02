import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/data/models/wifi_access.dart';

/// Talking to the cameras themselves.
///
/// Screens and cubits only depend on this interface, so the Bluetooth
/// implementation (`BleCameraService`) can be swapped for the fake one
/// (`FakeCameraService`) in tests and demos. The user's list of saved cameras
/// is kept separately, in `CameraRepository`.
abstract interface class CameraService {
  /// Cameras sleep most of the time and can only be connected to while they
  /// advertise: for a few seconds after motion, and periodically.
  ///
  /// Looks for [cameraId] for up to [timeout]. The stream emits once and
  /// closes when the camera is found, or closes without emitting when it
  /// isn't. Cancelling the subscription stops looking.
  Stream<void> search(
    String cameraId, {
    Duration timeout = const Duration(minutes: 6),
  });

  /// Connects, sets the camera's clock and puts it in service mode so it
  /// doesn't fall asleep meanwhile. The camera has to be advertising: call
  /// [search] first.
  Future<CameraConnection> connect(String cameraId);
}

/// An open connection to one camera. [close] it when done.
///
/// The commands throw `CameraCommandException` when the camera refuses,
/// `TimeoutException` when it doesn't answer, and
/// `CameraDisconnectedException` when the connection ends first.
abstract interface class CameraConnection {
  String get cameraId;

  /// The newest status, also when nobody is listening to [status].
  DeviceStatus? get lastStatus;

  /// Every status the camera sends: every 5 s and after changes.
  Stream<DeviceStatus> get status;

  /// Detections, sent by the camera on its own after motion or [trigger].
  Stream<CameraEvent> get events;

  /// Completes if the connection drops; never when ended with [close].
  Future<void> get lost;

  /// Round trip time of a `PING`.
  Future<Duration> ping();

  Future<CameraConfig> readConfig();

  /// Returns the configuration as the camera stored it.
  Future<CameraConfig> applyConfig(CameraConfig config);

  /// The most recent detection, or null if there was none since power-on.
  Future<CameraEvent?> lastEvent();

  /// Runs a detection as if the motion sensor fired. Completes when it has
  /// started; the result arrives in [events]. The camera doesn't answer other
  /// commands until it's done (up to about a minute when it records).
  Future<void> trigger();

  /// Puts the camera to sleep now. Ends the connection: completes once the
  /// camera confirms, while the disconnect may still be finishing.
  Future<void> sleep();

  /// Restarts the camera. Ends the connection like [sleep].
  Future<void> reboot();

  /// Turns on the camera's Wi-Fi (its own hotspot) and video server, and
  /// returns how to reach them. Also powers on the camera module, so it can
  /// take several seconds. Calling it while Wi-Fi is on is fine.
  ///
  /// The camera keeps Wi-Fi on until [disableWifi], sleep, or 10 minutes
  /// without anyone watching or connected to its hotspot. It ignores its
  /// motion sensor meanwhile.
  Future<WifiAccess> enableWifi();

  /// Turns the camera's Wi-Fi off. The camera stays in service mode.
  Future<void> disableWifi();

  /// How to reach the camera's Wi-Fi, or null when it's off.
  Future<WifiAccess?> wifiInfo();

  /// Disconnects. The camera stays in service mode for up to 5 minutes, then
  /// sleeps; [sleep] instead to save its battery.
  Future<void> close();
}
