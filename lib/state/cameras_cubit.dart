import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// App-wide source of truth for the saved cameras and what was last heard
/// from each.
///
/// Cameras sleep most of the time, so there's no live status for all of
/// them: the camera screen's session reports what a connected camera sends
/// ([recordStatus], [recordConfig]), and it's kept here and in the
/// repository to show once the camera sleeps again.
class CamerasCubit extends Cubit<CamerasState> {
  CamerasCubit(this._repository) : super(const CamerasLoading());

  final CameraRepository _repository;

  /// Loads the saved cameras. Also used to retry.
  Future<void> load() async {
    emit(const CamerasLoading());
    try {
      final cameras = await _repository.loadCameras();
      if (isClosed) return;
      // Nothing is connected yet, whatever was saved: it's all last known.
      emit(CamerasLoaded([for (final camera in cameras) _offline(camera)]));
    } catch (_) {
      if (isClosed) return;
      emit(const CamerasError("Couldn't load cameras"));
    }
  }

  bool isSaved(String id) => switch (state) {
    CamerasLoaded loaded => loaded.byId(id) != null,
    _ => false,
  };

  /// Saves a camera found nearby, or replaces the saved one with that id.
  Future<void> addCamera(CameraTrap camera) async {
    final current = state;
    if (current is! CamerasLoaded) return;
    final replaced = current.byId(camera.id) != null;
    emit(
      CamerasLoaded([
        for (final c in current.cameras) c.id == camera.id ? camera : c,
        if (!replaced) camera,
      ]),
    );
    await _save(camera);
  }

  /// Ignored for cameras that aren't saved.
  Future<void> recordStatus(String id, DeviceStatus status) =>
      _update(id, (camera) => camera.copyWith(status: status));

  /// Ignored for cameras that aren't saved.
  Future<void> recordConfig(String id, CameraConfig config) =>
      _update(id, (camera) => camera.copyWith(config: config));

  /// The user stored where the camera is, replacing any earlier location.
  /// Ignored for cameras that aren't saved.
  Future<void> recordLocation(String id, CameraLocation location) =>
      _update(id, (camera) => camera.copyWith(location: location));

  /// The connection ended: the status stays, as the last known one.
  Future<void> markOffline(String id) => _update(id, _offline);

  static CameraTrap _offline(CameraTrap camera) {
    final status = camera.status;
    if (status == null || !status.isOnline) return camera;
    return camera.copyWith(status: status.copyWith(isOnline: false));
  }

  Future<void> _update(
    String id,
    CameraTrap Function(CameraTrap camera) change,
  ) async {
    final current = state;
    if (current is! CamerasLoaded) return;
    final camera = current.byId(id);
    if (camera == null) return;
    final updated = change(camera);
    if (updated == camera) return;
    emit(
      CamerasLoaded([
        for (final c in current.cameras) c.id == id ? updated : c,
      ]),
    );
    await _save(updated);
  }

  /// The screen already shows the change; a failed save only loses it on
  /// restart, which isn't worth interrupting the user for.
  Future<void> _save(CameraTrap camera) async {
    try {
      await _repository.saveCamera(camera);
    } catch (e) {
      debugPrint('Could not save camera ${camera.id}: $e');
    }
  }
}
