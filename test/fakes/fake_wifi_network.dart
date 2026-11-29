import 'package:camera_trap_app/data/stream/wifi_network.dart';

/// Records what the app asked of the phone's networking.
class FakeWifiNetwork implements WifiNetwork {
  FakeWifiNetwork({List<String>? log}) : log = log ?? [];

  /// `bind`, `unbind` and `openSettings`, in order. Pass a shared list to
  /// see them in order with other fakes' calls.
  final List<String> log;

  /// [bind] fails with this, as if Android refused.
  Object? bindError;

  @override
  Future<void> bind() async {
    log.add('bind');
    final error = bindError;
    if (error != null) throw error;
  }

  @override
  Future<void> unbind() async => log.add('unbind');

  @override
  Future<void> openSettings() async => log.add('openSettings');
}
