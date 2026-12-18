import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/models/geo_point.dart';

/// Live maps use an editable pin during setup. Demo maps work entirely offline.
class JourneyMap extends StatefulWidget {
  const JourneyMap({
    super.key,
    required this.route,
    required this.position,
    this.live = false,
    this.onPin,
  });
  final List<GeoPoint> route;
  final GeoPoint? position;
  final bool live;
  final ValueChanged<GeoPoint>? onPin;

  @override
  State<JourneyMap> createState() => _JourneyMapState();
}

class _JourneyMapState extends State<JourneyMap> {
  final _map = MapController();

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  LatLng _latLng(GeoPoint point) => LatLng(point.lat, point.lng);

  @override
  Widget build(BuildContext context) {
    if (widget.route.isEmpty) {
      return const Center(child: Text('No route available'));
    }
    final points = widget.route.map(_latLng).toList();
    final position = widget.position;
    final current = position == null ? points.first : _latLng(position);
    final hasPin = points.length > 1;
    final line = widget.live ? [current, points.last] : points;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: current,
        initialZoom: 16,
        initialCameraFit: hasPin && points.first != points.last
            ? CameraFit.bounds(
                bounds: LatLngBounds.fromPoints(points),
                padding: const EdgeInsets.all(36),
                maxZoom: 17,
              )
            : null,
        maxZoom: 19,
        backgroundColor: AppColors.surfaceBlue,
        onTap: widget.onPin == null
            ? null
            : (_, point) =>
                  widget.onPin!(GeoPoint(point.latitude, point.longitude)),
        interactionOptions: InteractionOptions(
          flags: widget.live
              ? InteractiveFlag.all & ~InteractiveFlag.rotate
              : InteractiveFlag.none,
        ),
      ),
      children: [
        if (widget.live) const _StreetTiles(),
        if (hasPin)
          PolylineLayer(
            polylines: [
              Polyline(
                points: line,
                strokeWidth: 4,
                color: AppColors.teal,
                borderStrokeWidth: 1,
                borderColor: Colors.white,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (!widget.live)
              Marker(
                point: points.first,
                width: 16,
                height: 16,
                child: const CircleAvatar(backgroundColor: AppColors.navyMuted),
              ),
            Marker(
              point: current,
              width: 30,
              height: 30,
              child: const CircleAvatar(
                backgroundColor: AppColors.teal,
                child: Icon(
                  Icons.directions_walk_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
            ),
            if (hasPin)
              Marker(
                point: points.last,
                width: 36,
                height: 36,
                alignment: Alignment.topCenter,
                child: const Icon(
                  Icons.location_pin,
                  color: AppColors.redDark,
                  size: 36,
                ),
              ),
          ],
        ),
        if (widget.live) ...[
          Align(
            alignment: Alignment.topRight,
            child: IconButton.filled(
              tooltip: 'Center on my location',
              icon: const Icon(Icons.my_location),
              onPressed: () => _map.move(current, 16),
            ),
          ),
          const Align(
            alignment: Alignment.bottomRight,
            child: ColoredBox(
              color: Colors.white,
              child: Text(
                ' © OpenStreetMap contributors ',
                style: TextStyle(fontSize: 11, color: AppColors.navy),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _StreetTiles extends StatelessWidget {
  const _StreetTiles();

  @override
  Widget build(BuildContext context) => TileLayer(
    urlTemplate: const String.fromEnvironment(
      'MAP_TILES',
      defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    ),
    userAgentPackageName: 'com.yukthi.walk_me_home',
    maxNativeZoom: 19,
    panBuffer: 0,
    tileProvider: NetworkTileProvider(silenceExceptions: true),
  );
}
