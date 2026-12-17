import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/app.dart';
import 'package:walk_me_home/core/config/app_config.dart';

void main() {
  testWidgets('shows the app name and the persistent demo badge', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: WalkMeHomeApp()));
    await tester.pumpAndSettle();

    expect(find.text('Walk Me Home'), findsOneWidget);
    expect(find.text(AppConfig.demoBadgeText), findsOneWidget);
  });
}
