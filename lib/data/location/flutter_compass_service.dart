import 'package:camera_trap_app/core/geo.dart';
import 'package:camera_trap_app/data/location/compass_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_compass/flutter_compass.dart';

/// [CompassService] on the phone's sensors, through the `flutter_compass`
/// plugin. On Android it uses the fused rotation-vector sensor, so the
/// heading stays right when the phone is tilted.
class FlutterCompassService implements CompassService {
  const FlutterCompassService();

  @override
  Stream<CompassReading?> readings() {
    final events = FlutterCompass.events;
    if (events == null) return Stream.value(null);
    // The plugin sends nothing at all on a phone without a compass.
    return reportMissingCompass(
      events.map(readingFrom).where((r) => r != null).cast<CompassReading>(),
    );
  }

  /// The plugin's event as a [CompassReading], or null if it has no heading.
  @visibleForTesting
  static CompassReading? readingFrom(CompassEvent event) {
    final heading = event.heading;
    if (heading == null) return null;
    return CompassReading(
      // Normalised: platforms differ on -180..180 vs 0..360.
      heading: normalizeDegrees(heading),
      // The plugin reports Android's "unreliable" sensor status as no
      // accuracy at all.
      needsCalibration: event.accuracy == null,
    );
  }
}
