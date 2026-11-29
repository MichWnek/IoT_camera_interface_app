import 'dart:math' as math;

/// A point on the Earth in degrees: where the phone is, or a camera.
///
/// A record rather than a class, so the GPS fix and [CameraLocation] can
/// both hand one over without this file knowing about either.
typedef GeoPoint = ({double latitude, double longitude});

/// Mean Earth radius (IUGG). The error of treating the Earth as a sphere is
/// under 0.5%, far less than phone GPS error at the distances walked here.
const earthRadiusMeters = 6371008.8;

double _toRadians(double degrees) => degrees * math.pi / 180;
double _toDegrees(double radians) => radians * 180 / math.pi;

/// Straight-line ("as the crow flies") distance along the Earth's surface,
/// with the haversine formula.
double distanceMeters(GeoPoint from, GeoPoint to) {
  final lat1 = _toRadians(from.latitude);
  final lat2 = _toRadians(to.latitude);
  final dLat = lat2 - lat1;
  final dLon = _toRadians(to.longitude - from.longitude);
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLon / 2), 2);
  // min() guards against rounding pushing h a hair above 1.
  return 2 * earthRadiusMeters * math.asin(math.sqrt(math.min(1.0, h)));
}

/// The compass direction to walk from [from] to reach [to]: 0–360°,
/// clockwise from **true** north (0 = north, 90 = east).
///
/// It's the *initial* bearing; over long distances the direction changes
/// along the way, but over a few kilometres the difference is negligible.
/// For the same point it returns 0.
double initialBearingDegrees(GeoPoint from, GeoPoint to) {
  final lat1 = _toRadians(from.latitude);
  final lat2 = _toRadians(to.latitude);
  final dLon = _toRadians(to.longitude - from.longitude);
  final y = math.sin(dLon) * math.cos(lat2);
  final x =
      math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return normalizeDegrees(_toDegrees(math.atan2(y, x)));
}

/// Any angle as 0 ≤ result < 360, e.g. -90 → 270, 370 → 10.
double normalizeDegrees(double degrees) {
  // Dart's % is never negative for a positive divisor, but a tiny negative
  // angle like -1e-15 rounds up to exactly 360.0.
  final result = degrees % 360;
  return result == 360 ? 0 : result;
}

/// How far to turn from [from] to face [to], the short way round:
/// -180 < result ≤ 180, negative = turn left (anticlockwise).
///
/// E.g. from 350° to 10° is +20 (turn right), not -340.
double signedAngleDelta(double from, double to) {
  final delta = normalizeDegrees(to - from);
  return delta > 180 ? delta - 360 : delta;
}

/// Calms a jittery compass heading.
///
/// Each new reading moves the output only part of the way ([smoothing]), so
/// the dial doesn't shake. Averaging the angles directly would break at
/// north: 359° and 1° average to 180°, the opposite direction. Instead each
/// heading is averaged as a direction on the unit circle (its cosine and
/// sine), which has no seam at 0°.
class HeadingSmoother {
  /// [smoothing] is how much of each new reading is taken: 1 = no smoothing,
  /// smaller = calmer but slower to follow a turn.
  HeadingSmoother({this.smoothing = 0.2})
    : assert(smoothing > 0 && smoothing <= 1, 'smoothing must be in (0, 1]');

  final double smoothing;

  double? _x; // cosine part
  double? _y; // sine part

  /// The smoothed heading, or null before the first reading.
  double? get value {
    final x = _x, y = _y;
    if (x == null || y == null) return null;
    return normalizeDegrees(_toDegrees(math.atan2(y, x)));
  }

  /// Takes a reading in degrees and returns the new smoothed heading.
  /// The first reading is taken as it is.
  double add(double degrees) {
    final radians = _toRadians(degrees);
    final x = math.cos(radians), y = math.sin(radians);
    final oldX = _x, oldY = _y;
    if (oldX == null || oldY == null) {
      _x = x;
      _y = y;
    } else {
      _x = oldX + smoothing * (x - oldX);
      _y = oldY + smoothing * (y - oldY);
    }
    return value!;
  }

  /// Forget the history, e.g. after the compass was unavailable for a while.
  void reset() {
    _x = null;
    _y = null;
  }
}

/// A distance for people walking: "< 10 m", "350 m", "1.2 km", "12.5 km".
///
/// Metres go in steps of 10: phone GPS is rarely better than that, so the
/// number doesn't flicker with every reading, and it changes about every
/// 10 steps walked. Under 10 m it says so rather than "0 m", which would
/// suggest the camera is right here.
String formatDistance(double meters) {
  if (meters < 10) return '< 10 m';
  final rounded = (meters / 10).round() * 10;
  if (rounded < 1000) return '$rounded m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}

const _compassPoints = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

/// The nearest of the 8 compass points: 0 → "N", 50 → "NE", 322 → "NW".
String compassPoint(double degrees) =>
    _compassPoints[((normalizeDegrees(degrees) + 22.5) ~/ 45) % 8];
