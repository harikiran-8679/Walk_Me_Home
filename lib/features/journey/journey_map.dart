import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/models/geo_point.dart';

/// Offline route map. It draws the route from [LocationService] without
/// network tiles, so it works with no internet connection.
class JourneyMap extends StatelessWidget {
  const JourneyMap({super.key, required this.route, required this.position});

  final List<GeoPoint> route;
  final GeoPoint? position;

  LatLng _toLatLng(GeoPoint point) => LatLng(point.lat, point.lng);

  @override
  Widget build(BuildContext context) {
    if (route.isEmpty) {
      return const ColoredBox(
        color: AppColors.surfaceBlue,
        child: Center(
          child: Text(
            'No route available',
            style: TextStyle(color: AppColors.navyMuted),
          ),
        ),
      );
    }

    final points = route.map(_toLatLng).toList();
    final start = points.first;
    final end = points.last;
    final center = LatLng(
      (start.latitude + end.latitude) / 2,
      (start.longitude + end.longitude) / 2,
    );

    final markers = <Marker>[
      Marker(
        point: start,
        width: 16,
        height: 16,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.navyMuted,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
        ),
      ),
      Marker(
        point: end,
        width: 34,
        height: 34,
        child: const Icon(
          Icons.flag_rounded,
          color: AppColors.orange,
          size: 30,
        ),
      ),
      if (position != null)
        Marker(
          point: _toLatLng(position!),
          width: 34,
          height: 34,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.teal,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [
                BoxShadow(color: AppColors.shadow, blurRadius: 8),
              ],
            ),
            child: const Icon(
              Icons.directions_walk_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
        ),
    ];

    return FlutterMap(
      options: MapOptions(
        initialCenter: center,
        initialZoom: 13.4,
        backgroundColor: AppColors.surfaceBlue,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.none,
        ),
      ),
      children: [
        PolylineLayer(
          polylines: [
            Polyline(
              points: points,
              strokeWidth: 5,
              color: AppColors.teal,
              borderStrokeWidth: 2,
              borderColor: Colors.white,
            ),
          ],
        ),
        MarkerLayer(markers: markers),
      ],
    );
  }
}
