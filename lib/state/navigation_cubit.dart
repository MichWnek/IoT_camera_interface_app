import 'dart:async';

import 'package:camera_trap_app/core/geo.dart';
import 'package:camera_trap_app/data/location/compass_service.dart';
import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

@immutable
class NavigationState {
  const NavigationState({
    required this.targetId,
    this.availability,
    this.fix,
    this.gpsFailed = false,
    this.heading,
    this.compassAvailable = true,
    this.needsCalibration = false,
  });

  /// The camera being navigated to.
  final String targetId;

  /// Whether the GPS can be used; null while that's being checked.
  final LocationAvailability? availability;

  /// The phone's latest position; null until the first one arrives.
  final GpsFix? fix;

  /// The GPS stopped with an error; [NavigationCubit.recheck] tries again.
  final bool gpsFailed;

  /// Where the top of the phone points, smoothed, in degrees from magnetic
  /// north; null until the compass has said something, or without one.
  final double? heading;

  /// False once it's clear this phone has no compass: the screen then shows
  /// a north-up dial.
  final bool compassAvailable;

  /// The phone reports its compass as unreliable: worth a hint to move it
  /// in a figure 8.
  final bool needsCalibration;

  bool get gpsReady => availability == LocationAvailability.ready;

  /// Can't clear fields: [fix] and [heading] only ever get newer, and the
  /// cubit builds a new state where something has to go back to null.
  NavigationState copyWith({
    String? targetId,
    LocationAvailability? availability,
    GpsFix? fix,
    bool? gpsFailed,
    double? heading,
    bool? compassAvailable,
    bool? needsCalibration,
  }) => NavigationState(
    targetId: targetId ?? this.targetId,
    availability: availability ?? this.availability,
    fix: fix ?? this.fix,
    gpsFailed: gpsFailed ?? this.gpsFailed,
    heading: heading ?? this.heading,
    compassAvailable: compassAvailable ?? this.compassAvailable,
    needsCalibration: needsCalibration ?? this.needsCalibration,
  );

  @override
  bool operator ==(Object other) =>
      other is NavigationState &&
      other.targetId == targetId &&
      other.availability == availability &&
      other.fix == fix &&
      other.gpsFailed == gpsFailed &&
      other.heading == heading &&
      other.compassAvailable == compassAvailable &&
      other.needsCalibration == needsCalibration;

  @override
  int get hashCode => Object.hash(
    targetId,
    availability,
    fix,
    gpsFailed,
    heading,
    compassAvailable,
    needsCalibration,
  );

  @override
  String toString() =>
      'NavigationState($targetId, $availability, $fix, '
      'gpsFailed: $gpsFailed, heading: $heading, '
      'compass: $compassAvailable, calibrate: $needsCalibration)';
}

/// The phone's position and heading for the navigation screen, for as long
/// as it's open: the GPS and compass are only on while this cubit listens.
///
/// Distance and bearing to the target aren't kept here: the screen works
/// them out from [NavigationState.fix] and the target's stored location in
/// `CamerasCubit`, so there's one source of truth for where cameras are.
class NavigationCubit extends Cubit<NavigationState> {
  NavigationCubit({
    required this._location,
    required this._compass,
    required String targetId,
    double smoothing = 0.2,
    this.minHeadingChange = 0.5,
  }) : _smoother = HeadingSmoother(smoothing: smoothing),
       super(NavigationState(targetId: targetId));

  final LocationService _location;
  final CompassService _compass;
  final HeadingSmoother _smoother;

  /// Smaller heading changes aren't emitted: the compass reports many times
  /// a second, and redrawing the dial for a fraction of a degree is wasted.
  final double minHeadingChange;

  StreamSubscription<GpsFix>? _fixes;
  StreamSubscription<CompassReading?>? _readings;

  /// Starts the compass, and the GPS if it can be used. Call once when the
  /// screen opens.
  Future<void> start() async {
    _readings ??= _compass.readings().listen(_onReading);
    await recheck();
  }

  /// Checks the GPS again and (re)starts it if it can be used: after the
  /// user comes back from the settings, or to retry after an error.
  Future<void> recheck() async {
    final availability = await _location.availability();
    _onAvailability(availability);
  }

  /// Shows the system prompt (also to switch from approximate to precise),
  /// then starts the GPS if allowed.
  Future<void> requestPermission() async {
    final availability = await _location.requestPermission();
    _onAvailability(availability);
  }

  /// Opens the settings that fix the current GPS problem. Coming back
  /// should be followed by [recheck].
  Future<void> openSettings() async {
    final availability = state.availability;
    if (availability == null || availability == LocationAvailability.ready) {
      return;
    }
    await _location.openSettings(availability);
  }

  void selectTarget(String cameraId) {
    if (isClosed) return;
    emit(state.copyWith(targetId: cameraId));
  }

  void _onAvailability(LocationAvailability availability) {
    if (isClosed) return;
    final ready = availability == LocationAvailability.ready;
    if (!ready) {
      _stopGps();
    } else {
      _fixes ??= _location.fixes().listen(
        (fix) {
          if (!isClosed) emit(state.copyWith(fix: fix, gpsFailed: false));
        },
        onError: (Object error) {
          debugPrint('Navigation: GPS failed: $error');
          _stopGps();
          if (!isClosed) emit(state.copyWith(gpsFailed: true));
        },
      );
    }
    emit(
      state.copyWith(
        availability: availability,
        gpsFailed: ready ? false : state.gpsFailed,
      ),
    );
  }

  void _onReading(CompassReading? reading) {
    if (isClosed) return;
    if (reading == null) {
      // No compass. Start afresh if one shows up after all.
      _smoother.reset();
      emit(
        NavigationState(
          targetId: state.targetId,
          availability: state.availability,
          fix: state.fix,
          gpsFailed: state.gpsFailed,
          compassAvailable: false,
        ),
      );
      return;
    }
    final heading = _smoother.add(reading.heading);
    final previous = state.heading;
    final moved =
        previous == null ||
        signedAngleDelta(previous, heading).abs() >= minHeadingChange;
    if (!moved &&
        state.compassAvailable &&
        state.needsCalibration == reading.needsCalibration) {
      return;
    }
    emit(
      state.copyWith(
        heading: moved ? heading : previous,
        compassAvailable: true,
        needsCalibration: reading.needsCalibration,
      ),
    );
  }

  void _stopGps() {
    // Not awaited: a broadcast subscription's cancel may complete only
    // later, and nothing depends on it.
    unawaited(_fixes?.cancel());
    _fixes = null;
  }

  @override
  Future<void> close() {
    _stopGps();
    unawaited(_readings?.cancel());
    _readings = null;
    return super.close();
  }
}
