import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/features/shared/widgets/status_summary.dart';
import 'package:flutter/material.dart';

/// Where the camera is, as stored, and the button to store it from the
/// phone's GPS.
///
/// Storing needs the camera saved and connected: being in Bluetooth range is
/// the proof that the phone is next to it.
class LocationPanel extends StatelessWidget {
  const LocationPanel({
    super.key,
    required this.location,
    required this.saved,
    required this.connected,
    this.storing = false,
    this.onStore,
  });

  final CameraLocation? location;
  final bool saved;
  final bool connected;

  /// The store flow is running; the button waits for it.
  final bool storing;
  final VoidCallback? onStore;

  bool get _canStore => saved && connected && !storing;

  /// Why the button is disabled, if it is for a reason the user can fix.
  String? get _hint => !saved
      ? 'Add the camera to your cameras to store its location'
      : !connected
      ? 'Connect to the camera to store its location'
      : null;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final secondary = text.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final location = this.location;
    final storedAt = location?.updatedAt;
    final hint = _hint;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.place_outlined),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Location', style: text.titleMedium),
                      if (location == null)
                        Text(
                          'Not stored yet',
                          key: const Key('location_missing'),
                          style: secondary,
                        )
                      else ...[
                        Text(
                          // 5 decimals is about a metre: as precise as GPS.
                          '${location.latitude.toStringAsFixed(5)}, '
                          '${location.longitude.toStringAsFixed(5)}',
                          key: const Key('location_coordinates'),
                          style: secondary,
                        ),
                        if (storedAt != null)
                          Text(
                            'Stored ${formatDateTime(context, storedAt)}',
                            key: const Key('location_stored_at'),
                            style: secondary,
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('store_location_button'),
              icon: const Icon(Icons.my_location),
              label: Text(
                location == null ? 'Store current location' : 'Update location',
              ),
              onPressed: _canStore ? onStore : null,
            ),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint, key: const Key('location_hint'), style: secondary),
            ],
          ],
        ),
      ),
    );
  }
}
