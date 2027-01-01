import 'dart:convert';
import 'dart:typed_data';

/// Made-up Switch files, only as real as their tables.

Uint8List _table(Map<String, List<int>> files, bool cartridge) {
  final size = cartridge ? 0x40 : 0x18;
  final names = BytesBuilder(), entries = ByteData(files.length * size);
  var at = 0, i = 0;
  for (final MapEntry(key: name, value: bytes) in files.entries) {
    entries
      ..setUint64(i, at, Endian.little)
      ..setUint64(i + 8, bytes.length, Endian.little)
      ..setUint32(i + 16, names.length, Endian.little);
    names
      ..add(utf8.encode(name))
      ..addByte(0);
    at += bytes.length;
    i += size;
  }
  final head = ByteData(16)
    ..setUint32(4, files.length, Endian.little)
    ..setUint32(8, names.length, Endian.little);
  return Uint8List.fromList([
    ...(cartridge ? 'HFS0' : 'PFS0').codeUnits,
    ...head.buffer.asUint8List(4),
    ...entries.buffer.asUint8List(),
    ...names.takeBytes(),
    for (final f in files.values) ...f,
  ]);
}

Uint8List nsp(Map<String, List<int>> files) => _table(files, false);

/// A 1 GB cartridge, which [filler] follows. [after] stands at the end of the
/// game's own section, as some tools leave it.
Uint8List xci(Map<String, List<int>> files,
    {List<int> filler = const [], List<int> after = const []}) {
  final root = _table({
    'update': List.filled(0x200, 7),
    'normal': List.filled(0x200, 8),
    'secure': [..._table(files, true), ...after],
  }, true);
  final h = ByteData(0x400);
  h.buffer.asUint8List()
    ..fillRange(0, 0x100, 0x55) // the signature
    ..setAll(0x100, 'HEAD'.codeUnits);
  h
    ..setUint8(0x10D, 0xFA)
    ..setUint64(0x130, 0x400, Endian.little)
    ..setUint64(0x138, 16 + 3 * 0x40 + 21, Endian.little);
  return Uint8List.fromList([...h.buffer.asUint8List(), ...root, ...filler]);
}

/// The files of one title. Different [seed]s make different ones.
Map<String, List<int>> title(int seed, {String? id, int size = 3000}) {
  final name = seed.toRadixString(16).padLeft(32, '0');
  return {
    '$name.nca': List.generate(size, (i) => (i * 31 + seed) & 0xFF),
    '$name.cnmt.nca': List.filled(300, seed & 0xFF),
    'notes.xml': utf8.encode('<about>$seed</about>'),
    if (id != null) '${id.toLowerCase()}${'0' * 16}.tik': List.filled(70, seed & 0xFF),
    if (id != null) '${id.toLowerCase()}${'0' * 16}.cert': List.filled(70, 1),
  };
}
