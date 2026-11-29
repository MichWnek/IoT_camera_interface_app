import 'package:camera_trap_app/data/models/json_fields.dart';
import 'package:flutter/foundation.dart';

/// How the camera's Wi-Fi runs (`config.h`, `WIFI_USE_HOME_NETWORK`).
enum WifiMode {
  /// The camera's own hotspot, `CamTrap-XXXX`: the normal case in the field.
  accessPoint('ap'),

  /// The camera joined a fixed home network: for testing only.
  homeNetwork('sta');

  const WifiMode(this.code);

  /// As the firmware sends it in `"mode"`.
  final String code;
}

/// What the phone needs to reach the camera over Wi-Fi: the network to join
/// and where the video is. Sent in reply to `ENABLE_WIFI` and `WIFI_INFO`.
@immutable
class WifiAccess {
  const WifiAccess({
    required this.mode,
    required this.ssid,
    required this.password,
    required this.ip,
    required this.streamUri,
    this.httpPort = defaultHttpPort,
  });

  /// Parses an `ENABLE_WIFI` or `WIFI_INFO` reply, e.g.
  /// `{"cmd":"ENABLE_WIFI","ok":1,"wifi":1,"mode":"ap","ssid":"CamTrap-A1B2",
  /// "pass":"camtrap123","ip":"192.168.4.1",
  /// "url":"http://192.168.4.1:81/stream"}`.
  ///
  /// Returns null when Wi-Fi is off (`"wifi":0`). Throws [FormatException].
  static WifiAccess? fromJson(Map<String, Object?> json) {
    if (!json.flagField('wifi')) return null;

    final modeCode = json.stringField('mode');
    final mode = WifiMode.values.firstWhere(
      (m) => m.code == modeCode,
      orElse: () => throw FormatException('Unknown Wi-Fi mode "$modeCode"'),
    );
    final ip = json.stringField('ip');
    if (ip.isEmpty) throw const FormatException('"ip" is empty');

    // The firmware always sends "url"; the fallback is its fixed layout.
    final url = json['url'] == null
        ? 'http://$ip:$defaultStreamPort/stream'
        : json.stringField('url');
    final streamUri = Uri.tryParse(url);
    if (streamUri == null ||
        streamUri.scheme != 'http' ||
        !streamUri.hasAuthority) {
      throw FormatException('"url" is not an http address: $url');
    }

    return WifiAccess(
      mode: mode,
      ssid: json.stringField('ssid'),
      password: json.stringField('pass'),
      ip: ip,
      streamUri: streamUri,
    );
  }

  /// The firmware's ports: pages and JSON on 80, the video on its own server
  /// on 81 so the rest keeps answering while someone watches.
  static const defaultHttpPort = 80;
  static const defaultStreamPort = 81;

  final WifiMode mode;

  /// The network to join.
  final String ssid;

  /// Empty in [WifiMode.homeNetwork]: the phone already knows that network.
  final String password;

  /// The camera's address on that network, `192.168.4.1` for its hotspot.
  final String ip;

  /// MJPEG video, `http://<ip>:81/stream`. Answers 503 while the camera
  /// module isn't ready.
  final Uri streamUri;

  /// Where [statusUri] and [captureUri] are. The firmware always uses 80;
  /// tests point it at a local server.
  final int httpPort;

  /// The same JSON as the Bluetooth status. Cheap, so good for checking that
  /// the camera can be reached.
  Uri get statusUri =>
      Uri(scheme: 'http', host: ip, port: httpPort, path: '/status');

  /// One JPEG picture.
  Uri get captureUri =>
      Uri(scheme: 'http', host: ip, port: httpPort, path: '/capture');

  @override
  bool operator ==(Object other) =>
      other is WifiAccess &&
      other.mode == mode &&
      other.ssid == ssid &&
      other.password == password &&
      other.ip == ip &&
      other.streamUri == streamUri &&
      other.httpPort == httpPort;

  @override
  int get hashCode =>
      Object.hash(mode, ssid, password, ip, streamUri, httpPort);

  @override
  String toString() => 'WifiAccess(${mode.code}, $ssid, $ip, $streamUri)';
}
