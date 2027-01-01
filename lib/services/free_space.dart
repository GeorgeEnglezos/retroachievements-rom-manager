import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// The room left on the drive that holds the folder [path], or null when the
/// system doesn't say.
Future<int?> freeSpace(String path) async {
  try {
    return Platform.isWindows ? _windows(path) : await _df(path);
  } catch (_) {
    return null;
  }
}

int? _windows(String path) {
  final ask = DynamicLibrary.open('kernel32.dll').lookupFunction<
      Int32 Function(
          Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>),
      int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>,
          Pointer<Uint64>)>('GetDiskFreeSpaceExW');
  return using((arena) {
    final free = arena<Uint64>();
    final ok =
        ask(path.toNativeUtf16(allocator: arena), free, nullptr, nullptr);
    return ok == 0 ? null : free.value;
  });
}

// Linux, macOS and Android all have df.
Future<int?> _df(String path) async =>
    parseDf((await Process.run('df', ['-Pk', path])).stdout as String);

/// The available bytes in the answer of `df -Pk`.
int? parseDf(String output) {
  final m = RegExp(r'\s\d+\s+\d+\s+(\d+)\s+\d+%').firstMatch(output);
  return m == null ? null : int.parse(m[1]!) * 1024;
}
