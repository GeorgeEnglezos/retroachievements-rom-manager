import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/screens/dashboard_screen.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/widgets/page_header.dart';
import 'package:rarm/widgets/phone_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Real IO under runAsync, as cull_screen_test.dart explains. Only the empty
// library: a populated one hangs the pump (same note there).
void main() {
  Future<void> pumpHome(WidgetTester tester, Size size) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final dataDir = Directory.systemTemp.createTempSync('home_screen_empty');
    addTearDown(() => dataDir.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardScreen(library: Library(baseDir: dataDir)),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
  }

  testWidgets('desktop puts the page header over Home, empty state included', (
    tester,
  ) async {
    await pumpHome(tester, const Size(1440, 900));
    expect(find.byType(PageHeader), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Go to Library'), findsNothing); // no shell callback here
    expect(find.text('Your dashboard fills up as you play'), findsOneWidget);
  });

  testWidgets('a phone gets the phone header instead', (
    tester,
  ) async {
    await pumpHome(tester, const Size(400, 900));
    expect(find.byType(PageHeader), findsNothing);
    expect(find.byType(PhoneHeader), findsOneWidget);
  });
}
