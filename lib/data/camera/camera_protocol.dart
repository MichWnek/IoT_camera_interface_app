import 'dart:convert';

/// The camera trap's Bluetooth protocol, as the firmware defines it
/// (`hardware/README.md` §5, `docs/app_integration.md`).
abstract final class CameraProtocol {
  static const serviceUuid = '6e400000-c0de-4a1b-9f5e-ca3e7a000001';

  /// READ, NOTIFY every 5 s: status JSON.
  static const statusUuid = '6e400001-c0de-4a1b-9f5e-ca3e7a000001';

  /// READ, WRITE: configuration JSON.
  static const configUuid = '6e400002-c0de-4a1b-9f5e-ca3e7a000001';

  /// WRITE: text commands, see [CameraCommand].
  static const commandUuid = '6e400003-c0de-4a1b-9f5e-ca3e7a000001';

  /// NOTIFY: `{"cmd":…,"ok":1,…}` replies, and `EVENT`s.
  static const responseUuid = '6e400004-c0de-4a1b-9f5e-ca3e7a000001';

  /// Cameras advertise as `CT-XXXX`.
  static const namePrefix = 'CT-';

  /// Decodes a JSON object sent by the camera. Throws [FormatException].
  static Map<String, Object?> decode(List<int> bytes) {
    final Object? json = jsonDecode(utf8.decode(bytes));
    if (json is! Map<String, Object?>) {
      throw FormatException('Expected a JSON object', json);
    }
    return json;
  }

  static List<int> encode(String command) => utf8.encode(command);
}

/// What can be written to [CameraProtocol.commandUuid]. The camera replies on
/// [CameraProtocol.responseUuid] with `"cmd"` set to the command's name.
abstract final class CameraCommand {
  static const ping = 'PING';

  /// Service mode: the camera stays awake until `SLEEP` or 5 min idle.
  static const wakeUp = 'WAKE_UP';
  static const sleep = 'SLEEP';

  /// Runs a detection as if the motion sensor fired.
  static const trigger = 'TRIGGER';
  static const getStatus = 'GET_STATUS';
  static const getConfig = 'GET_CONFIG';
  static const getEvent = 'GET_EVENT';

  /// `SET_CONFIG {json}`.
  static const setConfig = 'SET_CONFIG';

  /// `SET_TIME <epoch seconds>`. The camera has no battery-backed clock.
  static const setTime = 'SET_TIME';
  static const enableWifi = 'ENABLE_WIFI';
  static const disableWifi = 'DISABLE_WIFI';
  static const wifiInfo = 'WIFI_INFO';
  static const reboot = 'REBOOT';

  /// Not a command: the camera sends it by itself after each detection.
  static const event = 'EVENT';
}

/// The camera answered, but refused: `{"cmd":…,"ok":0,"error":…}`.
class CameraCommandException implements Exception {
  const CameraCommandException(this.command, this.message);

  final String command;
  final String message;

  @override
  String toString() => 'Camera refused $command: $message';
}

/// The connection ended before the camera answered.
class CameraDisconnectedException implements Exception {
  const CameraDisconnectedException();

  @override
  String toString() => 'The camera disconnected';
}

/// The device doesn't have the camera trap's Bluetooth service.
class NotACameraException implements Exception {
  const NotACameraException(this.deviceId);

  final String deviceId;

  @override
  String toString() => '$deviceId is not a camera trap';
}
