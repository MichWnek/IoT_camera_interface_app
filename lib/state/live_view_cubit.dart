import 'dart:async';

import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/wifi_network.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum LiveViewPhase {
  /// Asking the camera, over Bluetooth, to turn on its Wi-Fi.
  enablingWifi,

  /// Wi-Fi is on; waiting for the phone to join it. See
  /// [LiveViewState.access] for the network.
  waitingForNetwork,

  /// The camera answers over Wi-Fi; waiting for the first picture.
  starting,

  /// Pictures are arriving: see [LiveViewCubit.frames].
  streaming,

  /// See [LiveViewState.message]; [LiveViewCubit.retry] tries again.
  failed,
}

@immutable
class LiveViewState {
  const LiveViewState({
    this.phase = LiveViewPhase.enablingWifi,
    this.access,
    this.message,
  });

  final LiveViewPhase phase;

  /// The camera's network, once its Wi-Fi is on. Kept when something fails
  /// afterwards, so the screen can still show how to join it.
  final WifiAccess? access;

  /// For the user: what went wrong.
  final String? message;

  @override
  bool operator ==(Object other) =>
      other is LiveViewState &&
      other.phase == phase &&
      other.access == access &&
      other.message == message;

  @override
  int get hashCode => Object.hash(phase, access, message);
}

/// Live video from one camera, for as long as its screen is open: turns the
/// camera's Wi-Fi on, waits for the phone to join it, shows the video, and
/// turns Wi-Fi off again when closed.
///
/// Call [start] once after creating it.
class LiveViewCubit extends Cubit<LiveViewState> {
  /// [enableWifi] and [disableWifi] go to the camera over Bluetooth:
  /// pass `CameraSessionCubit`'s. [network] makes the phone use the
  /// camera's Wi-Fi, which has no internet, while the cubit is open.
  LiveViewCubit({
    required this._enableWifi,
    required this._disableWifi,
    required this._client,
    required this._network,
    this.pollInterval = const Duration(seconds: 2),
    this.networkTimeout = const Duration(minutes: 3),
  }) : super(const LiveViewState());

  final Future<WifiAccess> Function() _enableWifi;
  final Future<void> Function() _disableWifi;
  final CameraStreamClient _client;
  final WifiNetwork _network;

  /// How often to check whether the phone has joined the camera's network.
  final Duration pollInterval;

  /// How long to wait for that before giving up. Joining by hand, with the
  /// password typed in, takes a while.
  final Duration networkTimeout;

  /// Every picture, as encoded bytes (JPEG). Not part of the state: it
  /// changes several times a second and comparing pictures would be wasted
  /// work.
  Stream<Uint8List> get frames => _frames.stream;

  /// The newest picture, for a screen that starts listening late.
  Uint8List? get lastFrame => _lastFrame;

  final _frames = StreamController<Uint8List>.broadcast();
  Uint8List? _lastFrame;
  StreamSubscription<Uint8List>? _video;

  /// Whether Wi-Fi was asked for, so [close] turns it off again.
  bool _wifiRequested = false;

  /// Whether the app's traffic was tied to Wi-Fi, so [close] undoes it.
  bool _bound = false;

  /// Bumped by every [start], [retry] and [close]: work from an older
  /// attempt sees it changed and stops.
  int _attempt = 0;

  Timer? _pollTimer;
  Completer<void>? _pollWait;

  static const notConnectedMessage =
      'Not connected to the camera. Go back and connect first.';
  static const noResponseMessage = 'No response from the camera';
  static const wifiFailedMessage = 'Could not turn on the camera’s Wi-Fi';
  static const cameraNotReadyMessage =
      'The camera isn’t ready to film yet. Try again in a few seconds.';
  static const notVideoMessage = 'The camera sent something that isn’t video';

  static String wifiRefusedMessage(String reason) =>
      'The camera could not turn on Wi-Fi: $reason';
  static String notReachableMessage(String ssid) =>
      'Could not reach the camera. Check that the phone is connected to '
      '$ssid, then try again.';
  static String videoStoppedMessage(String ssid) =>
      'The video stopped. Check that the phone is still connected to $ssid.';

  /// Turns the camera's Wi-Fi on, then waits for the phone to join it and
  /// starts the video.
  Future<void> start() async {
    final attempt = _begin();
    _emit(const LiveViewState());

    final WifiAccess access;
    try {
      _wifiRequested = true;
      access = await _enableWifi();
    } catch (error) {
      if (attempt == _attempt) _fail(_wifiFailure(error), null);
      return;
    }
    if (attempt != _attempt) return;
    await _bind();
    if (attempt != _attempt) return;
    await _connect(access, attempt);
  }

  /// Opens the phone's Wi-Fi settings, to join the camera's network.
  Future<void> openWifiSettings() => _network.openSettings();

  /// Before checking whether the camera can be reached: otherwise, with
  /// mobile data on, the checks would go over mobile data and never get
  /// there.
  Future<void> _bind() async {
    if (_bound) return;
    _bound = true;
    try {
      await _network.bind();
    } catch (error) {
      // Not fatal: with mobile data off, the video works without it.
      debugPrint('Live view: could not use the camera’s Wi-Fi: $error');
    }
  }

  /// After a failure: back to waiting for the network, or to turning Wi-Fi
  /// on if that was what failed.
  Future<void> retry() async {
    final access = state.access;
    if (access == null) return start();
    await _connect(access, _begin());
  }

  /// Waits until the camera answers over Wi-Fi, then starts the video.
  Future<void> _connect(WifiAccess access, int attempt) async {
    _emit(
      LiveViewState(phase: LiveViewPhase.waitingForNetwork, access: access),
    );
    final waited = Stopwatch()..start();
    while (!await _client.isReachable(access)) {
      if (attempt != _attempt) return;
      if (waited.elapsed >= networkTimeout) {
        _fail(notReachableMessage(access.ssid), access);
        return;
      }
      await _sleep(pollInterval);
      if (attempt != _attempt) return;
    }
    if (attempt != _attempt) return;

    _emit(LiveViewState(phase: LiveViewPhase.starting, access: access));
    // For the log: whether the video ever worked tells a camera that can't
    // grab pictures from one that stopped later.
    var pictures = 0;
    _video = _client
        .frames(access)
        .listen(
          (frame) {
            pictures++;
            _lastFrame = frame;
            _frames.add(frame);
            if (state.phase != LiveViewPhase.streaming) {
              _emit(
                LiveViewState(phase: LiveViewPhase.streaming, access: access),
              );
            }
          },
          onError: (Object error) {
            debugPrint(
              'Live view: video failed after $pictures pictures: '
              '$error',
            );
            _video = null;
            _fail(_videoFailure(error, access), access);
          },
          onDone: () {
            debugPrint(
              'Live view: the camera ended the video after '
              '$pictures pictures',
            );
            _video = null;
            _fail(videoStoppedMessage(access.ssid), access);
          },
          cancelOnError: true,
        );
  }

  /// Starts a new attempt: whatever the last one was doing stops.
  int _begin() {
    _stopSleeping();
    _stopVideo();
    return ++_attempt;
  }

  /// A pause that [_stopSleeping] can end early, so closing doesn't leave a
  /// timer running.
  Future<void> _sleep(Duration duration) {
    final wait = _pollWait = Completer<void>();
    _pollTimer = Timer(duration, wait.complete);
    return wait.future;
  }

  void _stopSleeping() {
    _pollTimer?.cancel();
    final wait = _pollWait;
    if (wait != null && !wait.isCompleted) wait.complete();
  }

  void _stopVideo() {
    final video = _video;
    _video = null;
    // Not awaited: cancelling hangs up, and nothing needs to wait for that.
    if (video != null) unawaited(video.cancel());
  }

  static String _wifiFailure(Object error) => switch (error) {
    TimeoutException() => noResponseMessage,
    CameraCommandException(:final message) => wifiRefusedMessage(message),
    CameraDisconnectedException() => notConnectedMessage,
    _ => wifiFailedMessage,
  };

  static String _videoFailure(Object error, WifiAccess access) =>
      switch (error) {
        CameraStreamException(cameraNotReady: true) => cameraNotReadyMessage,
        CameraStreamException(:final statusCode) =>
          'The camera refused the video (error $statusCode)',
        FormatException() => notVideoMessage,
        // A stall, or the connection dropped: usually the phone left the
        // camera's network.
        _ => videoStoppedMessage(access.ssid),
      };

  void _fail(String message, WifiAccess? access) => _emit(
    LiveViewState(
      phase: LiveViewPhase.failed,
      access: access,
      message: message,
    ),
  );

  void _emit(LiveViewState next) {
    if (!isClosed) emit(next);
  }

  /// Leaving the screen stops the video and turns the camera's Wi-Fi off.
  @override
  Future<void> close() async {
    _begin();
    await super.close();
    await _frames.close();
    if (_bound) {
      try {
        await _network.unbind();
      } catch (error) {
        debugPrint('Live view: could not release the Wi-Fi: $error');
      }
    }
    if (_wifiRequested) {
      try {
        // The Bluetooth connection sends commands one at a time, in order,
        // so this can't overtake an ENABLE_WIFI still in flight.
        await _disableWifi();
      } catch (_) {
        // The Bluetooth connection is gone: the camera turns Wi-Fi off by
        // itself after 10 minutes without viewers.
      }
    }
  }
}
