import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Asks where to save [fileName], then has [write] fill the file. Returns
/// where it went (on a phone only the name: Android gives no path), or null on
/// cancel.
///
/// The picker wants the contents up front, but a backup can be hundreds of MB.
/// So a desktop gets an empty file first and [write] fills it in place, while
/// a phone, which hands out no path to write to, gets a finished temporary
/// file streamed into the place the user chose.
Future<String?> saveFileAs({
  required String dialogTitle,
  required String fileName,
  required Future<void> Function(File) write,
  bool? mobile, // tests only
}) async {
  if (!(mobile ?? (Platform.isAndroid || Platform.isIOS))) {
    final uri = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: Uint8List(0),
    );
    if (uri == null) return null;
    final path = uri.toFilePath();
    await write(File(path));
    return path;
  }
  final dir = await (await getTemporaryDirectory()).createTemp('save');
  try {
    final file = File(p.join(dir.path, fileName));
    await write(file);
    final uri = FilePicker.supportsSaveFileFromStream
        ? await FilePicker.saveFileFromStream(
            dialogTitle: dialogTitle,
            fileName: fileName,
            data: file.openRead().map(Uint8List.fromList),
          )
        : await FilePicker.saveFile(
            dialogTitle: dialogTitle,
            fileName: fileName,
            bytes: await file.readAsBytes(),
          );
    return uri == null ? null : fileName;
  } finally {
    await dir.delete(recursive: true);
  }
}
