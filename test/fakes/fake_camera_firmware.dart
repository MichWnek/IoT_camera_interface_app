import 'dart:convert';

import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera/camera_protocol.dart';

import 'fake_ble_adapter.dart';

/// Answers on a [FakeBleAdapter] the way the camera firmware does
/// (`camera_trap_fw.ino`, `handle_command`), with the same JSON formats.
class FakeCameraFirmware {
  FakeCameraFirmware(this.adapter) {
    adapter
      ..services = const [
        BleServiceInfo(
          uuid: CameraProtocol.serviceUuid,
          characteristics: [
            BleCharacteristicInfo(
              uuid: CameraProtocol.statusUuid,
              canRead: true,
              canNotify: true,
            ),
            BleCharacteristicInfo(
              uuid: CameraProtocol.configUuid,
              canRead: true,
              canWrite: true,
            ),
            BleCharacteristicInfo(
              uuid: CameraProtocol.commandUuid,
              canWrite: true,
            ),
            BleCharacteristicInfo(
              uuid: CameraProtocol.responseUuid,
              canNotify: true,
            ),
          ],
        ),
      ]
      ..readValues[CameraProtocol.statusUuid] = utf8.encode(statusJson)
      ..onWrite = _onWrite;
  }

  final FakeBleAdapter adapter;

  static const statusJson =
      '{"bat":-1,"sd":-1.00,"wifi":0,"cli":0,"cam":1,"awake":0,"err":0,'
      '"up":12,"ev":3,"pir":0,"wake":"pir","time":1764000000}';

  String configJson =
      '"ai":0.60,"frames":3,"hits":1,"rec":10,"cool":5,"adv":5,"win":8';

  /// Copied from the firmware: the event's own "ok" comes last and repeats
  /// the key.
  String eventJson =
      '"id":4,"animal":1,"score":87,"cls":"fox","hits":2,"checked":3,'
      '"frames":40,"ms":10342,"t":1764000100,"ok":0';

  bool wifiOn = false;

  /// As `wifi_json_fields()` builds them, in hotspot mode.
  String get _wifiFields => wifiOn
      ? '"wifi":1,"mode":"ap","ssid":"CamTrap-A1B2","pass":"camtrap123",'
            '"ip":"192.168.4.1","url":"http://192.168.4.1:81/stream"'
      : '"wifi":0';

  /// Commands that get no reply, as if the camera were busy.
  final silent = <String>{};

  /// Commands that are refused with this error.
  final refuse = <String, String>{};

  /// Every command received, in order.
  final commands = <String>[];

  void reply(String json) =>
      adapter.notify(CameraProtocol.responseUuid, utf8.encode(json));

  void sendStatus([String json = statusJson]) =>
      adapter.notify(CameraProtocol.statusUuid, utf8.encode(json));

  void sendEvent() => reply('{"cmd":"EVENT","ok":1,$eventJson}');

  void _onWrite(String characteristicUuid, List<int> value) {
    if (characteristicUuid != CameraProtocol.commandUuid) return;
    final line = utf8.decode(value);
    commands.add(line);
    final space = line.indexOf(' ');
    final cmd = space < 0 ? line : line.substring(0, space);
    final arg = space < 0 ? '' : line.substring(space + 1);

    if (silent.contains(cmd)) return;
    final error = refuse[cmd];
    if (error != null) {
      reply('{"cmd":"$cmd","ok":0,"error":"$error"}');
      return;
    }
    switch (cmd) {
      case 'PING':
        reply('{"cmd":"PING","ok":1,"fw":"0.2.0","name":"CT-ABCD"}');
      case 'WAKE_UP':
        reply('{"cmd":"WAKE_UP","ok":1,"cam":1,"timeout":300}');
      case 'SET_TIME':
        reply('{"cmd":"SET_TIME","ok":1,"time":$arg}');
      case 'GET_CONFIG':
        reply('{"cmd":"GET_CONFIG","ok":1,$configJson}');
      case 'SET_CONFIG':
        final json = jsonDecode(arg) as Map<String, Object?>;
        // Like the firmware: stores with 2 decimals, echoes what it stored.
        configJson = [
          '"ai":${(json['ai'] as num).toStringAsFixed(2)}',
          for (final key in ['frames', 'hits', 'rec', 'cool', 'adv', 'win'])
            '"$key":${json[key]}',
        ].join(',');
        reply('{"cmd":"SET_CONFIG","ok":1,$configJson}');
      case 'GET_EVENT':
        reply('{"cmd":"GET_EVENT","ok":1,$eventJson}');
      case 'ENABLE_WIFI':
        wifiOn = true;
        reply('{"cmd":"ENABLE_WIFI","ok":1,$_wifiFields}');
      case 'DISABLE_WIFI':
        wifiOn = false;
        reply('{"cmd":"DISABLE_WIFI","ok":1}');
      case 'WIFI_INFO':
        reply('{"cmd":"WIFI_INFO","ok":1,$_wifiFields}');
      case 'TRIGGER' || 'SLEEP' || 'REBOOT':
        reply('{"cmd":"$cmd","ok":1}');
      default:
        reply('{"cmd":"$cmd","ok":0,"error":"unknown command"}');
    }
  }
}
