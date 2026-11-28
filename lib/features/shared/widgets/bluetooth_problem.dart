import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/state/bluetooth_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Why Bluetooth can't be used right now, and what the user can do about it.
/// Shared by every screen that needs Bluetooth, so they all say the same.
@immutable
class BluetoothProblem {
  const BluetoothProblem({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Null when Bluetooth is ready.
  static BluetoothProblem? of(
    BleAvailability availability,
    BluetoothCubit bluetooth,
  ) => switch (availability) {
    BleAvailability.ready => null,
    BleAvailability.checking => const BluetoothProblem(
      icon: Icons.bluetooth,
      text: 'Checking Bluetooth…',
    ),
    BleAvailability.unsupported => const BluetoothProblem(
      icon: Icons.bluetooth_disabled,
      text: "This phone doesn't support Bluetooth Low Energy.",
    ),
    BleAvailability.permissionRequired => BluetoothProblem(
      icon: Icons.bluetooth,
      text:
          'The app needs permission to use Bluetooth to find and connect to '
          'camera traps.',
      actionLabel: 'Allow Bluetooth',
      onAction: bluetooth.requestPermissions,
    ),
    BleAvailability.permissionPermanentlyDenied => BluetoothProblem(
      icon: Icons.bluetooth,
      text:
          'Bluetooth permission was denied. Allow "Nearby devices" for this '
          'app in the system settings.',
      actionLabel: 'Open settings',
      onAction: bluetooth.openSettings,
    ),
    BleAvailability.off => BluetoothProblem(
      icon: Icons.bluetooth_disabled,
      text: bluetooth.canTurnOn
          ? 'Bluetooth is off.'
          : 'Bluetooth is off. Turn it on in Control Center or Settings.',
      actionLabel: bluetooth.canTurnOn ? 'Turn on Bluetooth' : null,
      onAction: bluetooth.canTurnOn ? bluetooth.turnOn : null,
    ),
  };
}

/// Checks Bluetooth again whenever the app comes back to the foreground,
/// e.g. from the system settings, where permissions may have changed.
class RecheckBluetoothOnResume extends StatefulWidget {
  const RecheckBluetoothOnResume({super.key, required this.child});

  final Widget child;

  @override
  State<RecheckBluetoothOnResume> createState() =>
      _RecheckBluetoothOnResumeState();
}

class _RecheckBluetoothOnResumeState extends State<RecheckBluetoothOnResume> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => context.read<BluetoothCubit>().recheck(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
