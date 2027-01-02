import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/home_pictures.dart';

void main() {
  late Directory tmp;

  setUp(() async => tmp = await Directory.systemTemp.createTemp('home_pics'));
  tearDown(() => tmp.delete(recursive: true));

  test('a picture is copied in, and swept when Home no longer shows it',
      () async {
    final pictures = HomePictures(Directory(p.join(tmp.path, 'kept')));
    // Nothing to sweep before the first one.
    await pictures.sweep(const {});

    final original = File(p.join(tmp.path, 'mine.PNG'));
    await original.writeAsBytes([1, 2, 3]);
    final first = await pictures.add(original.path);
    final second = await pictures.add(original.path);
    expect(first, isNot(second));
    expect(p.extension(first), '.PNG');

    // The original may go: the copy stays.
    await original.delete();
    expect(await File(first).readAsBytes(), [1, 2, 3]);

    await pictures.sweep({second});
    expect(File(first).existsSync(), isFalse);
    expect(File(second).existsSync(), isTrue);
    await pictures.sweep(const {});
    expect(File(second).existsSync(), isFalse);
  });
}
