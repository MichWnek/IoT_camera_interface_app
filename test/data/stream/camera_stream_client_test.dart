import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the camera's two HTTP servers, on one local port.
///
/// Started once per file and [reset] between tests: binding a server can
/// take seconds on some machines (seen on WSL).
class FakeCameraServer {
  late final HttpServer _server;

  /// Answers `/stream`; the default sends MJPEG like the firmware.
  late Future<void> Function(HttpResponse response) onStream;

  /// Completes when a client hangs up on [sendPictures].
  late Completer<void> hungUp;

  /// Answers `/status`.
  late int statusCode;
  late bool answerStatus;

  /// Back to answering like a working camera, with no streams left open.
  void reset() {
    for (final socket in _streams) {
      socket.destroy();
    }
    _streams.clear();
    onStream = sendPictures();
    hungUp = Completer<void>();
    statusCode = HttpStatus.ok;
    answerStatus = true;
  }

  Future<void> start() async {
    reset();
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/status':
          if (!answerStatus) return; // never answers
          response
            ..statusCode = statusCode
            ..write('{"bat":-1}');
          await response.close();
        case '/stream':
          await onStream(response);
        default:
          response.statusCode = HttpStatus.notFound;
          await response.close();
      }
    });
  }

  WifiAccess get access => accessAt(_server.port);

  /// Streams from [sendPictures]: the server doesn't close them itself.
  final _streams = <Socket>[];

  Future<void> stop() async {
    reset();
    await _server.close(force: true);
  }

  /// Sends [count] pictures (`[i, i, i]`), then keeps the connection open
  /// or, with [thenClose], closes it.
  ///
  /// Writes the raw HTTP itself, chunk by chunk like the firmware's
  /// `httpd_resp_send_chunk`. Through `HttpResponse`, small chunks are held
  /// back even after `flush()`, and a client hanging up is never reported.
  Future<void> Function(HttpResponse) sendPictures({
    int count = 1000,
    Duration interval = const Duration(milliseconds: 5),
    bool thenClose = false,
  }) => (response) async {
    final socket = await response.detachSocket(writeHeaders: false);
    _streams.add(socket);
    // This test's: sockets left from an earlier test, destroyed by reset(),
    // must not complete a later test's.
    final hungUp = this.hungUp;
    var open = true;
    void hangUp() {
      open = false;
      if (!hungUp.isCompleted) hungUp.complete();
    }

    socket.listen((_) {}, onDone: hangUp, onError: (Object _) => hangUp());
    socket.done.ignore(); // "broken pipe" once the client has gone

    socket.write(
      'HTTP/1.1 200 OK\r\n'
      'Content-Type: multipart/x-mixed-replace;boundary=camtrapframe\r\n'
      'Transfer-Encoding: chunked\r\n\r\n',
    );
    for (var i = 0; i < count && open; i++) {
      final part =
          ascii.encode(
            '\r\n--camtrapframe\r\nContent-Type: image/jpeg\r\n'
            'Content-Length: 3\r\n\r\n',
          ) +
          [i % 256, i % 256, i % 256];
      socket
        ..write('${part.length.toRadixString(16)}\r\n')
        ..add(part)
        ..write('\r\n');
      await Future<void>.delayed(interval);
    }
    if (thenClose && open) {
      socket.write('0\r\n\r\n');
      await socket.close();
    }
  };
}

/// The camera's addresses, as if it were on this computer at [port].
WifiAccess accessAt(int port) => WifiAccess(
  mode: WifiMode.homeNetwork,
  ssid: 'Test',
  password: '',
  ip: '127.0.0.1',
  httpPort: port,
  streamUri: Uri.parse('http://127.0.0.1:$port/stream'),
);

void main() {
  final camera = FakeCameraServer();
  late HttpCameraStreamClient client;

  /// A port nobody listens on: bound once, then closed.
  late WifiAccess nobodyThere;

  setUpAll(() async {
    await camera.start();
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    nobodyThere = accessAt(closed.port);
    await closed.close();
  });

  tearDownAll(() => camera.stop());

  setUp(() {
    camera.reset();
    client = HttpCameraStreamClient(
      reachTimeout: const Duration(milliseconds: 300),
      frameTimeout: const Duration(milliseconds: 300),
    );
  });

  group('frames', () {
    test('gives the pictures in order', () async {
      final frames = await client.frames(camera.access).take(3).toList();

      expect(frames, [
        [0, 0, 0],
        [1, 1, 1],
        [2, 2, 2],
      ]);
    });

    test('cancelling hangs up, so the camera stops sending', () async {
      await client.frames(camera.access).first;

      // The server keeps sending (1000 pictures, 5 s) unless writing fails.
      await expectLater(
        camera.hungUp.future.timeout(const Duration(seconds: 2)),
        completes,
      );
    });

    test('a 503 fails with the camera\'s reason', () async {
      camera.onStream = (response) async {
        response
          ..statusCode = HttpStatus.serviceUnavailable
          ..write('camera not available (send WAKE_UP or check wiring)');
        await response.close();
      };

      await expectLater(
        client.frames(camera.access).toList(),
        throwsA(
          isA<CameraStreamException>()
              .having((e) => e.cameraNotReady, 'cameraNotReady', isTrue)
              .having(
                (e) => e.message,
                'message',
                'camera not available (send WAKE_UP or check wiring)',
              ),
        ),
      );
    });

    test('ends without an error when the camera closes the stream', () async {
      camera.onStream = camera.sendPictures(count: 2, thenClose: true);

      expect(await client.frames(camera.access).toList(), hasLength(2));
    });

    test('fails with a timeout when pictures stop coming', () async {
      // One picture, then the connection stays open with nothing on it.
      camera.onStream = camera.sendPictures(count: 1);
      final events = <Object>[];
      final done = Completer<void>();

      client
          .frames(camera.access)
          .listen(events.add, onError: events.add, onDone: done.complete);
      await done.future;

      expect(events, [
        [0, 0, 0],
        isA<TimeoutException>(),
      ]);
    });

    test('fails when the answer is not MJPEG', () async {
      camera.onStream = (response) async {
        response.headers.contentType = ContentType.html;
        response.write('<html></html>');
        await response.close();
      };

      await expectLater(
        client.frames(camera.access).toList(),
        throwsFormatException,
      );
    });

    test('fails when nobody listens at the address', () async {
      await expectLater(
        client.frames(nobodyThere).toList(),
        throwsA(isA<SocketException>()),
      );
    });
  });

  group('isReachable', () {
    test('is true when /status answers', () async {
      expect(await client.isReachable(camera.access), isTrue);
    });

    test('is false when /status fails', () async {
      camera.statusCode = HttpStatus.internalServerError;

      expect(await client.isReachable(camera.access), isFalse);
    });

    test('is false when /status never answers', () async {
      camera.answerStatus = false;

      expect(await client.isReachable(camera.access), isFalse);
    });

    test('is false when nobody listens at the address', () async {
      expect(await client.isReachable(nobodyThere), isFalse);
    });
  });
}
