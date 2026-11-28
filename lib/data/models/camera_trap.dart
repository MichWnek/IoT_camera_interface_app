import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/device_status.dart';

/// A camera the user has saved.
class CameraTrap {
  CameraTrap({
    required this.id,
    required this.name,
    required this.bleMac,
    this.status,
    this.config,
  });

  /// The Bluetooth device id the app connects with.
  final String id;
  final String name;

  /// On Android the camera's MAC address. iOS hides MAC addresses and gives
  /// each device its own UUID instead, which is stored here.
  final String bleMac;

  /// The last status received; [DeviceStatus.isOnline] tells whether it's
  /// live. Cameras sleep most of the time, so usually it isn't.
  final DeviceStatus? status;

  /// The configuration last read from the camera, shown while it sleeps.
  final CameraConfig? config;

  @override
  bool operator ==(Object other) =>
      other is CameraTrap &&
      other.id == id &&
      other.name == name &&
      other.bleMac == bleMac &&
      other.status == status &&
      other.config == config;

  @override
  int get hashCode => Object.hash(id, name, bleMac);

  CameraTrap clearStatus() =>
      CameraTrap(id: id, name: name, bleMac: bleMac, config: config);

  CameraTrap copyWith({
    String? id,
    String? name,
    String? bleMac,
    DeviceStatus? status,
    CameraConfig? config,
  }) => CameraTrap(
    id: id ?? this.id,
    name: name ?? this.name,
    bleMac: bleMac ?? this.bleMac,
    status: status ?? this.status,
    config: config ?? this.config,
  );
}
