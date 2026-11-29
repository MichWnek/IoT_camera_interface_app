import 'package:camera_trap_app/features/shared/widgets/bluetooth_problem.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:flutter/material.dart';

/// Whether the camera is connected, and the one action that makes sense for
/// each phase: connect, cancel, try again or put it to sleep. When Bluetooth
/// can't be used, says why instead.
class ConnectionPanel extends StatelessWidget {
  const ConnectionPanel({
    super.key,
    required this.session,
    required this.onConnect,
    required this.onCancel,
    required this.onSleep,
    this.wakeIntervalMinutes,
    this.bluetoothProblem,
    this.notice,
  });

  final CameraSessionState session;

  /// Shown instead of the session while Bluetooth isn't ready.
  final BluetoothProblem? bluetoothProblem;
  final VoidCallback onConnect;
  final VoidCallback onCancel;
  final VoidCallback? onSleep;

  /// From the last known configuration, to say how long waiting may take.
  final int? wakeIntervalMinutes;

  /// Something to know before connecting, e.g. that another camera's
  /// connection will end.
  final String? notice;

  String get _searchHint {
    const wave =
        'Cameras sleep to save battery. Wave in front of the motion sensor '
        'to wake it up';
    return switch (wakeIntervalMinutes) {
      null => '$wave, or keep waiting: it also wakes up every few minutes.',
      0 => '$wave.',
      final interval =>
        '$wave, or keep waiting: it wakes up every $interval min.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final problem = bluetoothProblem;
    if (problem != null) return _BluetoothProblemCard(problem: problem);

    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final (icon, title, detail) = switch (session.phase) {
      SessionPhase.idle => (
        Icons.bluetooth_disabled,
        'Not connected',
        session.message,
      ),
      SessionPhase.searching => (
        Icons.bluetooth_searching,
        'Looking for the camera…',
        _searchHint,
      ),
      SessionPhase.connecting => (
        Icons.bluetooth_searching,
        'Connecting…',
        null,
      ),
      SessionPhase.connected => (Icons.bluetooth_connected, 'Connected', null),
      SessionPhase.failed => (
        Icons.error_outline,
        'Not connected',
        session.message,
      ),
    };

    final Widget action = switch (session.phase) {
      SessionPhase.idle => FilledButton(
        key: const Key('connect_button'),
        onPressed: onConnect,
        child: const Text('Connect'),
      ),
      SessionPhase.failed => FilledButton(
        key: const Key('connect_button'),
        onPressed: onConnect,
        child: const Text('Try again'),
      ),
      SessionPhase.searching || SessionPhase.connecting => TextButton(
        key: const Key('cancel_button'),
        onPressed: onCancel,
        child: const Text('Cancel'),
      ),
      SessionPhase.connected => OutlinedButton(
        key: const Key('sleep_button'),
        onPressed: onSleep,
        child: const Text('Sleep now'),
      ),
    };

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  color: session.phase == SessionPhase.failed
                      ? colors.error
                      : colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    key: const Key('session_phase'),
                    style: text.titleMedium,
                  ),
                ),
                action,
              ],
            ),
            if (session.isBusy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (detail != null) ...[
              const SizedBox(height: 8),
              Text(detail, style: text.bodyMedium),
            ],
            if (notice != null && !session.isConnected) ...[
              const SizedBox(height: 8),
              Text(
                notice!,
                key: const Key('connection_notice'),
                style: text.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BluetoothProblemCard extends StatelessWidget {
  const _BluetoothProblemCard({required this.problem});

  final BluetoothProblem problem;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = problem.actionLabel;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(problem.icon, color: colors.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(problem.text, key: const Key('bluetooth_problem')),
            ),
            if (label != null) ...[
              const SizedBox(width: 8),
              FilledButton(onPressed: problem.onAction, child: Text(label)),
            ],
          ],
        ),
      ),
    );
  }
}
