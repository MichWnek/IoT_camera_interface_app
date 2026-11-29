import 'dart:async';

/// One reading from the phone's compass.
class CompassReading {
  const CompassReading({required this.heading, this.needsCalibration = false});

  /// Where the top of the phone points, 0–360° clockwise from **magnetic**
  /// north. (GPS bearings are from true north; in Poland the difference is
  /// about 6°, well within GPS error.)
  final double heading;

  /// The phone reports its compass as unreliable, e.g. near metal or after
  /// a magnet; moving the phone in a figure 8 recalibrates it.
  final bool needsCalibration;

  @override
  bool operator ==(Object other) =>
      other is CompassReading &&
      other.heading == heading &&
      other.needsCalibration == needsCalibration;

  @override
  int get hashCode => Object.hash(heading, needsCalibration);

  @override
  String toString() =>
      'CompassReading($heading°${needsCalibration ? ', uncalibrated' : ''})';
}

/// The phone's compass. The app only depends on this interface, so tests
/// and the `FAKE_CAMERAS` mode can replace the sensor.
abstract interface class CompassService {
  /// Readings for as long as it's listened to. A `null` means this phone
  /// has no compass (some cheap phones lack the magnetometer).
  Stream<CompassReading?> readings();
}

/// Passes [source] on, but adds a `null` ("no compass") if it stays silent
/// for [after].
///
/// Some compass plugins simply never send anything when the phone has no
/// sensor, rather than reporting an error. If readings arrive later anyway
/// they are passed on as usual.
Stream<CompassReading?> reportMissingCompass(
  Stream<CompassReading> source, {
  Duration after = const Duration(seconds: 3),
}) {
  late final StreamController<CompassReading?> controller;
  StreamSubscription<CompassReading>? subscription;
  Timer? timer;
  controller = StreamController<CompassReading?>(
    onListen: () {
      timer = Timer(after, () => controller.add(null));
      subscription = source.listen(
        (reading) {
          timer?.cancel();
          controller.add(reading);
        },
        onError: controller.addError,
        onDone: () {
          timer?.cancel();
          controller.close();
        },
      );
    },
    onPause: () => subscription?.pause(),
    onResume: () => subscription?.resume(),
    onCancel: () {
      timer?.cancel();
      return subscription?.cancel();
    },
  );
  return controller.stream;
}
