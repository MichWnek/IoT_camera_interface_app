import 'package:camera_trap_app/core/geo.dart';

/// Where a camera is mounted, stored by the user while standing next to it
/// and used to navigate back to it with the compass.
class CameraLocation {
  const CameraLocation({
    required this.latitude,
    required this.longitude,
    this.updatedAt,
  }) : assert(
         latitude >= -90 && latitude <= 90,
         'latitude must be between -90 and 90',
       ),
       assert(
         longitude >= -180 && longitude <= 180,
         'longitude must be between -180 and 180',
       );

  final double latitude;
  final double longitude;

  /// When the location was stored, shown so the user knows how old it is.
  final DateTime? updatedAt;

  /// For the distance and bearing functions in `geo.dart`.
  GeoPoint get point => (latitude: latitude, longitude: longitude);

  @override
  bool operator ==(Object other) =>
      other is CameraLocation &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(latitude, longitude, updatedAt);

  CameraLocation copyWith({
    double? latitude,
    double? longitude,
    DateTime? updatedAt,
  }) => CameraLocation(
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
