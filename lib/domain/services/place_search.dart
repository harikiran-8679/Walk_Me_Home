import '../models/geo_point.dart';

typedef Place = ({String name, GeoPoint point});

abstract interface class PlaceSearch {
  Future<List<Place>> search(String query, Uri endpoint);
}

class SearchFailure implements Exception {
  const SearchFailure(this.message);
  final String message;
}
