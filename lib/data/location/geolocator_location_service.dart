import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// [LocationService] on the phone's GPS, through the `geolocator` plugin.
class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<LocationAvailability> availability() async => availabilityFrom(
    serviceEnabled: await Geolocator.isLocationServiceEnabled(),
    permission: await Geolocator.checkPermission(),
    // Only asked when it matters: it fails without a permission.
    accuracy: () => Geolocator.getLocationAccuracy(),
  );

  /// The decision behind [availability], kept apart from the plugin so it
  /// can be tested.
  @visibleForTesting
  static Future<LocationAvailability> availabilityFrom({
    required bool serviceEnabled,
    required LocationPermission permission,
    required Future<LocationAccuracyStatus> Function() accuracy,
  }) async {
    if (!serviceEnabled) return LocationAvailability.serviceOff;
    switch (permission) {
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationAvailability.permissionRequired;
      case LocationPermission.deniedForever:
        return LocationAvailability.permissionDeniedForever;
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        return await accuracy() == LocationAccuracyStatus.reduced
            ? LocationAvailability.approximateOnly
            : LocationAvailability.ready;
    }
  }

  @override
  Future<LocationAvailability> requestPermission() async {
    // On Android, asking again while only approximate is allowed offers the
    // switch to precise. Once denied forever it returns at once, no prompt.
    await Geolocator.requestPermission();
    return availability();
  }

  @override
  Future<void> openSettings(LocationAvailability problem) async {
    if (problem == LocationAvailability.serviceOff) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  @override
  Stream<GpsFix> fixes() =>
      Geolocator.getPositionStream(locationSettings: _settings).map(
        (position) => GpsFix(
          point: (latitude: position.latitude, longitude: position.longitude),
          accuracyMeters: position.accuracy,
          time: position.timestamp,
        ),
      );

  /// Best accuracy, and every reading even when standing still: storing a
  /// location waits for the accuracy to improve without moving.
  static LocationSettings get _settings =>
      defaultTargetPlatform == TargetPlatform.android
      ? AndroidSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 1),
        )
      : const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 0,
        );
}
