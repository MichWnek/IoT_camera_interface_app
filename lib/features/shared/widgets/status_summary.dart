import 'package:flutter/material.dart';
import 'package:camera_trap_app/data/models/device_status.dart';

class StatusSummary extends StatelessWidget {
  final DeviceStatus? _status;

  const StatusSummary({super.key, this._status});

  static String errorLabel(DeviceError error) => switch (error) {
    DeviceError.camera => 'camera not responding',
    DeviceError.sdCard => 'SD card problem',
    DeviceError.lowBattery => 'low battery',
    DeviceError.wifi => 'Wi-Fi problem',
    DeviceError.pirStuck => 'motion sensor stuck',
  };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_status == null) {
      return Text(
        'No status available, connect to device to retrieve status',
        style: text.bodyMedium,
      );
    } else {
      DeviceStatus status = _status;
      return _buildStatusSummary(context, status);
    }
  }

  Widget _buildStatusSummary(BuildContext context, DeviceStatus status) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final battery = status.batteryPercent;
    final sd = status.sdFreeGb;
    final lastSeen = status.lastSeen;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(
              status.isOnline ? Icons.bluetooth_connected : Icons.bedtime,
              color: status.isOnline ? colors.primary : colors.outline,
            ),
            Text(
              battery == null ? 'Battery: unknown' : 'Battery: $battery%',
              style: text.bodyMedium?.copyWith(
                color: status.isLowBattery ? colors.error : colors.primary,
                fontWeight: status.isLowBattery
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
            Text(
              sd == null
                  ? 'SD: unknown'
                  : 'SD: ${sd.toStringAsFixed(2)} GB free',
              style: text.bodyMedium,
            ),
            Text('Recordings: ${status.eventCount}', style: text.bodyMedium),
            if (status.isOnline && status.serviceMode)
              Text('Service mode (kept awake)', style: text.bodyMedium),
          ],
        ),
        if (status.hasErrors)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Problems: ${status.errors.map(errorLabel).join(', ')}',
              style: text.bodyMedium?.copyWith(color: colors.error),
            ),
          ),
        if (!status.isOnline && lastSeen != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Last seen ${formatDateTime(context, lastSeen)}',
              style: text.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// E.g. "Nov 24, 6:30 PM", in the phone's language and time zone.
String formatDateTime(BuildContext context, DateTime time) {
  final local = time.toLocal();
  final localizations = MaterialLocalizations.of(context);
  return '${localizations.formatShortMonthDay(local)}, '
      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}
