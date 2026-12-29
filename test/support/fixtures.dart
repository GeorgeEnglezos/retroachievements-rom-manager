import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared test data. Only helpers that were byte-identical across files live
/// here; per-file builders stay in their own file.

/// 1x1 transparent PNG, valid for Image.file in tests.
final kTinyPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// Widens the test surface to a desktop window. The app is desktop-first, so
/// its action bars are laid out wider than the default 800px test surface.
void useDesktopViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Upright and on its side: the two shapes every phone layout must fit.
const kPhoneSizes = [Size(360, 728), Size(800, 360)];

/// Sets the test surface to a phone with large system text.
void usePhoneViewport(
  WidgetTester tester, {
  Size size = const Size(360, 728),
  double textScale = 1.3,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}
