import 'package:camera_trap_app/core/geo.dart';
import 'package:camera_trap_app/data/location/compass_service.dart';
import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/features/navigation/store_location_flow.dart';
import 'package:camera_trap_app/features/navigation/widgets/compass_dial.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:camera_trap_app/state/navigation_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Within this many degrees either way, the target counts as straight ahead:
/// a phone held in the hand wobbles more than that anyway.
const straightAheadDegrees = 10.0;

/// Finds camera [cameraId] again: a compass with a dot towards each camera
/// whose location is stored, and the straight-line distance to the target.
///
/// Doesn't need a Bluetooth connection: the GPS and compass are only on
/// while this screen is open.
class NavigationScreen extends StatelessWidget {
  const NavigationScreen({super.key, required this.cameraId});

  final String cameraId;

  static Route<void> route(String cameraId) => MaterialPageRoute<void>(
    builder: (_) => NavigationScreen(cameraId: cameraId),
  );

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => NavigationCubit(
        location: context.read<LocationService>(),
        compass: context.read<CompassService>(),
        targetId: cameraId,
      )..start(),
      child: const _NavigationView(),
    );
  }
}

class _NavigationView extends StatefulWidget {
  const _NavigationView();

  @override
  State<_NavigationView> createState() => _NavigationViewState();
}

class _NavigationViewState extends State<_NavigationView> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Coming back from the settings, location may have been allowed or
    // switched on.
    _lifecycle = AppLifecycleListener(
      onResume: () => context.read<NavigationCubit>().recheck(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final navigation = context.watch<NavigationCubit>();
    final state = navigation.state;
    final cameras = context.select<CamerasCubit, List<CameraTrap>>(
      (cubit) => switch (cubit.state) {
        CamerasLoaded(:final cameras) => cameras,
        _ => const [],
      },
    );
    final target = cameras
        .where((camera) => camera.id == state.targetId)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(target?.name ?? 'Navigate', style: text.titleLarge),
      ),
      body: SafeArea(
        child: state.gpsReady && !state.gpsFailed
            ? _compass(context, state, cameras, target)
            : _GpsProblem(state: state, navigation: navigation),
      ),
    );
  }

  Widget _compass(
    BuildContext context,
    NavigationState state,
    List<CameraTrap> cameras,
    CameraTrap? target,
  ) {
    final fix = state.fix;
    final heading = state.compassAvailable ? state.heading : null;
    final markers = [
      if (fix != null)
        for (final camera in cameras)
          if (camera.location case final location?)
            DialMarker(
              id: camera.id,
              label: camera.name,
              bearing: initialBearingDegrees(fix.point, location.point),
              isTarget: camera.id == state.targetId,
            ),
    ];

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!state.compassAvailable)
            const _Hint(
              key: Key('nav_no_compass'),
              icon: Icons.explore_off_outlined,
              text:
                  'This phone has no compass, so the dial is a map with '
                  'north at the top. Follow the bearing below.',
            )
          else if (state.needsCalibration)
            const _Hint(
              key: Key('nav_calibrate'),
              icon: Icons.screen_rotation_alt,
              text:
                  'The compass needs calibrating: move the phone in a '
                  'figure 8 a few times.',
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: CompassDial(
                heading: heading,
                markers: markers,
                onSelect: context.read<NavigationCubit>().selectTarget,
              ),
            ),
          ),
          _Readout(target: target, fix: fix, heading: heading),
        ],
      ),
    );
  }
}

/// Distance, which way to turn, the bearing and how good the GPS is.
class _Readout extends StatelessWidget {
  const _Readout({
    required this.target,
    required this.fix,
    required this.heading,
  });

  final CameraTrap? target;
  final GpsFix? fix;
  final double? heading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final location = target?.location;
    final fix = this.fix;
    final heading = this.heading;

    if (location == null) {
      return Text(
        'No location stored for this camera',
        key: const Key('nav_no_location'),
        style: text.titleMedium,
        textAlign: TextAlign.center,
      );
    }
    if (fix == null) {
      return Column(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(
            'Waiting for GPS…',
            key: const Key('nav_waiting'),
            style: text.titleMedium,
          ),
        ],
      );
    }

    final distance = distanceMeters(fix.point, location.point);
    final bearing = initialBearingDegrees(fix.point, location.point);
    final accuracy = fix.accuracyMeters;
    final point = compassPoint(bearing);

    final String direction;
    if (distance <= accuracy) {
      // The GPS can't tell which way any more.
      direction = "You're within GPS accuracy, look around";
    } else if (heading == null) {
      direction = 'Head $point';
    } else {
      final turn = signedAngleDelta(heading, bearing);
      direction = turn.abs() <= straightAheadDegrees
          ? 'Straight ahead'
          : 'Turn ${turn.abs().round()}° ${turn > 0 ? 'right' : 'left'}';
    }
    final weak = accuracy > poorAccuracyMeters;
    final secondary = text.bodyMedium?.copyWith(color: colors.onSurfaceVariant);

    return Column(
      children: [
        Text(
          formatDistance(distance),
          key: const Key('nav_distance'),
          style: text.displayMedium,
        ),
        Text(
          direction,
          key: const Key('nav_direction'),
          style: text.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            Text(
              '${bearing.round()}° $point',
              key: const Key('nav_bearing'),
              style: secondary,
            ),
            Text(' · ', style: secondary),
            Text(
              'GPS ±${accuracy.round()} m${weak ? ' (weak signal)' : ''}',
              key: const Key('nav_accuracy'),
              style: weak
                  ? secondary?.copyWith(color: colors.error)
                  : secondary,
            ),
          ],
        ),
      ],
    );
  }
}

/// Why there's no position, with what fixes it.
class _GpsProblem extends StatelessWidget {
  const _GpsProblem({required this.state, required this.navigation});

  final NavigationState state;
  final NavigationCubit navigation;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final availability = state.availability;

    if (availability == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text('Checking location…', style: text.titleMedium),
          ],
        ),
      );
    }

    final (icon, message, action, onAction) = state.gpsFailed
        ? (
            Icons.gps_off,
            "Couldn't get your position.",
            'Try again',
            navigation.recheck,
          )
        : switch (availability) {
            LocationAvailability.permissionRequired => (
              Icons.location_on_outlined,
              'Finding the camera needs your location.',
              'Allow location',
              navigation.requestPermission,
            ),
            LocationAvailability.approximateOnly => (
              Icons.location_searching,
              'Precise location is needed; approximate can be kilometres '
                  'off.',
              'Allow precise location',
              navigation.requestPermission,
            ),
            LocationAvailability.permissionDeniedForever => (
              Icons.location_disabled,
              'Location is not allowed for this app.',
              'Open settings',
              navigation.openSettings,
            ),
            LocationAvailability.serviceOff => (
              Icons.location_off_outlined,
              'Location is off.',
              'Turn on location',
              navigation.openSettings,
            ),
            // Not shown: ready without an error means the compass.
            LocationAvailability.ready => throw StateError('unreachable'),
          };

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: colors.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              message,
              key: const Key('nav_problem'),
              style: text.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('nav_problem_action'),
              onPressed: onAction,
              child: Text(action),
            ),
            // Asking again may not show the prompt once the user has
            // answered it; the settings always work.
            if (!state.gpsFailed &&
                availability == LocationAvailability.approximateOnly)
              TextButton(
                key: const Key('nav_settings_button'),
                onPressed: navigation.openSettings,
                child: const Text('Open settings'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(icon, color: colors.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
