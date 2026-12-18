import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/constants/safety_config.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/geo_math.dart';
import '../../core/utils/time_format.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/services/location_service.dart';
import '../../domain/services/cloud_service.dart';
import '../../domain/services/place_search.dart';
import 'journey_controller.dart';
import 'journey_map.dart';

class JourneySetupScreen extends ConsumerStatefulWidget {
  const JourneySetupScreen({super.key});

  @override
  ConsumerState<JourneySetupScreen> createState() => _JourneySetupScreenState();
}

class _JourneySetupScreenState extends ConsumerState<JourneySetupScreen> {
  GeoPoint? _origin;
  Place? _destination;
  String? _error;
  bool _busy = false;
  int _mapVersion = 0;

  @override
  void initState() {
    super.initState();
    if (!ref.read(journeyControllerProvider).isActive) _locate();
  }

  Future<void> _locate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final service = ref.read(locationServiceProvider);
    try {
      final point = await service.refreshCurrentPosition();
      if (!mounted) return;
      if (point == null) throw LocationFailure.unavailable;
      setState(() {
        _origin = point;
        _mapVersion++;
        if (service.route.isNotEmpty) {
          _destination = (name: 'Simulated walk', point: service.route.last);
        }
      });
    } on LocationFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final destination = _destination;
    if (destination == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final started = await ref
          .read(journeyControllerProvider.notifier)
          .startJourney(
            destination: destination.name,
            target: destination.point,
          );
      if (!mounted) return;
      if (started) {
        context.go(AppRoutes.journey);
      } else {
        setState(
          () => _error = 'Could not start the journey. Check your destination.',
        );
      }
    } on CloudFailure {
      if (!mounted) return;
      ref.read(appModeProvider.notifier).select(AppMode.demo);
      context.go(AppRoutes.home);
    } on LocationFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(appModeProvider) == AppMode.live;
    final service = ref.watch(locationServiceProvider);
    final config = ref.watch(safetyConfigProvider);
    final origin = _origin;
    final destination = _destination;
    final meters = origin == null || destination == null
        ? null
        : live
        ? distanceMeters(origin, destination.point)
        : pathLength(service.route);
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: Text(live ? 'Live journey' : 'Demo (simulated)'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                children: [
                  if (ref.watch(journeyControllerProvider).isActive)
                    FilledButton(
                      onPressed: () => context.go(AppRoutes.journey),
                      child: const Text('Open journey'),
                    )
                  else ...[
                    Text(
                      live
                          ? 'Tap the map to drop a destination pin.'
                          : 'Simulated walking route',
                      style: theme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      live
                          ? 'The map loads tiles from OpenStreetMap. The line shows direct distance, not street directions.'
                          : ref.read(appModeProvider.notifier).origin == null
                          ? 'Sample starting point. No GPS fix was available.'
                          : 'Starts near your phone. Movement is simulated.',
                    ),
                    if (_busy) const LinearProgressIndicator(),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: const TextStyle(color: AppColors.redDark),
                      ),
                      OutlinedButton(
                        onPressed: _busy ? null : _locate,
                        child: const Text('Retry location'),
                      ),
                    ],
                    if (origin != null) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 285,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: JourneyMap(
                            key: ValueKey(_mapVersion),
                            route: live
                                ? [
                                    origin,
                                    if (destination != null) destination.point,
                                  ]
                                : service.route,
                            position: origin,
                            live: live,
                            onPin: !live || _busy
                                ? null
                                : (point) {
                                    setState(
                                      () => _destination = (
                                        name:
                                            'Pin ${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}',
                                        point: point,
                                      ),
                                    );
                                  },
                          ),
                        ),
                      ),
                      if (live) ...[
                        Text(
                          'GPS accuracy ±${service.accuracyMeters?.round() ?? "–"} m',
                          style: theme.bodySmall,
                        ),
                        _PlaceSearch(
                          onSelected: (place) => setState(() {
                            _destination = place;
                            _mapVersion++;
                          }),
                        ),
                      ],
                      if (meters != null && destination != null) ...[
                        const SizedBox(height: 12),
                        AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(destination.name, style: theme.titleSmall),
                              const SizedBox(height: 6),
                              Text(
                                '${formatDistance(meters)} · ${formatRemaining(walkingTime(meters))} at 1.4 m/s',
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (!live) ...[
                        const SizedBox(height: 12),
                        SegmentedButton<DemoSpeed>(
                          segments: const [
                            ButtonSegment(
                              value: DemoSpeed.real,
                              label: Text('Real 1x'),
                            ),
                            ButtonSegment(
                              value: DemoSpeed.fast5x,
                              label: Text('Demo 5x'),
                            ),
                          ],
                          selected: {ref.watch(demoSpeedProvider)},
                          onSelectionChanged: (value) => ref
                              .read(demoSpeedProvider.notifier)
                              .setSpeed(value.single),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        live
                            ? 'Location and phone battery go to the server. Share guardian links after starting. SMS and 112 are simulated.'
                            : 'Heartbeats every ${config.heartbeatInterval.inSeconds} s. Monitoring and alerts are simulated.',
                        style: theme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _busy || destination == null ? null : _start,
                        icon: const Icon(Icons.directions_walk),
                        label: const Text('Start journey'),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: DemoBadge(),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaceSearch extends ConsumerStatefulWidget {
  const _PlaceSearch({required this.onSelected});
  final ValueChanged<Place> onSelected;

  @override
  ConsumerState<_PlaceSearch> createState() => _PlaceSearchState();
}

class _PlaceSearchState extends ConsumerState<_PlaceSearch> {
  final _query = TextEditingController();
  final _endpoint = TextEditingController(
    text: const String.fromEnvironment(
      'NOMINATIM_SEARCH_URL',
      defaultValue: 'https://nominatim.openstreetmap.org/search',
    ),
  );
  List<Place> _results = const [];
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _query.dispose();
    _endpoint.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_busy || _query.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _results = const [];
      _error = null;
    });
    try {
      final endpoint = Uri.tryParse(_endpoint.text.trim());
      if (endpoint == null) {
        throw const SearchFailure('Invalid search endpoint.');
      }
      final places = await ref
          .read(placeSearchProvider)
          .search(_query.text, endpoint);
      if (!mounted) return;
      setState(() {
        _results = places;
        if (places.isEmpty) {
          _error = 'No places found. Try a public landmark and city.';
        }
      });
    } on SearchFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const Text('Search public places'),
    children: [
      const Text(
        'Only Search sends your text to Nominatim. Avoid private addresses. Public service for single-device testing only. © OpenStreetMap contributors.',
      ),
      TextField(
        controller: _query,
        enabled: !_busy,
        onSubmitted: (_) => _search(),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          labelText: 'Landmark and city',
          suffixIcon: IconButton(
            onPressed: _busy ? null : _search,
            tooltip: 'Search',
            icon: const Icon(Icons.search),
          ),
        ),
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!),
      for (final place in _results)
        ListTile(
          title: Text(place.name),
          onTap: () {
            widget.onSelected(place);
            setState(() {
              _query.clear();
              _results = const [];
            });
          },
        ),
      ExpansionTile(
        title: const Text('Search provider'),
        children: [
          TextField(
            controller: _endpoint,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'Nominatim HTTPS search endpoint',
            ),
          ),
        ],
      ),
    ],
  );
}
