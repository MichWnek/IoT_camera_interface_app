import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/features/shared/widgets/status_summary.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:flutter/material.dart';

/// One saved camera on the dashboard: its last known status, where it is,
/// and its connection, with the action that fits (connect, cancel, sleep or
/// disconnect).
///
/// What the buttons do is decided by the screen using the card.
class CameraCard extends StatelessWidget {
  const CameraCard({
    super.key,
    required this.cameraTrap,
    this.session,
    this.onTap,
    this.onConnect,
    this.onCancel,
    this.onSleep,
    this.onDisconnect,
    this.onNavigate,
  });

  final CameraTrap cameraTrap;

  /// The camera's connection, when it's the app's active camera; null
  /// otherwise, which means not connected.
  final CameraSessionState? session;

  final VoidCallback? onTap;
  final VoidCallback? onConnect;
  final VoidCallback? onCancel;
  final VoidCallback? onSleep;
  final VoidCallback? onDisconnect;

  /// Opens the compass towards the camera; the button only shows when its
  /// location is stored.
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      clipBehavior: Clip.antiAlias, // keeps the tap ripple inside the corners
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cameraTrap.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium,
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colors.primary),
                ],
              ),
              const SizedBox(height: 4),
              StatusSummary(status: cameraTrap.status),
              const SizedBox(height: 8),
              _LocationRow(
                location: cameraTrap.location,
                onNavigate: onNavigate,
              ),
              const Divider(height: 24),
              _ConnectionRow(
                session: session ?? const CameraSessionState(),
                onConnect: onConnect,
                onCancel: onCancel,
                onSleep: onSleep,
                onDisconnect: onDisconnect,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "📍 50.06800, 19.91200 · stored Nov 24", or that there's none, with a
/// button to navigate there.
class _LocationRow extends StatelessWidget {
  const _LocationRow({required this.location, this.onNavigate});

  final CameraLocation? location;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: colors.onSurfaceVariant);
    final location = this.location;
    final storedAt = location?.updatedAt;

    final String label;
    if (location == null) {
      label = 'Location not stored';
    } else {
      // 5 decimals is about a metre: as precise as GPS.
      final coordinates =
          '${location.latitude.toStringAsFixed(5)}, '
          '${location.longitude.toStringAsFixed(5)}';
      label = storedAt == null
          ? coordinates
          : '$coordinates · stored '
                '${MaterialLocalizations.of(context).formatShortMonthDay(storedAt.toLocal())}';
    }

    return Row(
      children: [
        Icon(
          location == null ? Icons.location_off_outlined : Icons.place_outlined,
          size: 18,
          color: colors.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label, key: const Key('card_location'), style: style),
        ),
        if (location != null && onNavigate != null)
          IconButton(
            key: const Key('card_navigate_button'),
            icon: const Icon(Icons.explore_outlined),
            color: colors.primary,
            tooltip: 'Navigate to the camera',
            visualDensity: VisualDensity.compact,
            onPressed: onNavigate,
          ),
      ],
    );
  }
}

/// The connection's state and the actions that fit it.
class _ConnectionRow extends StatelessWidget {
  const _ConnectionRow({
    required this.session,
    this.onConnect,
    this.onCancel,
    this.onSleep,
    this.onDisconnect,
  });

  final CameraSessionState session;
  final VoidCallback? onConnect;
  final VoidCallback? onCancel;
  final VoidCallback? onSleep;
  final VoidCallback? onDisconnect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final (icon, iconColor, label) = switch (session.phase) {
      SessionPhase.idle => (
        Icons.bluetooth_disabled,
        colors.outline,
        session.message ?? 'Not connected',
      ),
      SessionPhase.searching => (
        Icons.bluetooth_searching,
        colors.primary,
        'Looking for the camera… Wave in front of it to wake it up.',
      ),
      SessionPhase.connecting => (
        Icons.bluetooth_searching,
        colors.primary,
        'Connecting…',
      ),
      SessionPhase.connected => (
        Icons.bluetooth_connected,
        colors.primary,
        'Connected',
      ),
      SessionPhase.failed => (
        Icons.error_outline,
        colors.error,
        session.message ?? 'Not connected',
      ),
    };

    final actions = switch (session.phase) {
      SessionPhase.idle => [
        FilledButton.tonal(
          key: const Key('card_connect_button'),
          onPressed: onConnect,
          child: const Text('Connect'),
        ),
      ],
      SessionPhase.failed => [
        FilledButton.tonal(
          key: const Key('card_connect_button'),
          onPressed: onConnect,
          child: const Text('Try again'),
        ),
      ],
      SessionPhase.searching || SessionPhase.connecting => [
        TextButton(
          key: const Key('card_cancel_button'),
          onPressed: onCancel,
          child: const Text('Cancel'),
        ),
      ],
      SessionPhase.connected => [
        TextButton(
          key: const Key('card_disconnect_button'),
          onPressed: onDisconnect,
          child: const Text('Disconnect'),
        ),
        FilledButton.tonal(
          key: const Key('card_sleep_button'),
          // During a detection the camera answers nothing else.
          onPressed: session.canCommand ? onSleep : null,
          child: const Text('Sleep'),
        ),
      ],
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: iconColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                key: const Key('card_connection'),
                style: text.bodyMedium,
              ),
            ),
          ],
        ),
        if (session.isBusy) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
        const SizedBox(height: 4),
        // On their own line, right-aligned: there isn't room next to the
        // text on a narrow phone or with large text, and if there isn't
        // room side by side either, OverflowBar stacks them.
        OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 8,
          overflowSpacing: 4,
          children: actions,
        ),
      ],
    );
  }
}
