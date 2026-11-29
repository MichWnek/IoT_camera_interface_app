import 'package:camera_trap_app/data/location/geolocator_location_service.dart';
import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

void main() {
  Future<LocationAvailability> availability({
    bool serviceEnabled = true,
    LocationPermission permission = LocationPermission.whileInUse,
    LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise,
  }) => GeolocatorLocationService.availabilityFrom(
    serviceEnabled: serviceEnabled,
    permission: permission,
    accuracy: () async => accuracy,
  );

  test('allowed and precise is ready', () async {
    expect(await availability(), LocationAvailability.ready);
    expect(
      await availability(permission: LocationPermission.always),
      LocationAvailability.ready,
    );
  });

  test('location switched off comes first, whatever the permission', () async {
    expect(
      await availability(
        serviceEnabled: false,
        permission: LocationPermission.denied,
      ),
      LocationAvailability.serviceOff,
    );
  });

  test('not asked yet, or unknown, can still be asked', () async {
    expect(
      await availability(permission: LocationPermission.denied),
      LocationAvailability.permissionRequired,
    );
    expect(
      await availability(permission: LocationPermission.unableToDetermine),
      LocationAvailability.permissionRequired,
    );
  });

  test('denied forever needs the app settings', () async {
    expect(
      await availability(permission: LocationPermission.deniedForever),
      LocationAvailability.permissionDeniedForever,
    );
  });

  test('allowed but only approximate is reported', () async {
    expect(
      await availability(accuracy: LocationAccuracyStatus.reduced),
      LocationAvailability.approximateOnly,
    );
  });

  test('accuracy is not asked without a permission', () async {
    var asked = false;
    await GeolocatorLocationService.availabilityFrom(
      serviceEnabled: true,
      permission: LocationPermission.denied,
      accuracy: () async {
        asked = true;
        return LocationAccuracyStatus.precise;
      },
    );
    expect(asked, isFalse);
  });
}
