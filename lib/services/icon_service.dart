import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'log_service.dart';

/// RA thumbnail PNG -> persistent `.ico` (a .lnk IconLocation can't use PNG),
/// keyed by game id under app-support.
class IconService {
  IconService._();

  /// Pure PNG-bytes → ICO-bytes: decode, resize to 256px square, encode ICO.
  /// Returns null if the PNG can't be decoded. Kept separate (no IO) so the
  /// conversion logic is testable without platform channels.
  static List<int>? squareIcon(List<int> pngBytes, {required bool ico}) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(Uint8List.fromList(pngBytes));
    } catch (_) {
      // decodeImage throws (not just returns null) on malformed input.
      return null;
    }
    if (decoded == null) return null;
    // Single 256px square, plenty for a desktop icon. One size;
    // add smaller embedded sizes only if it looks rough when shrunk.
    // Clear bars fill up a picture that isn't square.
    final square = img.copyResize(
      decoded.convert(numChannels: 4),
      width: 256,
      height: 256,
      maintainAspect: true,
      backgroundColor: img.ColorRgba8(0, 0, 0, 0),
      interpolation: img.Interpolation.average,
    );
    return ico ? img.encodeIco(square) : img.encodePng(square);
  }

  /// Returns the written icon, an `.ico` for Windows or else a PNG, or null on any failure (decode, encode,
  /// or IO). Never throws; callers fall back to the emulator exe icon.
  /// [key] names the written file.
  static Future<File?> writeIcon(File png,
      {required String key, required bool ico}) async {
    try {
      final bytes = squareIcon(await png.readAsBytes(), ico: ico);
      if (bytes == null) {
        LogService.error('IconService/writeIcon', 'Decode failed: ${png.path}');
        return null;
      }
      final dir = await getApplicationSupportDirectory();
      final iconsDir = Directory(p.join(dir.path, 'icons'));
      await iconsDir.create(recursive: true);
      final out = File(p.join(iconsDir.path, '$key.${ico ? 'ico' : 'png'}'));
      await out.writeAsBytes(bytes);
      return out;
    } catch (e) {
      LogService.error('IconService/writeIcon', 'Failed for ${png.path}', err: e);
      return null;
    }
  }
}
