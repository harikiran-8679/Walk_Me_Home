import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/data/mock/mock_volunteer_directory.dart';
import 'package:walk_me_home/domain/models/geo_point.dart';
import 'package:walk_me_home/domain/models/responder.dart';

void main() {
  const directory = MockVolunteerDirectory();
  const center = GeoPoint(17.3850, 78.4867);

  test('300 m returns only the closest verified volunteers', () async {
    final close = await directory.findNearbyVolunteers(
      center: center,
      radiusMeters: 300,
    );

    expect(close.map((responder) => responder.id).toList(), [
      'volunteer-meera',
      'volunteer-rahul',
    ]);
    expect(
      close.every(
        (responder) => responder.kind == ResponderKind.verifiedVolunteer,
      ),
      isTrue,
    );
    expect(close.every((responder) => responder.distanceMeters <= 300), isTrue);
  });

  test('500 m widens the circle and fixed responders are separate', () async {
    final wide = await directory.findNearbyVolunteers(
      center: center,
      radiusMeters: 500,
    );
    final fixed = await directory.findNearbyFixedResponders(
      center: center,
      radiusMeters: 500,
    );

    expect(wide.length, 4);
    expect(wide.every((responder) => responder.distanceMeters <= 500), isTrue);
    expect(fixed.length, 3);
    expect(fixed.map((responder) => responder.kind).toSet(), {
      ResponderKind.shop,
      ResponderKind.securityGuard,
      ResponderKind.petrolPump,
    });
  });
}
