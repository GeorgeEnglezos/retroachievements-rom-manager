import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/side_menu.dart';
import 'package:rarm/widgets/app_shell.dart';
import 'package:rarm/widgets/side_menu.dart';
import 'package:rarm/widgets/side_menu_frame.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    shellNavigate = null;
    sideMenuHiddenListenable.value = false;
  });

  Widget host() => const MaterialApp(
    home: Scaffold(body: SideMenuFrame(child: Text('page'))),
  );

  testWidgets('a desktop window draws the menu with Library current, and a '
      'pick goes to the shell', (tester) async {
    useDesktopViewport(tester);
    int? picked;
    shellNavigate = (i) => picked = i;
    await tester.pumpWidget(host());

    final menu = tester.widget<SideMenu>(find.byType(SideMenu));
    expect(kShellDests[menu.active].$1, 'Library');
    expect(find.text('page'), findsOneWidget);

    await tester.tap(find.text(kShellDests[0].$1));
    expect(picked, 0);
  });

  testWidgets('with the menu hidden (Ctrl+B) only the page shows', (
    tester,
  ) async {
    useDesktopViewport(tester);
    sideMenuHiddenListenable.value = true;
    await tester.pumpWidget(host());
    expect(find.byType(SideMenu), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });

  testWidgets('a narrow window gets the page only', (tester) async {
    await tester.pumpWidget(host());
    expect(find.byType(SideMenu), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });
}
