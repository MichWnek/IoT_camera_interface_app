import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Which network the phone uses to reach the camera.
///
/// The camera's hotspot has no internet. While mobile data is on, Android
/// then keeps sending the app's traffic over mobile data, and the camera
/// (`192.168.4.1`) can't be reached. [bind] fixes that for as long as the
/// live view is open.
abstract interface class WifiNetwork {
  /// Sends the app's network traffic over Wi-Fi, even one without internet.
  /// Takes effect whenever the phone is on Wi-Fi, also when it joins one
  /// later. Bluetooth isn't affected.
  Future<void> bind();

  /// Back to Android's own choice of network.
  Future<void> unbind();

  /// Opens the phone's Wi-Fi settings, to join the camera's network.
  Future<void> openSettings();
}

/// [WifiNetwork] on Android, through `MainActivity.kt`. On other platforms
/// it does nothing.
class PlatformWifiNetwork implements WifiNetwork {
  const PlatformWifiNetwork();

  static const channel = MethodChannel('camera_trap/wifi');

  @override
  Future<void> bind() => _call('bind');

  @override
  Future<void> unbind() => _call('unbind');

  @override
  Future<void> openSettings() => _call('openSettings');

  Future<void> _call(String method) async {
    try {
      await channel.invokeMethod<void>(method);
    } on MissingPluginException {
      // Not Android: nothing implements the channel. The live view still
      // works there with mobile data off.
      debugPrint('camera_trap/wifi: $method is not available here');
    }
  }
}

/// Does nothing: for the `FAKE_CAMERAS` mode and tests.
class NoopWifiNetwork implements WifiNetwork {
  const NoopWifiNetwork();

  @override
  Future<void> bind() async {}

  @override
  Future<void> unbind() async {}

  @override
  Future<void> openSettings() async {}
}
