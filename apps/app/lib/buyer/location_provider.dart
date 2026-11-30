import 'dart:math' as math;

class GeoCoordinates {
  const GeoCoordinates({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;
}

typedef LocationProvider = Future<GeoCoordinates?> Function();

Future<GeoCoordinates?> defaultLocationProvider() async => null;

double haversineMeters(GeoCoordinates a, GeoCoordinates b) {
  double toRad(double deg) => deg * math.pi / 180.0;
  const earthRadiusM = 6371000.0;
  final dLat = toRad(b.latitude - a.latitude);
  final dLon = toRad(b.longitude - a.longitude);
  final h =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(toRad(a.latitude)) *
          math.cos(toRad(b.latitude)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  final c = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  return earthRadiusM * c;
}
