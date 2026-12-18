import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/geo_point.dart';
import '../../domain/services/place_search.dart';

/// Explicit searches only. No device coordinates or continuous lookups.
class NominatimSearch implements PlaceSearch {
  NominatimSearch(this.client);
  final http.Client client;
  final _cache = <Uri, List<Place>>{};
  final _cooldown = Stopwatch();
  bool _busy = false;

  @override
  Future<List<Place>> search(String query, Uri endpoint) async {
    if (query.trim().isEmpty) return const [];
    if (endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty) {
      throw const SearchFailure('Choose a valid HTTPS search endpoint.');
    }
    final url = endpoint.replace(
      queryParameters: {'q': query.trim(), 'format': 'jsonv2', 'limit': '5'},
    );
    final cached = _cache[url];
    if (cached != null) return cached;
    if (_busy ||
        (_cooldown.isRunning &&
            _cooldown.elapsed < const Duration(seconds: 1))) {
      throw const SearchFailure('Wait a second before searching again.');
    }
    _busy = true;
    _cooldown
      ..reset()
      ..start();
    try {
      final response = await client
          .get(
            url,
            headers: {
              'User-Agent': 'WalkMeHome/1.0 (com.yukthi.walk_me_home; https://github.com/harikiran-8679/Walk_Me_Home)',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) throw const FormatException();
      final places = <Place>[];
      for (final row in jsonDecode(utf8.decode(response.bodyBytes)) as List) {
        final lat = double.tryParse('${row["lat"]}');
        final lng = double.tryParse('${row["lon"]}');
        final name = row['display_name'];
        if (lat != null &&
            lat.abs() <= 90 &&
            lng != null &&
            lng.abs() <= 180 &&
            name is String &&
            name.isNotEmpty) {
          places.add((name: name, point: GeoPoint(lat, lng)));
        }
      }
      if (_cache.length >= 40) _cache.remove(_cache.keys.first);
      return _cache[url] = List.unmodifiable(places);
    } catch (_) {
      throw const SearchFailure(
        'Search unavailable. Tap the map to choose a destination.',
      );
    } finally {
      _busy = false;
    }
  }
}
