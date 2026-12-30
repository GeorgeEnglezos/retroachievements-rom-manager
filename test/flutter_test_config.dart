import 'dart:async';

import 'package:rarm/widgets/ui/marquee_text.dart';

/// Runs before every test file. Titles roll without end on a touch screen,
/// which would keep pumpAndSettle waiting forever.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  MarqueeText.touchLaps = 1;
  await testMain();
}
