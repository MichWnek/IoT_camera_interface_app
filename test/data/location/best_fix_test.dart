import 'dart:async';

import 'package:camera_trap_app/data/fake/fake_location_service.dart';
import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:flutter_test/flutter_test.dart';

GpsFix fix(double accuracy, {double latitude = 50}) => GpsFix(
  point: (latitude: latitude, longitude: 19),
  accuracyMeters: accuracy,
  time: DateTime(2026, 11, 29),
);

/// Lets the fake's stream deliver what was emitted.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeLocationService gps;

  setUp(() => gps = FakeLocationService());

  test('returns the first reading that reaches the target', () async {
    final result = gps.bestFix(targetAccuracyMeters: 10);
    await settle();

    gps.emit(fix(30));
    gps.emit(fix(8, latitude: 51));
    gps.emit(fix(3)); // after the target: ignored

    expect(await result, fix(8, latitude: 51));
  });

  test('reports only readings that are better than the best so far', () async {
    final progress = <double>[];
    final result = gps.bestFix(
      targetAccuracyMeters: 10,
      onProgress: (best) => progress.add(best.accuracyMeters),
    );
    await settle();

    gps.emit(fix(40));
    gps.emit(fix(25));
    gps.emit(fix(30)); // worse: not reported
    gps.emit(fix(9));

    await result;
    expect(progress, [40, 25, 9]);
  });

  test('on timeout returns the most accurate reading so far', () async {
    final result = gps.bestFix(
      targetAccuracyMeters: 5,
      timeout: const Duration(milliseconds: 50),
    );
    await settle();

    gps.emit(fix(25, latitude: 51));
    gps.emit(fix(40));

    expect(await result, fix(25, latitude: 51));
  });

  test('on timeout without any reading returns null', () async {
    final result = await gps.bestFix(timeout: const Duration(milliseconds: 20));

    expect(result, isNull);
  });

  test('cancelling returns null', () async {
    final cancel = Completer<void>();
    final result = gps.bestFix(cancel: cancel.future);
    await settle();
    gps.emit(fix(30));

    cancel.complete();

    expect(await result, isNull);
  });

  test('the GPS is released when done, however it ends', () async {
    final reached = gps.bestFix(targetAccuracyMeters: 10);
    await settle();
    expect(gps.isListening, isTrue);
    gps.emit(fix(5));
    await reached;
    await settle();
    expect(gps.isListening, isFalse, reason: 'after reaching the target');

    final cancel = Completer<void>();
    final cancelled = gps.bestFix(cancel: cancel.future);
    await settle();
    cancel.complete();
    await cancelled;
    await settle();
    expect(gps.isListening, isFalse, reason: 'after cancelling');

    await gps.bestFix(timeout: const Duration(milliseconds: 20));
    await settle();
    expect(gps.isListening, isFalse, reason: 'after the timeout');
  });

  test('a GPS error is passed on', () async {
    final result = gps.bestFix();
    await settle();

    gps.emitError(StateError('location switched off'));

    await expectLater(result, throwsStateError);
    await settle();
    expect(gps.isListening, isFalse);
  });
}
