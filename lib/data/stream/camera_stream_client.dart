import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:camera_trap_app/data/stream/mjpeg_decoder.dart';

/// The camera's video over Wi-Fi, once the phone is on the camera's network.
///
/// Screens and cubits depend on this interface so tests and the
/// `FAKE_CAMERAS` mode can use `FakeCameraStreamClient` instead.
abstract interface class CameraStreamClient {
  /// Whether the camera answers over Wi-Fi: true once the phone has joined
  /// its network. Never throws.
  Future<bool> isReachable(WifiAccess access);

  /// The live video, one encoded picture (JPEG) per event. Listening opens
  /// the connection and cancelling closes it.
  ///
  /// Fails with [CameraStreamException] when the camera refuses (503: its
  /// camera module isn't ready), [TimeoutException] when no picture arrives
  /// for a while, and [FormatException] when the data isn't MJPEG. Ends
  /// without an error when the camera closes the connection. Either way the
  /// stream is over: listen again to retry.
  Stream<Uint8List> frames(WifiAccess access);
}

/// The camera answered the video request with an error.
class CameraStreamException implements Exception {
  const CameraStreamException(this.statusCode, this.message);

  final int statusCode;

  /// The camera's explanation, e.g. "camera not available (send WAKE_UP or
  /// check wiring)". May be empty.
  final String message;

  /// The camera module is off or not responding; it may work after a retry.
  bool get cameraNotReady => statusCode == HttpStatus.serviceUnavailable;

  @override
  String toString() => 'Video refused ($statusCode): $message';
}

/// [CameraStreamClient] over HTTP, for the firmware's servers
/// (`wifi_stream.cpp`).
class HttpCameraStreamClient implements CameraStreamClient {
  HttpCameraStreamClient({
    this.reachTimeout = const Duration(seconds: 2),
    this.connectTimeout = const Duration(seconds: 5),
    this.frameTimeout = const Duration(seconds: 5),
  });

  /// How long [isReachable] waits for an answer.
  final Duration reachTimeout;

  /// How long [frames] waits for the camera to accept the request.
  final Duration connectTimeout;

  /// The longest gap between pictures before the video counts as frozen.
  /// The camera sends a few per second.
  final Duration frameTimeout;

  @override
  Future<bool> isReachable(WifiAccess access) async {
    final client = HttpClient()..connectionTimeout = reachTimeout;
    try {
      return await () async {
        final request = await client.getUrl(access.statusUri);
        final response = await request.close();
        await response.drain<void>();
        return response.statusCode == HttpStatus.ok;
      }().timeout(reachTimeout);
    } catch (_) {
      // Not on the camera's network (yet), or it didn't answer in time.
      return false;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Stream<Uint8List> frames(WifiAccess access) async* {
    // One client per stream: closing it with force is what hangs up, so the
    // camera sees the viewer leave and stops sending.
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await () async {
        final request = await client.getUrl(access.streamUri);
        return request.close();
      }().timeout(connectTimeout);

      if (response.statusCode != HttpStatus.ok) {
        throw CameraStreamException(response.statusCode, await _text(response));
      }
      final type = response.headers.contentType;
      if (type?.mimeType != 'multipart/x-mixed-replace') {
        throw FormatException('Expected MJPEG, got ${type?.mimeType}');
      }

      yield* response
          .transform(const MjpegDecoder())
          .timeout(
            frameTimeout,
            onTimeout: (sink) => sink
              ..addError(
                TimeoutException('No picture from the camera', frameTimeout),
              )
              ..close(),
          );
    } finally {
      client.close(force: true);
    }
  }

  /// The body of an error reply, or empty if it can't be read quickly.
  Future<String> _text(HttpClientResponse response) async {
    try {
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 2));
      return text.trim();
    } catch (_) {
      return '';
    }
  }
}
