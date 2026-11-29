import 'dart:math' as math;

import 'package:camera_trap_app/features/navigation/widgets/compass_dial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpDial(
  WidgetTester tester, {
  double? heading,
  required List<DialMarker> markers,
  ValueChanged<String>? onSelect,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox.square(
          dimension: 300,
          child: CompassDial(
            heading: heading,
            markers: markers,
            onSelect: onSelect,
          ),
        ),
      ),
    ),
  ),
);

Finder marker(String id) => find.byKey(ValueKey('dial_marker_$id'));

/// Where marker [id] appears on screen, in degrees clockwise from the top
/// of the dial.
double screenAngle(WidgetTester tester, String id) {
  final center = tester.getCenter(find.byType(CompassDial));
  final offset = tester.getCenter(marker(id)) - center;
  final degrees = math.atan2(offset.dx, -offset.dy) * 180 / math.pi;
  return (degrees + 360) % 360;
}

void main() {
  const east = DialMarker(id: 'a', label: 'Camera A', bearing: 90);
  const south = DialMarker(
    id: 'b',
    label: 'Camera B',
    bearing: 180,
    isTarget: true,
  );

  testWidgets('without a heading the dial is north-up, like a map', (
    tester,
  ) async {
    await pumpDial(tester, markers: const [east, south]);

    expect(screenAngle(tester, 'a'), closeTo(90, 0.5));
    expect(screenAngle(tester, 'b'), closeTo(180, 0.5));
  });

  testWidgets('a dot sits at its bearing minus the heading: facing east, '
      'the camera to the east is at the top', (tester) async {
    await pumpDial(tester, heading: 90, markers: const [east, south]);

    expect(screenAngle(tester, 'a'), closeTo(0, 0.5));
    expect(screenAngle(tester, 'b'), closeTo(90, 0.5));
  });

  testWidgets('turning across north moves the dots the short way', (
    tester,
  ) async {
    const north = DialMarker(id: 'n', label: 'N', bearing: 5);
    await pumpDial(tester, heading: 355, markers: const [north]);

    expect(screenAngle(tester, 'n'), closeTo(10, 0.5));
  });

  testWidgets('dots sit on the ring: all the same distance from the centre', (
    tester,
  ) async {
    await pumpDial(tester, heading: 30, markers: const [east, south]);
    final center = tester.getCenter(find.byType(CompassDial));

    final a = (tester.getCenter(marker('a')) - center).distance;
    final b = (tester.getCenter(marker('b')) - center).distance;
    expect(a, closeTo(150 - CompassDial.ringInset, 0.5));
    expect(b, closeTo(a, 0.5));
  });

  testWidgets('tapping another camera selects it; tapping the target does '
      'nothing', (tester) async {
    final selected = <String>[];
    await pumpDial(
      tester,
      markers: const [east, south],
      onSelect: selected.add,
    );

    await tester.tap(marker('a'));
    await tester.tap(marker('b'));

    expect(selected, ['a']);
  });

  testWidgets('the target is drawn larger than the other cameras', (
    tester,
  ) async {
    await pumpDial(tester, markers: const [east, south]);

    Size dot(String id) => tester.getSize(
      find.descendant(of: marker(id), matching: find.byType(Container)),
    );
    expect(dot('b').width, greaterThan(dot('a').width));
  });

  testWidgets('long-pressing a dot shows which camera it is', (tester) async {
    await pumpDial(tester, markers: const [east, south]);

    await tester.longPress(marker('a'));
    await tester.pumpAndSettle();
    expect(find.text('Camera A'), findsOneWidget);

    await tester.longPress(marker('b'));
    await tester.pumpAndSettle();
    expect(find.text('Camera B (target)'), findsOneWidget);
  });
}
