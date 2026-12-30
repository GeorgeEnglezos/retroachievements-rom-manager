import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/screens/scan_health_screen.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/widgets/page_header.dart';
import 'package:rarm/widgets/side_menu_frame.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixtures.dart';

// The screen loads the library from disk; real IO only completes inside
// runAsync (see cull_screen_test.dart). An empty library is enough to check
// the layout: every count card, both export cards and the header.
Future<void> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final dataDir = Directory.systemTemp.createTempSync('scan_health_screen');
  addTearDown(() => dataDir.deleteSync(recursive: true));
  await tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        home: ScanHealthScreen(library: Library(baseDir: dataDir)),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });
  await tester.pump();
}

void main() {
  testWidgets('desktop: page header with the counts line, menu beside it', (
    tester,
  ) async {
    useDesktopViewport(tester);
    await _pump(tester);

    expect(find.byType(SideMenuFrame), findsOneWidget);
    expect(find.byType(PageHeader), findsOneWidget);
    expect(find.text('0 ROMs in 0 systems'), findsOneWidget);
    expect(find.text('Library /'), findsOneWidget);
  });

  testWidgets('Export system is disabled with no systems', (tester) async {
    useDesktopViewport(tester);
    await _pump(tester);

    final button = tester.widget<UiButton>(
      find.widgetWithText(UiButton, 'Export system...'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a phone keeps the app bar layout', (tester) async {
    await _pump(tester);

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(PageHeader), findsNothing);
    expect(find.text('Total ROMs'), findsOneWidget);
  });
}
