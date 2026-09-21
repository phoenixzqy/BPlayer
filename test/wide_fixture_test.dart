import 'package:bplayer/app/bplayer_app.dart';
import 'package:bplayer/features/following/following_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/wide_fixture.dart' as fixture;

void main() {
  testWidgets('native width fixture opens the real following surface', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(fixture.main);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(FollowingView), findsOneWidget);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byType(FollowingView), findsOneWidget);
    final services = tester
        .widget<BPlayerApp>(find.byType(BPlayerApp))
        .services;
    expect(services.following!.followed, hasLength(50));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });
}
