import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/folder_card.dart';

void main() {
  Future<Image> logo(WidgetTester tester, int? consoleId) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: uiTheme(UiTokens.dark),
        home: Scaffold(body: ConsoleLogoPlate(consoleId: consoleId)),
      ),
    );
    return tester.widget<Image>(find.byType(Image));
  }

  testWidgets('an unknown folder gets the generic logo', (tester) async {
    final unknown = await logo(tester, null);
    final known = await logo(tester, 4);
    expect(unknown.image, isNot(known.image));
  });

  testWidgets('a logo keeps its own colors under a dark palette', (
    tester,
  ) async {
    expect((await logo(tester, 4)).color, isNull);
  });
}
