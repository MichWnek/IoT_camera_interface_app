import 'package:camera_trap_app/data/ble/flutter_blue_plus_adapter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

PlatformException busy() => PlatformException(
  code: 'writeCharacteristic',
  message:
      'gatt.writeCharacteristic() returned 201 : '
      'ERROR_GATT_WRITE_REQUEST_BUSY',
);

void main() {
  test('retries while busy, then returns the result', () async {
    var calls = 0;
    final result = await retryIfBusy(() async {
      calls++;
      if (calls < 3) throw busy();
      return 'ok';
    }, delay: Duration.zero);

    expect(result, 'ok');
    expect(calls, 3);
  });

  test('gives up after the last attempt', () async {
    var calls = 0;
    await expectLater(
      retryIfBusy<void>(
        () async {
          calls++;
          throw busy();
        },
        attempts: 3,
        delay: Duration.zero,
      ),
      throwsA(isA<PlatformException>()),
    );
    expect(calls, 3);
  });

  test('rethrows other errors at once', () async {
    var calls = 0;
    await expectLater(
      retryIfBusy<void>(() async {
        calls++;
        throw PlatformException(
          code: 'read',
          message: 'GATT_READ_NOT_PERMITTED',
        );
      }, delay: Duration.zero),
      throwsA(isA<PlatformException>()),
    );
    expect(calls, 1);
  });
}
