import 'dart:async';
import 'dart:convert';

import 'package:camera_trap_app/data/ble/ble_adapter.dart';
import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:flutter/foundation.dart';

/// [CameraService] over Bluetooth LE, speaking the firmware's protocol.
class BleCameraService implements CameraService {
  BleCameraService(
    this._adapter, {
    this.connectTimeout = const Duration(seconds: 15),
    this.commandTimeout = const Duration(seconds: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final BleAdapter _adapter;
  final Duration connectTimeout;

  /// How long to wait for the camera's reply to a command.
  final Duration commandTimeout;
  final DateTime Function() _clock;

  @override
  Stream<void> search(
    String cameraId, {
    Duration timeout = const Duration(minutes: 6),
  }) => _adapter
      .scan(timeout: timeout, withServices: const [CameraProtocol.serviceUuid])
      .where((found) => found.any((device) => device.id == cameraId))
      // Taking one cancels the scan as soon as the camera shows up.
      .take(1)
      .map((_) {});

  @override
  Future<CameraConnection> connect(String cameraId) => BleCameraConnection.open(
    _adapter,
    cameraId,
    connectTimeout: connectTimeout,
    commandTimeout: commandTimeout,
    clock: _clock,
  );
}

class BleCameraConnection implements CameraConnection {
  BleCameraConnection._(
    this._adapter,
    this.cameraId,
    this._commandTimeout,
    this._clock,
  );

  /// Connects and runs the start-up sequence from app_integration.md §1:
  /// subscribe to RESPONSE and STATUS, then `SET_TIME` and `WAKE_UP`.
  static Future<BleCameraConnection> open(
    BleAdapter adapter,
    String cameraId, {
    required Duration connectTimeout,
    required Duration commandTimeout,
    required DateTime Function() clock,
  }) async {
    await adapter.connect(cameraId, timeout: connectTimeout);
    final connection = BleCameraConnection._(
      adapter,
      cameraId,
      commandTimeout,
      clock,
    );
    try {
      await connection._start();
      return connection;
    } catch (_) {
      await connection.close();
      rethrow;
    }
  }

  final BleAdapter _adapter;
  @override
  final String cameraId;
  final Duration _commandTimeout;
  final DateTime Function() _clock;

  /// How long `WAKE_UP` and `ENABLE_WIFI` may take; see [_start].
  static const wakeUpTimeout = Duration(seconds: 15);

  final _replies = StreamController<Map<String, Object?>>.broadcast();
  final _status = StreamController<DeviceStatus>.broadcast();
  final _events = StreamController<CameraEvent>.broadcast();
  final _lost = Completer<void>();

  /// Completes when the connection is lost or closed: pending commands fail.
  final _ended = Completer<void>();
  final _subscriptions = <StreamSubscription<Object?>>[];

  /// The end of the command queue; see [send].
  Future<void> _queue = Future.value();
  bool _closed = false;
  DeviceStatus? _lastStatus;

  @override
  DeviceStatus? get lastStatus => _lastStatus;

  @override
  Stream<DeviceStatus> get status => _status.stream;

  @override
  Stream<CameraEvent> get events => _events.stream;

  @override
  Future<void> get lost => _lost.future;

  Future<void> _start() async {
    _subscriptions.add(
      _adapter.watchConnection(cameraId).listen((state) {
        if (state == BleConnectionState.disconnected &&
            !_closed &&
            !_lost.isCompleted) {
          _lost.complete();
          if (!_ended.isCompleted) _ended.complete();
        }
      }),
    );

    final services = await _adapter.discoverServices(cameraId);
    final isCamera = services.any(
      (s) => s.uuid.toLowerCase() == CameraProtocol.serviceUuid,
    );
    if (!isCamera) throw NotACameraException(cameraId);

    // Replies first: the commands below need them. Each subscribe completes
    // only once notifications are on, so no reply can be missed.
    final replies = await _subscribe(CameraProtocol.responseUuid);
    _subscriptions.add(replies.listen(_onReply));
    final status = await _subscribe(CameraProtocol.statusUuid);
    _subscriptions.add(status.listen(_onStatus));

    final epochSeconds = _clock().millisecondsSinceEpoch ~/ 1000;
    await send('${CameraCommand.setTime} $epochSeconds');
    // WAKE_UP powers on the camera module, which can take
    // GROVE_BOOT_TIMEOUT_MS (5 s) plus a reset: more than commandTimeout.
    await send(CameraCommand.wakeUp, timeout: wakeUpTimeout);

    _onStatus(
      await _adapter.read(
        cameraId,
        serviceUuid: CameraProtocol.serviceUuid,
        characteristicUuid: CameraProtocol.statusUuid,
      ),
    );
  }

  Future<Stream<List<int>>> _subscribe(String characteristicUuid) =>
      _adapter.subscribe(
        cameraId,
        serviceUuid: CameraProtocol.serviceUuid,
        characteristicUuid: characteristicUuid,
      );

  void _onReply(List<int> bytes) {
    final Map<String, Object?> json;
    try {
      json = CameraProtocol.decode(bytes);
    } on FormatException catch (e) {
      debugPrint('Camera $cameraId sent an unreadable reply: $e');
      return;
    }
    if (json['cmd'] == CameraCommand.event) {
      _onEvent(json);
    } else {
      _replies.add(json);
    }
  }

  void _onEvent(Map<String, Object?> json) {
    try {
      final event = CameraEvent.fromJson(json);
      if (event != null) _events.add(event);
    } on FormatException catch (e) {
      debugPrint('Camera $cameraId sent an unreadable event: $e');
    }
  }

  void _onStatus(List<int> bytes) {
    if (_closed || bytes.isEmpty) return;
    try {
      final status = DeviceStatus.fromJson(
        CameraProtocol.decode(bytes),
        receivedAt: _clock(),
      );
      _lastStatus = status;
      _status.add(status);
    } on FormatException catch (e) {
      debugPrint('Camera $cameraId sent an unreadable status: $e');
    }
  }

  /// Sends [command] and returns the camera's reply to it.
  ///
  /// Commands go one at a time, in order: replies only say which command
  /// they answer, so two of the same kind in flight couldn't be told apart.
  /// Also usable for commands without a typed method (e.g. Wi-Fi).
  Future<Map<String, Object?>> send(String command, {Duration? timeout}) {
    final result = _queue.then(
      (_) => _sendNow(command, timeout ?? _commandTimeout),
    );
    // The next command waits for this one, whether it worked or not.
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<Map<String, Object?>> _sendNow(
    String command,
    Duration timeout,
  ) async {
    if (_ended.isCompleted) throw const CameraDisconnectedException();
    final name = command.split(' ').first;

    // Start listening before writing, so a fast reply can't be missed.
    final reply = Future.any([
      _replies.stream.firstWhere((r) => r['cmd'] == name).timeout(timeout),
      _ended.future.then<Map<String, Object?>>(
        (_) => throw const CameraDisconnectedException(),
      ),
    ]);
    try {
      await _adapter.write(
        cameraId,
        serviceUuid: CameraProtocol.serviceUuid,
        characteristicUuid: CameraProtocol.commandUuid,
        value: CameraProtocol.encode(command),
      );
    } catch (_) {
      reply.ignore(); // nobody will wait for it now
      rethrow;
    }

    final json = await reply;
    // Error replies always carry "error". "ok" alone isn't reliable: event
    // replies (GET_EVENT) repeat the "ok" key, and the last one, the
    // recording's result, wins when decoded.
    final error = json['error'];
    if (error != null) throw CameraCommandException(name, '$error');
    return json;
  }

  @override
  Future<Duration> ping() async {
    final stopwatch = Stopwatch()..start();
    await send(CameraCommand.ping);
    return stopwatch.elapsed;
  }

  @override
  Future<CameraConfig> readConfig() async =>
      CameraConfig.fromJson(await send(CameraCommand.getConfig));

  @override
  Future<CameraConfig> applyConfig(CameraConfig config) async {
    final reply = await send(
      '${CameraCommand.setConfig} ${jsonEncode(config.toJson())}',
    );
    return CameraConfig.fromJson(reply);
  }

  @override
  Future<CameraEvent?> lastEvent() async =>
      CameraEvent.fromJson(await send(CameraCommand.getEvent));

  @override
  Future<void> trigger() => send(CameraCommand.trigger);

  @override
  Future<void> sleep() => _sendAndEnd(CameraCommand.sleep);

  @override
  Future<void> reboot() => _sendAndEnd(CameraCommand.reboot);

  @override
  Future<WifiAccess> enableWifi() async {
    // Powers on the camera module first, like WAKE_UP: same allowance.
    final reply = await send(CameraCommand.enableWifi, timeout: wakeUpTimeout);
    return WifiAccess.fromJson(reply) ??
        (throw const CameraCommandException(
          CameraCommand.enableWifi,
          'Wi-Fi is still off',
        ));
  }

  @override
  Future<void> disableWifi() => send(CameraCommand.disableWifi);

  @override
  Future<WifiAccess?> wifiInfo() async =>
      WifiAccess.fromJson(await send(CameraCommand.wifiInfo));

  /// Returns once the camera confirms [command], and disconnects in the
  /// background: the camera goes away either way, and Android can take
  /// seconds to confirm a disconnect, which would keep the screen looking
  /// connected meanwhile.
  Future<void> _sendAndEnd(String command) async {
    await send(command);
    unawaited(close());
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (!_ended.isCompleted) _ended.complete();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    try {
      await _adapter.disconnect(cameraId);
    } catch (_) {
      // Already gone; nothing to clean up.
    }
    // _replies stays open: commands still waiting on it fail through _ended
    // with CameraDisconnectedException rather than a "no element" error.
    await _status.close();
    await _events.close();
  }
}
