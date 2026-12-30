import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/widgets/page_header.dart';

void main() {
  Future<void> pumpHeader(
    WidgetTester tester,
    PageHeader header, {
    Size size = const Size(1440, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: header)));
  }

  testWidgets('a long title and wide actions shrink instead of overflowing', (
    tester,
  ) async {
    await pumpHeader(
      tester,
      const PageHeader(
        title: 'A very long system name that cannot fit',
        subtitle: '202 of 219 games shown, 3.2 GB',
        leading: SizedBox(width: 120, height: 36),
        actions: [
          SizedBox(width: 260, height: 36),
          SizedBox(width: 160, height: 36),
        ],
      ),
      size: const Size(900, 600),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('with room to spare the subtitle is whole and actions end '
      'at the right margin', (tester) async {
    const subtitle = '330 games in 5 systems, 385.1 GB in all.';
    await pumpHeader(
      tester,
      const PageHeader(
        title: 'Home',
        subtitle: subtitle,
        actions: [SizedBox(key: Key('action'), width: 80, height: 36)],
      ),
      size: const Size(1200, 600),
    );
    final line = tester.renderObject<RenderParagraph>(find.text(subtitle));
    expect(line.didExceedMaxLines, isFalse);
    expect(tester.getRect(find.byKey(const Key('action'))).right, 1200 - 20);
  });

  // Settings puts its General | Systems switch between title and subtitle.
  testWidgets('a title trailing widget sits between title and subtitle', (
    tester,
  ) async {
    await pumpHeader(
      tester,
      const PageHeader(
        title: 'Settings',
        subtitle: 'Changes save as you go',
        titleTrailing: Text('tabs'),
      ),
    );
    final tabs = tester.getCenter(find.text('tabs')).dx;
    expect(tabs, greaterThan(tester.getCenter(find.text('Settings')).dx));
    expect(
      tabs,
      lessThan(tester.getCenter(find.text('Changes save as you go')).dx),
    );
  });
}
