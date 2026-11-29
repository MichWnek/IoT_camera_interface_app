import 'dart:async';
import 'dart:math' as math;

import 'package:camera_trap_app/data/location/compass_service.dart';

/// A [CompassService] without a sensor, for tests and the `FAKE_CAMERAS`
/// mode.
///
/// Tests push readings with [emit]. The [demo] version slowly sways back and
/// forth, as a phone held in the hand does.
class FakeCompassService implements CompassService {
  FakeCompassService({this.hasCompass = true});

  factory FakeCompassService.demo() =>
      FakeCompassService().._demoInterval = const Duration(milliseconds: 100);

  /// False: [readings] reports a phone without a compass.
  final bool hasCompass;

  Duration? _demoInterval;
  Timer? _demoTimer;
  late final _readings = StreamController<CompassReading?>.broadcast(
    onListen: _startDemo,
    onCancel: () => _demoTimer?.cancel(),
  );

  bool get isListening => _readings.hasListener;

  void emit(CompassReading? reading) => _readings.add(reading);

  @override
  Stream<CompassReading?> readings() =>
      hasCompass ? _readings.stream : Stream.value(null);

  void _startDemo() {
    final interval = _demoInterval;
    if (interval == null) return;
    var tick = 0;
    _demoTimer = Timer.periodic(interval, (_) {
      tick++;
      final heading = (20 + 40 * math.sin(tick / 30)) % 360;
      emit(CompassReading(heading: heading));
    });
  }
}
