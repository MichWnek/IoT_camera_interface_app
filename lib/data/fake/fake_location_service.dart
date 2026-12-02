import 'dart:async';
import 'dart:math' as math;

import 'package:camera_trap_app/data/location/location_service.dart';

/// A [LocationService] without GPS, for tests and the `FAKE_CAMERAS` mode.
///
/// Tests push readings with [emit] and set [availabilityResult]. The [demo]
/// version produces readings by itself.
class FakeLocationService implements LocationService {
  FakeLocationService({
    this.availabilityResult = LocationAvailability.ready,
    this.afterRequest,
  });

  /// Stands a few hundred metres from the sample cameras, with the accuracy
  /// improving from ±40 m to ±5 m as a real GPS does after starting.
  factory FakeLocationService.demo() =>
      FakeLocationService().._demoInterval = const Duration(seconds: 1);

  /// What [availability] returns.
  LocationAvailability availabilityResult;

  /// What [requestPermission] switches [availabilityResult] to, as if the
  /// user answered the prompt; null leaves it as it is.
  LocationAvailability? afterRequest;

  int permissionRequests = 0;
  final openedSettings = <LocationAvailability>[];

  Duration? _demoInterval;
  Timer? _demoTimer;
  late final _fixes = StreamController<GpsFix>.broadcast(
    onListen: _startDemo,
    onCancel: () => _demoTimer?.cancel(),
  );

  /// Whether anything listens to [fixes], i.e. the GPS would be on.
  bool get isListening => _fixes.hasListener;

  /// Sends [fix] to whoever listens to [fixes].
  void emit(GpsFix fix) => _fixes.add(fix);

  void emitError(Object error) => _fixes.addError(error);

  @override
  Future<LocationAvailability> availability() async => availabilityResult;

  @override
  Future<LocationAvailability> requestPermission() async {
    permissionRequests++;
    availabilityResult = afterRequest ?? availabilityResult;
    return availabilityResult;
  }

  @override
  Future<void> openSettings(LocationAvailability problem) async {
    openedSettings.add(problem);
  }

  @override
  Stream<GpsFix> fixes() => _fixes.stream;

  void _startDemo() {
    final interval = _demoInterval;
    if (interval == null) return;
    var tick = 0;
    _demoTimer = Timer.periodic(interval, (_) {
      tick++;
      // A little wobble, as real readings have.
      final wobble = 0.00002 * math.sin(tick.toDouble());
      emit(
        GpsFix(
          point: (latitude: 50.0655 + wobble, longitude: 19.9150 - wobble),
          accuracyMeters: math.max(5, 40 - 5.0 * tick),
          time: DateTime.now(),
        ),
      );
    });
  }
}
