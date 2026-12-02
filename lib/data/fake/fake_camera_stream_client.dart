import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';

/// Simulated camera video for development and tests: no Wi-Fi needed.
///
/// Sends small PNGs (16×12, grey with a bright bar moving across) rather
/// than JPEGs: Flutter shows either the same way.
class FakeCameraStreamClient implements CameraStreamClient {
  FakeCameraStreamClient({
    this.frameInterval = const Duration(milliseconds: 200),
    this.reachableAfter = 0,
    this.error,
  });

  final Duration frameInterval;

  /// [isReachable] says no this many times first, as while the user is
  /// still joining the camera's network.
  final int reachableAfter;

  /// [frames] fails with this instead of sending pictures, e.g. a 503
  /// [CameraStreamException]. Set it to null to let a retry work.
  Object? error;

  /// How many times [isReachable] was asked.
  int reachChecks = 0;

  /// Streams listened to and not cancelled yet.
  int openStreams = 0;

  static final pictures = List<Uint8List>.unmodifiable([
    for (final png in _pngs) base64Decode(png),
  ]);

  @override
  Future<bool> isReachable(WifiAccess access) async =>
      ++reachChecks > reachableAfter;

  @override
  Stream<Uint8List> frames(WifiAccess access) {
    final error = this.error;
    if (error != null) return Stream.error(error);

    // A controller and a timer rather than an async* function: cancelling
    // an async* stream doesn't finish under widget tests' fake time, which
    // would leave the stream counted as open.
    Timer? timer;
    late final StreamController<Uint8List> controller;
    controller = StreamController<Uint8List>(
      onListen: () {
        openStreams++;
        var next = 0;
        controller.add(pictures[next]);
        timer = Timer.periodic(frameInterval, (_) {
          next = (next + 1) % pictures.length;
          controller.add(pictures[next]);
        });
      },
      onCancel: () {
        timer?.cancel();
        openStreams--;
      },
    );
    return controller.stream;
  }

  static const _pngs = [
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mN49szAxMLGwcXDJyAkIiYhhWHoCgAALuhGIRfiwJoAAAAASUVORK5CYII=',
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mPQ0Hn2zMLGwcXDJyAkIiYhhWHoCgAAu1lFYSTkcfMAAAAASUVORK5CYII=',
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mPQ0DEwefbMwcXDJyAkIiYhhWHoCgAAStlEodL9il0AAAAASUVORK5CYII=',
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mPQ0DEwsbB59szDJyAkIiYhhWHoCgAA3UpD4TckOyQAAAAASUVORK5CYII=',
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mPQ0DEwsbBxcHn2LCAkIiYhhWHoCgAAcspDIWyY4U4AAAAASUVORK5CYII=',
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mPQ0DEwsbBxcPHwefYsIiYhhWHoCgAAC0pCYYnuUbMAAAAASUVORK5CYII=',
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mPQ0DEwsbBxcPHwCQh59iwhhWHoCgAAprtBoWiorOUAAAAASUVORK5CYII=',
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAAAAABOjGJdAAAAHUlEQVR42mPQ0DEwsbBxcPHwCQiJiHn2jGHoCgAARTtA4XU3/h8AAAAASUVORK5CYII=',
  ];
}
