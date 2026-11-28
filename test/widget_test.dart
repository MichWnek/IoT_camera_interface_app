import 'package:camera_trap_app/app.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/settings_repository.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/dashboard/widgets/camera_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CameraTrapApp testApp({bool fail = false}) => CameraTrapApp(
  cameraService: FakeCameraService(delay: Duration.zero, fail: fail),
  settingsRepository: InMemorySettingsRepository(),
);

void main() {
  testWidgets('Dashboard shows a spinner, then the loaded cameras', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());

    expect(find.text('Camera Traps'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(CameraCard), findsNWidgets(3));
  });

  testWidgets('Dashboard shows an error and Retry when loading fails', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp(fail: true));
    await tester.pumpAndSettle();

    expect(find.byType(CameraCard), findsNothing);
    expect(find.text("Couldn't load cameras"), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();

    // Retry starts a new load, so the spinner comes back.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('Dashboard battery updates live', (WidgetTester tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();
    expect(find.text('Battery: 67%'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Battery: 66%'), findsOneWidget);
  });

  testWidgets('Tapping a camera opens its live configuration, back returns', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Camera 1'));
    await tester.pumpAndSettle();

    expect(find.byType(ConfigurationScreen), findsOneWidget);
    expect(find.text('Camera 1'), findsOneWidget);
    expect(find.text('Battery: 67%'), findsOneWidget);

    // The configuration screen follows the same live status.
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Battery: 66%'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(ConfigurationScreen), findsNothing);
    expect(find.byType(CameraCard), findsNWidgets(3));
  });

  testWidgets('Tapping + lets the user add a new camera to the dashboard', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add_camera_button')));
    await tester.pumpAndSettle();

    expect(find.text('Add camera'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('camera_name_field')),
      'North Clearing',
    );
    await tester.enterText(
      find.byKey(const Key('camera_mac_field')),
      'aa:bb:cc:dd:ee:ff',
    );
    await tester.tap(find.byKey(const Key('confirm_add_camera_button')));
    await tester.pumpAndSettle();

    expect(find.text('Add camera'), findsNothing);
    expect(find.text('North Clearing'), findsOneWidget);
    expect(find.byType(CameraCard), findsNWidgets(4));
  });

  testWidgets('Adding a camera with an existing MAC shows an inline error', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add_camera_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('camera_name_field')),
      'Duplicate Camera',
    );
    await tester.enterText(
      find.byKey(const Key('camera_mac_field')),
      '00:11:22:33:44:01',
    );
    await tester.tap(find.byKey(const Key('confirm_add_camera_button')));
    await tester.pumpAndSettle();

    expect(find.text('This camera is already added'), findsOneWidget);
    expect(find.text('Add camera'), findsOneWidget);
  });

  testWidgets('Applied configuration is restored when reopening the camera', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Camera 1'));
    await tester.pumpAndSettle();

    tester
        .widget<Slider>(find.byKey(const Key('ai_threshold_slider')))
        .onChanged!(0.35);
    await tester.pump();
    await tester.tap(find.byKey(const Key('apply_button')));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Camera 1'));
    await tester.pumpAndSettle();

    expect(find.text('AI Threshold: 35%'), findsOneWidget);
  });
}
