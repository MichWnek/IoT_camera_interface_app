import 'dart:async';

import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum SessionPhase {
  /// Not connected and not trying to; see [CameraSessionState.message].
  idle,

  /// Waiting for the camera to wake up and advertise.
  searching,
  connecting,
  connected,

  /// Not connected because something went wrong; see the message.
  failed,
}

@immutable
class CameraSessionState {
  const CameraSessionState({
    this.phase = SessionPhase.idle,
    this.status,
    this.config,
    this.lastEvent,
    this.liveEventCount = 0,
    this.detecting = false,
    this.message,
  });

  final SessionPhase phase;

  /// Live status while connected.
  final DeviceStatus? status;

  /// The configuration stored on the camera: read when connecting, updated
  /// after applying. Kept after disconnecting.
  final CameraConfig? config;

  /// The latest detection: read from the camera when connecting (it may be
  /// old), then each one the camera reports.
  final CameraEvent? lastEvent;

  /// Detections the camera reported while connected, to tell a new one
  /// (worth a notification) from the one read when connecting.
  final int liveEventCount;

  /// A detection is running: the camera answers no commands until its
  /// result arrives.
  final bool detecting;

  /// For the user: why the session is idle or failed.
  final String? message;

  bool get isConnected => phase == SessionPhase.connected;

  bool get isBusy =>
      phase == SessionPhase.searching || phase == SessionPhase.connecting;

  /// Connected and free to take commands.
  bool get canCommand => isConnected && !detecting;

  /// Can't clear fields; build a new state for that.
  CameraSessionState copyWith({
    SessionPhase? phase,
    DeviceStatus? status,
    CameraConfig? config,
    CameraEvent? lastEvent,
    int? liveEventCount,
    bool? detecting,
  }) => CameraSessionState(
    phase: phase ?? this.phase,
    status: status ?? this.status,
    config: config ?? this.config,
    lastEvent: lastEvent ?? this.lastEvent,
    liveEventCount: liveEventCount ?? this.liveEventCount,
    detecting: detecting ?? this.detecting,
    message: message,
  );

  @override
  bool operator ==(Object other) =>
      other is CameraSessionState &&
      other.phase == phase &&
      other.status == status &&
      other.config == config &&
      other.lastEvent == lastEvent &&
      other.liveEventCount == liveEventCount &&
      other.detecting == detecting &&
      other.message == message;

  @override
  int get hashCode => Object.hash(
    phase,
    status,
    config,
    lastEvent,
    liveEventCount,
    detecting,
    message,
  );
}

/// One camera, for as long as its screen is open: finds it, connects, and
/// passes on its status, events and commands.
class CameraSessionCubit extends Cubit<CameraSessionState> {
  CameraSessionCubit(
    this._service,
    this.cameraId, {
    this.searchTimeout = const Duration(minutes: 6),
    this.detectionTimeout = const Duration(seconds: 90),
  }) : super(const CameraSessionState());

  final CameraService _service;
  final String cameraId;

  /// Covers the default wake-up interval (5 min) plus a margin.
  final Duration searchTimeout;

  /// If no result arrives, stop waiting for it after this long. Covers the
  /// classification plus the longest recording (60 s).
  final Duration detectionTimeout;

  CameraConnection? _connection;
  final _connectionSubscriptions = <StreamSubscription<Object?>>[];
  Completer<bool>? _searching;
  Timer? _detection;

  /// Bumped by every [connect], [cancel] and [close]: work from an older
  /// attempt sees it changed and stops.
  int _attempt = 0;

  static const notFoundMessage =
      'Camera not found. Wave in front of its motion sensor to wake it up, '
      'then try again.';
  static const searchFailedMessage =
      'Could not look for the camera. Check that Bluetooth is on.';
  static const connectFailedMessage = 'Could not connect to the camera';
  static const lostMessage = 'Connection lost';

  /// Waits for the camera to advertise, connects, and reads its
  /// configuration.
  Future<void> connect() async {
    final attempt = ++_attempt;
    await _dropConnection();
    _emit(
      CameraSessionState(
        phase: SessionPhase.searching,
        config: state.config,
        lastEvent: state.lastEvent,
        liveEventCount: state.liveEventCount,
      ),
    );

    final bool found;
    try {
      found = await _waitUntilFound();
    } catch (_) {
      if (attempt == _attempt) _fail(searchFailedMessage);
      return;
    }
    if (attempt != _attempt) return;
    if (!found) {
      _fail(notFoundMessage);
      return;
    }

    _emit(state.copyWith(phase: SessionPhase.connecting));
    CameraConnection? connection;
    try {
      connection = await _service.connect(cameraId);
      if (attempt != _attempt) {
        await connection.close();
        return;
      }
      final config = await connection.readConfig();
      final event = await _lastEventOrNull(connection);
      if (attempt != _attempt) {
        await connection.close();
        return;
      }
      _attach(connection);
      _emit(
        CameraSessionState(
          phase: SessionPhase.connected,
          status: connection.lastStatus,
          config: config,
          lastEvent: event ?? state.lastEvent,
          liveEventCount: state.liveEventCount,
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Connect failed: $error\n$stackTrace');
      await connection?.close();
      if (attempt == _attempt) _fail(connectFailedMessage);
    }
  }

  Future<bool> _waitUntilFound() async {
    final found = _searching = Completer<bool>();
    final search = _service
        .search(cameraId, timeout: searchTimeout)
        .listen(
          (_) {
            if (!found.isCompleted) found.complete(true);
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!found.isCompleted) found.completeError(error, stackTrace);
          },
          onDone: () {
            if (!found.isCompleted) found.complete(false);
          },
        );
    try {
      return await found.future;
    } finally {
      _searching = null;
      // Not awaited: a finished stream's cancel may never complete, and the
      // adapter stops any scan itself before connecting.
      unawaited(search.cancel());
    }
  }

  /// Nice to show, but not worth failing the connection over.
  static Future<CameraEvent?> _lastEventOrNull(
    CameraConnection connection,
  ) async {
    try {
      return await connection.lastEvent();
    } catch (_) {
      return null;
    }
  }

  void _attach(CameraConnection connection) {
    _connection = connection;
    _connectionSubscriptions
      ..add(connection.status.listen((s) => _emit(state.copyWith(status: s))))
      ..add(connection.events.listen(_onEvent));
    connection.lost.then((_) async {
      if (_connection != connection) return; // ended on purpose meanwhile
      await _dropConnection();
      _fail(lostMessage);
    });
  }

  /// Stops looking for the camera, or disconnects.
  Future<void> cancel() async {
    _attempt++;
    _stopSearching();
    await _dropConnection();
    _emit(_idle(null));
  }

  CameraConnection get _connected =>
      _connection ?? (throw const CameraDisconnectedException());

  // `async`, so "not connected" comes back as a failed Future like any other
  // failure, instead of being thrown before the caller gets a Future.
  Future<Duration> ping() async => _connected.ping();

  /// Returns the configuration as the camera stored it.
  Future<CameraConfig> applyConfig(CameraConfig config) async {
    final stored = await _connected.applyConfig(config);
    _emit(state.copyWith(config: stored));
    return stored;
  }

  /// Turns on the camera's Wi-Fi for live video; see
  /// [CameraConnection.enableWifi].
  Future<WifiAccess> enableWifi() async => _connected.enableWifi();

  Future<void> disableWifi() async => _connected.disableWifi();

  void _onEvent(CameraEvent event) {
    _detection?.cancel();
    _emit(
      state.copyWith(
        lastEvent: event,
        liveEventCount: state.liveEventCount + 1,
        detecting: false,
      ),
    );
  }

  /// Starts a detection. Until its result arrives (or [detectionTimeout]
  /// passes), [CameraSessionState.detecting] is true: the camera is busy.
  Future<void> trigger() async {
    await _connected.trigger();
    _detection?.cancel();
    _detection = Timer(
      detectionTimeout,
      () => _emit(state.copyWith(detecting: false)),
    );
    _emit(state.copyWith(detecting: true));
  }

  Future<void> sleep() =>
      _endWith((connection) => connection.sleep(), 'The camera went to sleep.');

  Future<void> reboot() => _endWith(
    (connection) => connection.reboot(),
    'The camera is restarting. Connect again in a few seconds.',
  );

  /// Runs a command that ends the connection, so the disconnect that
  /// follows isn't reported as lost.
  Future<void> _endWith(
    Future<void> Function(CameraConnection connection) command,
    String message,
  ) async {
    final connection = _connected;
    _attempt++;
    _detach();
    try {
      await command(connection);
      _emit(_idle(message));
    } catch (_) {
      _emit(_idle(null));
      rethrow;
    } finally {
      await connection.close();
    }
  }

  void _stopSearching() {
    final searching = _searching;
    if (searching != null && !searching.isCompleted) searching.complete(false);
  }

  /// Stops listening to the connection, without closing it.
  ///
  /// Synchronous on purpose: nothing needs to wait for the cancels, and
  /// awaiting them first could hold up closing the connection behind them.
  void _detach() {
    _connection = null;
    _detection?.cancel();
    for (final subscription in _connectionSubscriptions) {
      unawaited(subscription.cancel());
    }
    _connectionSubscriptions.clear();
  }

  Future<void> _dropConnection() async {
    final connection = _connection;
    _detach();
    await connection?.close();
  }

  CameraSessionState _idle(String? message) => CameraSessionState(
    config: state.config,
    lastEvent: state.lastEvent,
    liveEventCount: state.liveEventCount,
    message: message,
  );

  void _fail(String message) => _emit(
    CameraSessionState(
      phase: SessionPhase.failed,
      config: state.config,
      lastEvent: state.lastEvent,
      liveEventCount: state.liveEventCount,
      message: message,
    ),
  );

  void _emit(CameraSessionState next) {
    if (!isClosed) emit(next);
  }

  /// Leaving the screen ends the connection.
  @override
  Future<void> close() async {
    _attempt++;
    _stopSearching();
    await _dropConnection();
    return super.close();
  }
}
