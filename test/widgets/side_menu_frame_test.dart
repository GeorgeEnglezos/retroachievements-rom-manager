import 'package:material_ui/material_ui.dart';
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

  testWidgets('shrunk (Ctrl+B) the menu is a strip of icons that still go to '
      'the shell', (tester) async {
    useDesktopViewport(tester);
    sideMenuHiddenListenable.value = true;
    int? picked;
    shellNavigate = (i) => picked = i;
    await tester.pumpWidget(host());
    expect(tester.getTopLeft(find.text('page')).dx, SideMenu.iconsWidth);
    expect(find.text('Storage'), findsNothing);
    await tester.tap(find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Storage'));
    expect(picked, 4);
  });

  testWidgets('a narrow window gets the page only', (tester) async {
    await tester.pumpWidget(host());
    expect(find.byType(SideMenu), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });
}
