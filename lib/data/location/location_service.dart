import 'dart:async';

import 'package:camera_trap_app/core/geo.dart';

/// Whether the app can get the phone's position right now, and if not,
/// what the user can do about it.
enum LocationAvailability {
  ready,

  /// Location (GPS) is switched off in the phone's quick settings.
  serviceOff,

  /// The app hasn't been allowed to use location yet; it can ask.
  permissionRequired,

  /// The user refused and the system won't ask again; only app settings help.
  permissionDeniedForever,

  /// Android 12+ / iOS 14+: the user allowed only "approximate" location,
  /// which can be kilometres off: useless for finding a camera. Asking
  /// again offers to switch to precise.
  approximateOnly,
}

/// One position reading from the phone's GPS.
class GpsFix {
  const GpsFix({
    required this.point,
    required this.accuracyMeters,
    required this.time,
  });

  final GeoPoint point;

  /// The phone's own estimate: the true position is within this radius
  /// with about 68% probability. Typically 3–15 m outdoors, worse under
  /// trees or indoors.
  final double accuracyMeters;

  final DateTime time;

  @override
  bool operator ==(Object other) =>
      other is GpsFix &&
      other.point == point &&
      other.accuracyMeters == accuracyMeters &&
      other.time == time;

  @override
  int get hashCode => Object.hash(point, accuracyMeters, time);

  @override
  String toString() =>
      'GpsFix(${point.latitude}, ${point.longitude}, ±${accuracyMeters}m)';
}

/// The phone's position. The app only depends on this interface, so tests
/// and the `FAKE_CAMERAS` mode can replace the GPS.
abstract interface class LocationService {
  Future<LocationAvailability> availability();

  /// Shows the system prompt if it still can, and returns the availability
  /// afterwards.
  Future<LocationAvailability> requestPermission();

  /// Opens the settings page that fixes [problem]: the location settings
  /// when it's switched off, otherwise the app's own settings.
  Future<void> openSettings(LocationAvailability problem);

  /// Position readings, about one per second, for as long as it's listened
  /// to. The GPS is only on while there's a listener.
  Stream<GpsFix> fixes();
}

extension BestFix on LocationService {
  /// Listens to [LocationService.fixes] until one is at least as accurate as
  /// [targetAccuracyMeters], and returns it.
  ///
  /// GPS starts imprecise and improves over a few seconds, so each better
  /// reading is reported to [onProgress] (e.g. "±23 m"). If the target isn't
  /// reached within [timeout] the most accurate reading so far is returned,
  /// or null if there was none. When [cancel] completes first, it returns
  /// null. Either way the GPS is released.
  Future<GpsFix?> bestFix({
    double targetAccuracyMeters = 10,
    Duration timeout = const Duration(seconds: 20),
    void Function(GpsFix best)? onProgress,
    Future<void>? cancel,
  }) {
    final done = Completer<GpsFix?>();
    StreamSubscription<GpsFix>? subscription;
    Timer? timer;
    GpsFix? best;

    void stop() {
      timer?.cancel();
      subscription?.cancel();
    }

    void finish(GpsFix? result) {
      if (done.isCompleted) return;
      stop();
      done.complete(result);
    }

    subscription = fixes().listen(
      (fix) {
        final current = best;
        if (current == null || fix.accuracyMeters < current.accuracyMeters) {
          best = fix;
          onProgress?.call(fix);
        }
        if (fix.accuracyMeters <= targetAccuracyMeters) finish(best);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (done.isCompleted) return;
        stop();
        done.completeError(error, stackTrace);
      },
      onDone: () => finish(best),
    );
    timer = Timer(timeout, () => finish(best));
    cancel?.then((_) => finish(null));
    return done.future;
  }
}
