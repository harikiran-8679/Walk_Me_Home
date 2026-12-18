import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:walk_me_home/data/location/nominatim_search.dart';
import 'package:walk_me_home/domain/models/geo_point.dart';
import 'package:walk_me_home/domain/services/place_search.dart';

void main() {
  final endpoint = Uri.https('places.example.org', '/search');
  test('explicit searches have attribution identity, omit GPS, cache results and limit traffic', () async {
    var count = 0;
    final search = NominatimSearch(
      MockClient((request) async {
        count++;
        expect(request.url.queryParameters, {
          'q': 'City Park',
          'format': 'jsonv2',
          'limit': '5',
        });
        expect(request.headers['User-Agent'], contains('WalkMeHome'));
        return http.Response(
          '[{"lat":"12.2","lon":"77.4","display_name":"City Park"},{"lat":"92","lon":"1","display_name":"Invalid"}]',
          200,
        );
      }),
    );
    expect(await search.search('  ', endpoint), isEmpty);
    final result = await search.search('City Park', endpoint);
    expect(result.single.point, const GeoPoint(12.2, 77.4));
    expect(await search.search(' City Park ', endpoint), same(result));
    await expectLater(
      search.search('Station', endpoint),
      throwsA(isA<SearchFailure>()),
    );
    expect(count, 1);
  });

  test('unavailable place provider reports failure and never invents a destination', () async {
    final search = NominatimSearch(
      MockClient((_) async => http.Response('Offline', 503)),
    );
    await expectLater(
      search.search('Station', endpoint),
      throwsA(isA<SearchFailure>()),
    );
    await expectLater(
      search.search('Station', Uri.parse('http://places.example.org/search')),
      throwsA(isA<SearchFailure>()),
    );
  });
}
