import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A camera on the [CompassDial]: in which direction it is from the phone.
@immutable
class DialMarker {
  const DialMarker({
    required this.id,
    required this.label,
    required this.bearing,
    this.isTarget = false,
  });

  final String id;

  /// The camera's name, shown when the dot is long-pressed.
  final String label;

  /// Direction from the phone to the camera, degrees clockwise from north.
  final double bearing;

  /// The camera being navigated to: drawn large, in the primary colour.
  final bool isTarget;

  @override
  bool operator ==(Object other) =>
      other is DialMarker &&
      other.id == id &&
      other.label == label &&
      other.bearing == bearing &&
      other.isTarget == isTarget;

  @override
  int get hashCode => Object.hash(id, label, bearing, isTarget);
}

/// A compass that turns with the phone, with a dot in the direction of
/// each camera.
///
/// The dial is drawn as the world looks from the phone: with the top of the
/// phone pointing at [heading], north is rotated to `-heading`, and a camera
/// at bearing `b` sits at `b - heading` clockwise from the top. Walking
/// towards a camera means turning until its dot reaches the fixed marker at
/// the top.
///
/// Without a [heading] (no compass, or none yet) the dial stays north-up,
/// like a map, and the top marker is left out: it can't say where the phone
/// points.
///
/// Tapping a dot that isn't the target calls [onSelect] with its id.
class CompassDial extends StatelessWidget {
  const CompassDial({
    super.key,
    this.heading,
    this.markers = const [],
    this.onSelect,
  });

  final double? heading;
  final List<DialMarker> markers;
  final ValueChanged<String>? onSelect;

  /// Space between the ring and the edge: room for the top marker and for
  /// the dots' tap areas, which are centred on the ring.
  static const ringInset = 24.0;

  /// Dots are small, but each one can be tapped anywhere in a square this
  /// big around it.
  static const _tapSize = 44.0;

  /// Where a dot at [bearing] sits on a dial of [size] for a phone pointing
  /// at [heading] (null = north-up).
  static Offset markerCenter(Size size, double bearing, double? heading) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - ringInset;
    return center + _direction(bearing - (heading ?? 0)) * radius;
  }

  /// The unit vector [degrees] clockwise from the top of the screen.
  static Offset _direction(double degrees) {
    final radians = degrees * math.pi / 180;
    // Screen y grows downwards, so "up" is -cos.
    return Offset(math.sin(radians), -math.cos(radians));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.titleMedium;
    // The target on top, so a dimmed dot in nearly the same direction
    // can't hide it.
    final ordered = [
      ...markers.where((marker) => !marker.isTarget),
      ...markers.where((marker) => marker.isTarget),
    ];
    final target = markers.where((marker) => marker.isTarget).firstOrNull;

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        final size = Size.square(side);
        return Center(
          child: SizedBox.fromSize(
            size: size,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _DialPainter(
                      heading: heading,
                      targetBearing: target?.bearing,
                      colors: colors,
                      labelStyle: labelStyle,
                    ),
                  ),
                ),
                for (final marker in ordered) _marker(context, marker, size),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _marker(BuildContext context, DialMarker marker, Size size) {
    final colors = Theme.of(context).colorScheme;
    final center = markerCenter(size, marker.bearing, heading);
    final select = onSelect;
    final dotSize = marker.isTarget ? 22.0 : 12.0;
    return Positioned(
      key: ValueKey('dial_marker_${marker.id}'),
      left: center.dx - _tapSize / 2,
      top: center.dy - _tapSize / 2,
      width: _tapSize,
      height: _tapSize,
      child: Tooltip(
        message: marker.isTarget ? '${marker.label} (target)' : marker.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: marker.isTarget || select == null
              ? null
              : () => select(marker.id),
          child: Center(
            child: Container(
              width: dotSize,
              height: dotSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: marker.isTarget
                    ? colors.primary
                    : colors.onSurfaceVariant.withValues(alpha: 0.5),
                // A ring in the background colour keeps the dot readable
                // over the ticks.
                border: Border.all(color: colors.surface, width: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.heading,
    required this.targetBearing,
    required this.colors,
    required this.labelStyle,
  });

  final double? heading;
  final double? targetBearing;
  final ColorScheme colors;
  final TextStyle? labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - CompassDial.ringInset;
    final rotation = -(heading ?? 0);
    Offset at(double degrees, double distance) =>
        center + CompassDial._direction(degrees + rotation) * distance;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = colors.outlineVariant,
    );

    // Ticks every 10°, longer and darker every 30°.
    for (var degrees = 0; degrees < 360; degrees += 10) {
      final major = degrees % 30 == 0;
      canvas.drawLine(
        at(degrees.toDouble(), radius),
        at(degrees.toDouble(), radius - (major ? 12 : 6)),
        Paint()
          ..strokeWidth = major ? 2 : 1
          ..color = major ? colors.onSurfaceVariant : colors.outlineVariant,
      );
    }

    // N, E, S, W move with the dial but stay upright, so they can be read.
    const letters = {'N': 0.0, 'E': 90.0, 'S': 180.0, 'W': 270.0};
    for (final MapEntry(key: letter, value: degrees) in letters.entries) {
      final north = letter == 'N';
      final painter = TextPainter(
        text: TextSpan(
          text: letter,
          style: labelStyle?.copyWith(
            color: north ? colors.onSurface : colors.onSurfaceVariant,
            fontWeight: north ? FontWeight.bold : null,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        at(degrees, radius - 30) - painter.size.center(Offset.zero),
      );
      painter.dispose();
    }

    // A line from the phone (the centre) towards the target.
    final targetBearing = this.targetBearing;
    if (targetBearing != null) {
      canvas.drawLine(
        center,
        at(targetBearing, radius),
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = colors.primary.withValues(alpha: 0.4),
      );
    }
    canvas.drawCircle(center, 5, Paint()..color = colors.onSurface);

    // Fixed above the ring: where the top of the phone points.
    if (heading != null) {
      final top = center.dy - radius;
      canvas.drawPath(
        Path()
          ..moveTo(center.dx, top - 13)
          ..lineTo(center.dx - 8, top - 23)
          ..lineTo(center.dx + 8, top - 23)
          ..close(),
        Paint()..color = colors.onSurface,
      );
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.heading != heading ||
      old.targetBearing != targetBearing ||
      old.colors != colors ||
      old.labelStyle != labelStyle;
}
