import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final access = FakeCameraService.wifi;

  test('the pictures are images Flutter can decode', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final picture in FakeCameraStreamClient.pictures) {
      final image = await decodeImageFromList(picture);
      expect((image.width, image.height), (16, 12));
    }
  });

  test('frames cycles through the pictures', () async {
    final client = FakeCameraStreamClient(frameInterval: Duration.zero);

    final frames = await client.frames(access).take(9).toList();

    expect(frames.first, FakeCameraStreamClient.pictures.first);
    expect(frames.last, FakeCameraStreamClient.pictures.first);
    expect(frames.toSet(), hasLength(8));
  });

  test('counts open streams until cancelled', () async {
    final client = FakeCameraStreamClient(frameInterval: Duration.zero);
    final subscription = client.frames(access).listen((_) {});
    await pumpEventQueue();

    expect(client.openStreams, 1);
    await subscription.cancel();
    expect(client.openStreams, 0);
  });

  test('is unreachable the given number of times first', () async {
    final client = FakeCameraStreamClient(reachableAfter: 2);

    expect(
      [for (var i = 0; i < 3; i++) await client.isReachable(access)],
      [false, false, true],
    );
    expect(client.reachChecks, 3);
  });

  test('fails with the given error, until it is cleared', () async {
    final client = FakeCameraStreamClient(
      frameInterval: Duration.zero,
      error: const CameraStreamException(503, 'camera not available'),
    );

    await expectLater(
      client.frames(access).first,
      throwsA(isA<CameraStreamException>()),
    );
    client.error = null;
    expect(await client.frames(access).first, isNotEmpty);
  });
}
