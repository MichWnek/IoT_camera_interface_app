import 'package:camera_trap_app/data/stream/wifi_network.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(
    () => messenger.setMockMethodCallHandler(PlatformWifiNetwork.channel, null),
  );

  test('calls MainActivity.kt\'s methods by their names', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(PlatformWifiNetwork.channel, (
      call,
    ) async {
      calls.add(call.method);
      return null;
    });
    const network = PlatformWifiNetwork();

    await network.bind();
    await network.openSettings();
    await network.unbind();

    expect(calls, ['bind', 'openSettings', 'unbind']);
  });

  test('does nothing where the channel is missing (not Android)', () async {
    // No handler: invoking throws MissingPluginException, as on iOS.
    const network = PlatformWifiNetwork();

    await expectLater(network.bind(), completes);
    await expectLater(network.unbind(), completes);
    await expectLater(network.openSettings(), completes);
  });

  test('passes on other failures', () async {
    messenger.setMockMethodCallHandler(
      PlatformWifiNetwork.channel,
      (call) async => throw PlatformException(code: 'denied'),
    );

    await expectLater(
      const PlatformWifiNetwork().bind(),
      throwsA(isA<PlatformException>()),
    );
  });
}
