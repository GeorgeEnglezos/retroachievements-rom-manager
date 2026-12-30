import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/screens/logs_screen.dart';
import 'package:rarm/services/log_service.dart';
import 'package:rarm/widgets/page_header.dart';
import 'package:rarm/widgets/phone_header.dart';

import '../support/fixtures.dart';

void main() {
  setUp(LogService.clear);
  tearDown(LogService.clear);

  Future<void> pump(WidgetTester tester) async {
    if (tester.view.physicalSize.width == 2400) {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LogsScreen())),
    );
    await tester.pump();
  }

  testWidgets('desktop: header, counts and one row per line', (tester) async {
    useDesktopViewport(tester);
    LogService.info('Scan', 'found 3 files');
    LogService.warning('Hash', 'no match for a file');
    LogService.error('Fetch', 'request timed out');
    await pump(tester);

    expect(find.widgetWithText(PageHeader, 'Logs'), findsOneWidget);
    expect(find.text('What RARM did, for troubleshooting'), findsOneWidget);
    expect(find.textContaining('Started '), findsOneWidget);
    expect(find.textContaining('3 lines'), findsOneWidget);
    expect(find.text('1 error'), findsOneWidget);
    expect(find.text('1 warning'), findsOneWidget);
    expect(find.text('Following new lines'), findsOneWidget);
    // Warnings read WARN, not WARNING.
    expect(find.text('WARN'), findsOneWidget);
    expect(find.text('Hash: no match for a file'), findsOneWidget);
  });

  testWidgets('desktop: Clear current session empties the live view', (
    tester,
  ) async {
    useDesktopViewport(tester);
    LogService.info('Scan', 'found 3 files');
    await pump(tester);

    await tester.tap(find.text('Clear current session'));
    await tester.pump();

    expect(find.text('Scan: found 3 files'), findsNothing);
    expect(find.text('No logs yet.'), findsOneWidget);
  });

  testWidgets('phone: one column with the counts and the message on its own '
      'line', (tester) async {
    LogService.info('Scan', 'found 3 files');
    LogService.error('Fetch', 'request timed out');
    await pump(tester);

    expect(find.byType(PageHeader), findsNothing);
    expect(find.widgetWithText(PhoneHeader, 'Logs'), findsOneWidget);
    expect(find.text('1 error, 0 warnings'), findsOneWidget);
    expect(find.textContaining(', 2 lines'), findsOneWidget);
    expect(find.text('found 3 files'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Following new lines'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: the bin empties the live view', (tester) async {
    LogService.info('Scan', 'found 3 files');
    await pump(tester);

    await tester.tap(find.byTooltip('Clear current session logs'));
    await tester.pump();

    expect(find.text('No logs yet.'), findsOneWidget);
  });

  testWidgets('phone: the session field lists the sessions', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Current session'));
    await tester.pumpAndSettle();
    expect(find.text('Saved sessions'), findsOneWidget);

    await tester.tap(find.text('Current session').last);
    await tester.pumpAndSettle();
    expect(find.text('Saved sessions'), findsNothing);
  });
}
