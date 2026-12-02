import 'dart:async';

import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/features/shared/widgets/status_summary.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Good enough to stop waiting for a better GPS reading.
const goodAccuracyMeters = 10.0;

/// Worse than this, the confirmation warns that finding the camera later
/// may be hard.
const poorAccuracyMeters = 30.0;

/// Stores where camera [cameraId] is, from the phone's GPS: makes sure
/// location can be used, waits for an accurate reading, then asks the user
/// to confirm they're next to the camera.
///
/// Call it only while connected to the camera: being in Bluetooth range is
/// the proof that the phone is next to it.
Future<void> storeCameraLocation(
  BuildContext context, {
  required String cameraId,
  required String name,
}) async {
  final location = context.read<LocationService>();
  final cameras = context.read<CamerasCubit>();
  final messenger = ScaffoldMessenger.of(context);

  void show(String message, {SnackBarAction? action}) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  var availability = await location.availability();
  if (availability == LocationAvailability.permissionRequired ||
      availability == LocationAvailability.approximateOnly) {
    availability = await location.requestPermission();
  }
  if (availability != LocationAvailability.ready) {
    final problem = availability;
    final (message, settings) = switch (problem) {
      LocationAvailability.serviceOff => (
        'Location is off. Turn it on to store where the camera is.',
        'Turn on',
      ),
      LocationAvailability.permissionRequired => (
        'Storing where the camera is needs the location permission.',
        null, // the prompt can still be shown: tapping again asks again
      ),
      LocationAvailability.permissionDeniedForever => (
        'Location is not allowed for this app.',
        'Settings',
      ),
      LocationAvailability.approximateOnly => (
        'Precise location is needed; approximate can be kilometres off.',
        'Settings',
      ),
      LocationAvailability.ready => throw StateError('unreachable'),
    };
    show(
      message,
      action: settings == null
          ? null
          : SnackBarAction(
              label: settings,
              onPressed: () => location.openSettings(problem),
            ),
    );
    return;
  }

  if (!context.mounted) return;
  final fix = await showDialog<GpsFix>(
    context: context,
    barrierDismissible: false,
    builder: (_) => GpsFixDialog(location: location),
  );
  if (fix == null || !context.mounted) return;

  final existing = switch (cameras.state) {
    CamerasLoaded loaded => loaded.byId(cameraId)?.location,
    _ => null,
  };
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) =>
        ConfirmLocationDialog(name: name, fix: fix, existing: existing),
  );
  if (confirmed != true) return;

  await cameras.recordLocation(
    cameraId,
    CameraLocation(
      latitude: fix.point.latitude,
      longitude: fix.point.longitude,
      updatedAt: DateTime.now(),
    ),
  );
  show('Location stored');
}

/// Waits for a GPS reading of [goodAccuracyMeters] or better, showing the
/// accuracy so far, and closes with it. The user can take the best reading
/// so far, or cancel (closes with null).
class GpsFixDialog extends StatefulWidget {
  const GpsFixDialog({
    super.key,
    required this.location,
    this.timeout = const Duration(seconds: 20),
  });

  final LocationService location;

  /// How long to wait for [goodAccuracyMeters] before taking the best
  /// reading so far.
  final Duration timeout;

  @override
  State<GpsFixDialog> createState() => _GpsFixDialogState();
}

class _GpsFixDialogState extends State<GpsFixDialog> {
  /// Completing it stops the search and releases the GPS.
  final _stop = Completer<void>();
  GpsFix? _best;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    // Also when the dialog is closed with the back button.
    if (!_stop.isCompleted) _stop.complete();
    super.dispose();
  }

  Future<void> _search() async {
    try {
      final fix = await widget.location.bestFix(
        targetAccuracyMeters: goodAccuracyMeters,
        timeout: widget.timeout,
        cancel: _stop.future,
        onProgress: (best) {
          if (mounted) setState(() => _best = best);
        },
      );
      if (!mounted || _stop.isCompleted) return; // closed meanwhile
      if (fix == null) {
        setState(
          () => _problem =
              'No GPS signal. Move into the open, away from buildings, '
              'and try again.',
        );
      } else {
        Navigator.of(context).pop(fix);
      }
    } catch (_) {
      if (!mounted || _stop.isCompleted) return;
      setState(() => _problem = 'Could not get your position.');
    }
  }

  void _close([GpsFix? fix]) {
    if (!_stop.isCompleted) _stop.complete();
    Navigator.of(context).pop(fix);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final best = _best;
    final problem = _problem;

    return AlertDialog(
      title: Text(problem == null ? 'Getting GPS position' : 'No GPS position'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (problem != null)
            Text(problem, key: const Key('gps_problem'))
          else ...[
            Row(
              children: [
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    best == null
                        ? 'Waiting for GPS signal…'
                        : 'Accuracy so far: ±${best.accuracyMeters.round()} m',
                    key: const Key('gps_progress'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Stay next to the camera, in the open if you can.',
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const Key('gps_cancel_button'),
          onPressed: _close,
          child: Text(problem == null ? 'Cancel' : 'Close'),
        ),
        if (problem == null)
          TextButton(
            key: const Key('gps_use_now_button'),
            // Accept a weaker reading rather than wait for the timeout.
            onPressed: best == null ? null : () => _close(best),
            child: const Text('Use now'),
          ),
      ],
    );
  }
}

/// "Are you next to the camera?", with the GPS accuracy, and a warning that
/// an earlier location will be replaced. Closes with true to store.
class ConfirmLocationDialog extends StatelessWidget {
  const ConfirmLocationDialog({
    super.key,
    required this.name,
    required this.fix,
    this.existing,
  });

  final String name;
  final GpsFix fix;

  /// The location stored so far, which storing replaces.
  final CameraLocation? existing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final existing = this.existing;
    final existingAt = existing?.updatedAt;
    final poor = fix.accuracyMeters > poorAccuracyMeters;

    return AlertDialog(
      title: const Text('Store location?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Are you next to $name? Its location will be set to where you '
            'are now.',
          ),
          const SizedBox(height: 12),
          Text(
            'GPS accuracy: ±${fix.accuracyMeters.round()} m',
            key: const Key('confirm_accuracy'),
          ),
          if (poor) ...[
            const SizedBox(height: 8),
            Row(
              key: const Key('confirm_poor_accuracy'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber, color: colors.error),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'That’s imprecise, so the camera may be hard to find '
                    'later. Waiting a minute in the open usually helps.',
                  ),
                ),
              ],
            ),
          ],
          if (existing != null) ...[
            const SizedBox(height: 12),
            Text(
              existingAt == null
                  ? 'This replaces the location stored earlier.'
                  : 'This replaces the location stored '
                        '${formatDateTime(context, existingAt)}.',
              key: const Key('confirm_replaces'),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const Key('confirm_location_cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirm_location_store'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Store'),
        ),
      ],
    );
  }
}
