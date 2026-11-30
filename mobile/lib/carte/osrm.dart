import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class DrivingRoute {
  const DrivingRoute({
    required this.points,
    required this.distanceM,
    required this.durationS,
  });

  final List<LatLng> points;
  final double distanceM;
  final double durationS;
}

DrivingRoute parseOsrmBody(Map<String, dynamic> data) {
  final routes = data['routes'];
  if (routes is! List || routes.isEmpty || routes.first is! Map) {
    throw Exception('Aucun itinéraire trouvé');
  }
  final route = Map<String, dynamic>.from(routes.first as Map);
  final geom = route['geometry'];
  if (geom is! Map) throw Exception('Aucun itinéraire trouvé');
  final coords = geom['coordinates'];
  if (coords is! List || coords.isEmpty) throw Exception('Aucun itinéraire trouvé');
  final points = <LatLng>[
    for (final c in coords)
      if (c is List && c.length >= 2 && c[0] is num && c[1] is num)
        LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
  ];
  if (points.isEmpty) throw Exception('Aucun itinéraire trouvé');
  return DrivingRoute(
    points: points,
    distanceM: (route['distance'] as num?)?.toDouble() ?? 0,
    durationS: (route['duration'] as num?)?.toDouble() ?? 0,
  );
}

class OsrmException implements Exception {
  OsrmException(this.code, this.message, this.status);
  final String code;
  final String message;
  final int status;

  @override
  String toString() => message;
}

/// Itinéraire voiture via OSRM public, le même service que la carte web.
Future<DrivingRoute> fetchDrivingRoute({
  required double fromLon,
  required double fromLat,
  required double toLon,
  required double toLat,
}) async {
  final uri = Uri.parse(
    'https://router.project-osrm.org/route/v1/driving/'
    '$fromLon,$fromLat;$toLon,$toLat?overview=full&geometries=geojson',
  );
  final r = await http.get(uri, headers: const {'User-Agent': 'GLACETRACK/1.0'});
  final decoded = jsonDecode(r.body);
  final data = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
  if (r.statusCode != 200 || data['code'] != 'Ok') {
    throw OsrmException(
      data['code']?.toString() ?? 'Http${r.statusCode}',
      data['message']?.toString() ?? 'Itinéraire indisponible',
      r.statusCode,
    );
  }
  return parseOsrmBody(data);
}

/// Message français. Le 400 « NoRoute » arrive quand le GPS de l'émulateur
/// est encore à Mountain View, trop loin de la Tunisie pour un trajet routier.
String messageItineraire(Object error, double lat, double lon) {
  final gps = 'GPS ${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}';
  if (error is OsrmException &&
      (error.code == 'NoRoute' || error.code == 'NoSegment' || error.code == 'InvalidUrl')) {
    return 'Aucun itinéraire routier depuis $gps. '
        'Sur l\'émulateur : contrôles étendus (⋯) → Location, '
        'puis une position en Tunisie, par exemple 36.8065 et 10.1815.';
  }
  if (error is OsrmException) {
    return 'Itinéraire indisponible (${error.code}) depuis $gps.';
  }
  return 'Itinéraire indisponible depuis $gps. $error';
}

String formatDistance(double meters) {
  if (meters >= 1000) return '${(meters / 1000).toStringAsFixed(1)} km';
  return '${meters.round()} m';
}

String formatDuration(double seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '$minutes min';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}
