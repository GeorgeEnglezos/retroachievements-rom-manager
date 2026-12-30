import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:rarm/widgets/save_file_as.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.temp);
  final String temp;
  @override
  Future<String?> getTemporaryPath() async => temp;
}

class _Picker extends FilePickerPlatform {
  _Picker({this.saveTo, this.streams = false});
  final String? saveTo; // null = the user cancels
  final bool streams;
  final saved = <int>[];

  @override
  bool get supportsSaveFileFromStream => streams;

  Uri? get _picked => saveTo == null ? null : Uri.file(saveTo!);

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved.addAll(bytes);
    return _picked;
  }

  @override
  Future<Uri?> saveFileFromStream({
    required String fileName,
    required Stream<Uint8List> data,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    await data.forEach(saved.addAll);
    return _picked;
  }
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('save_as');
    PathProviderPlatform.instance = _Paths(tmp.path);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<String?> save(_Picker picker,
      {required bool mobile, Future<void> Function(File)? write}) {
    FilePickerPlatform.instance = picker;
    return saveFileAs(
      dialogTitle: 'Save',
      fileName: 'report.csv',
      write: write ?? (f) => f.writeAsString('hello'),
      mobile: mobile,
    );
  }

  test('desktop: fills the chosen file in place', () async {
    final target = p.join(tmp.path, 'chosen.csv');
    expect(await save(_Picker(saveTo: target), mobile: false), target);
    expect(File(target).readAsStringSync(), 'hello');
  });

  test('desktop: a cancel writes nothing', () async {
    var wrote = false;
    final path = await save(_Picker(), mobile: false, write: (_) async {
      wrote = true;
    });
    expect(path, isNull);
    expect(wrote, isFalse);
  });

  for (final streams in [true, false]) {
    test('phone (streams: $streams): hands the contents to the picker',
        () async {
      final picker = _Picker(saveTo: '/chosen/report.csv', streams: streams);
      expect(await save(picker, mobile: true), 'report.csv');
      expect(String.fromCharCodes(picker.saved), 'hello');
      expect(tmp.listSync(), isEmpty, reason: 'the temporary copy is gone');
    });
  }

  test('phone: a failed write is thrown and leaves no copy', () async {
    await expectLater(
      save(_Picker(saveTo: '/x'), mobile: true, write: (_) => throw 'full'),
      throwsA('full'),
    );
    expect(tmp.listSync(), isEmpty);
  });
}
