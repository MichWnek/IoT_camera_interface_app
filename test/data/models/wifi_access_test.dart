import 'dart:convert';

import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:flutter_test/flutter_test.dart';

/// Decodes like the connection does, so the tests use the firmware's text.
Map<String, Object?> _json(String text) =>
    jsonDecode(text) as Map<String, Object?>;

void main() {
  // Copied from what wifi_json_fields() builds in hotspot mode.
  const hotspotReply =
      '{"cmd":"ENABLE_WIFI","ok":1,"wifi":1,"mode":"ap",'
      '"ssid":"CamTrap-A1B2","pass":"camtrap123","ip":"192.168.4.1",'
      '"url":"http://192.168.4.1:81/stream"}';

  test('parses the hotspot reply', () {
    final access = WifiAccess.fromJson(_json(hotspotReply))!;

    expect(access.mode, WifiMode.accessPoint);
    expect(access.ssid, 'CamTrap-A1B2');
    expect(access.password, 'camtrap123');
    expect(access.ip, '192.168.4.1');
    expect(access.streamUri, Uri.parse('http://192.168.4.1:81/stream'));
  });

  test('status and capture are on port 80 of the same address', () {
    final access = WifiAccess.fromJson(_json(hotspotReply))!;

    expect(access.statusUri.toString(), 'http://192.168.4.1/status');
    expect(access.captureUri.toString(), 'http://192.168.4.1/capture');
  });

  test('parses the home network reply, which has no password', () {
    final access = WifiAccess.fromJson(
      _json(
        '{"cmd":"WIFI_INFO","ok":1,"wifi":1,"mode":"sta","ssid":"Home",'
        '"pass":"","ip":"192.168.1.37","url":"http://192.168.1.37:81/stream"}',
      ),
    )!;

    expect(access.mode, WifiMode.homeNetwork);
    expect(access.password, isEmpty);
    expect(access.statusUri.toString(), 'http://192.168.1.37/status');
  });

  test('Wi-Fi off gives null', () {
    expect(
      WifiAccess.fromJson(_json('{"cmd":"WIFI_INFO","ok":1,"wifi":0}')),
      isNull,
    );
  });

  test('without "url", the stream is on port 81 of "ip"', () {
    final json = _json(hotspotReply)..remove('url');

    expect(
      WifiAccess.fromJson(json)!.streamUri,
      Uri.parse('http://192.168.4.1:81/stream'),
    );
  });

  test('equal when all fields are', () {
    expect(
      WifiAccess.fromJson(_json(hotspotReply)),
      WifiAccess.fromJson(_json(hotspotReply)),
    );
    expect(
      WifiAccess.fromJson(_json(hotspotReply)),
      isNot(
        WifiAccess.fromJson(_json(hotspotReply)..['ssid'] = 'CamTrap-FFFF'),
      ),
    );
  });

  group('rejects', () {
    for (final (what, change)
        in <(String, void Function(Map<String, Object?>))>[
          ('a missing ssid', (json) => json.remove('ssid')),
          ('a missing password', (json) => json.remove('pass')),
          ('an empty ip', (json) => json['ip'] = ''),
          ('an unknown mode', (json) => json['mode'] = 'mesh'),
          ('a url that is not http', (json) => json['url'] = 'rtsp://1.2.3.4/'),
          ('a url without a host', (json) => json['url'] = 'stream'),
          ('a "wifi" that is not 0 or 1', (json) => json['wifi'] = 2),
        ]) {
      test(what, () {
        final json = _json(hotspotReply);
        change(json);

        expect(() => WifiAccess.fromJson(json), throwsFormatException);
      });
    }
  });
}
