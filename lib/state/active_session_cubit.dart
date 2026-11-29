import 'dart:async';

import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The one camera the app is connected to, or trying to connect to: its
/// [CameraSessionCubit], or null when there is none.
///
/// Lives for the whole app, above the screens, so a connection made on the
/// dashboard carries on into the camera's screen and back. One camera at a
/// time: opening another ends the current one's connection. (A camera left
/// awake goes back to sleep by itself after 5 minutes.)
///
/// Whatever the active camera reports is kept in [CamerasCubit] as its last
/// known status and configuration, so the dashboard shows it, and the camera
/// is marked offline when its connection ends.
class ActiveSessionCubit extends Cubit<CameraSessionCubit?> {
  ActiveSessionCubit({
    required CameraService service,
    required this._cameras,
    CameraSessionCubit Function(String cameraId)? createSession,
  }) : _createSession =
           createSession ?? ((id) => CameraSessionCubit(service, id)),
       super(null);

  final CamerasCubit _cameras;
  final CameraSessionCubit Function(String cameraId) _createSession;
  StreamSubscription<CameraSessionState>? _watching;

  /// The session of [cameraId] if it's the active camera, otherwise null.
  CameraSessionCubit? sessionOf(String cameraId) {
    final session = state;
    return session != null && session.cameraId == cameraId ? session : null;
  }

  /// Makes [cameraId] the active camera and returns its session, without
  /// connecting. If it's already active, its session is returned as it is.
  CameraSessionCubit open(String cameraId) {
    final current = sessionOf(cameraId);
    if (current != null) return current;
    final previous = state;
    final session = _createSession(cameraId);
    _watch(session);
    emit(session);
    if (previous != null) unawaited(_end(previous));
    return session;
  }

  /// Connects to [cameraId], ending another camera's connection first.
  Future<void> connect(String cameraId) => open(cameraId).connect();

  /// Ends the active camera's connection, or the search for it. No camera
  /// is active afterwards.
  Future<void> disconnect() async {
    final session = state;
    if (session == null) return;
    final watching = _watching;
    _watching = null;
    emit(null);
    // Started before anything is awaited, as in [close].
    final ending = _end(session);
    await watching?.cancel();
    await ending;
  }

  void _watch(CameraSessionCubit session) {
    unawaited(_watching?.cancel());
    final id = session.cameraId;
    var previous = session.state;
    _watching = session.stream.listen((current) {
      final status = current.status;
      if (status != null && status != previous.status) {
        _cameras.recordStatus(id, status);
      }
      final config = current.config;
      if (config != null && config != previous.config) {
        _cameras.recordConfig(id, config);
      }
      if (previous.isConnected && !current.isConnected) {
        _cameras.markOffline(id);
      }
      previous = current;
    });
  }

  /// Closing a session ends its connection without emitting a disconnected
  /// state, so the camera is marked offline here.
  ///
  /// Marked first, synchronously: when the app shuts down, [CamerasCubit]
  /// is closed right after this cubit and can't take changes any more.
  Future<void> _end(CameraSessionCubit session) async {
    final offline = _cameras.isClosed
        ? null
        : _cameras.markOffline(session.cameraId);
    await session.close();
    await offline;
  }

  @override
  Future<void> close() async {
    final session = state;
    // Started before anything is awaited: closing the connection then
    // happens right away, when the app (or a test) tears down, rather than
    // a moment later.
    final ending = session == null ? null : _end(session);
    await _watching?.cancel();
    await ending;
    return super.close();
  }
}
