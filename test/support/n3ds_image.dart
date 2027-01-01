import 'dart:typed_data';

/// A small made-up cartridge image: its header, a game marked as encrypted
/// unless [flagged], then [filler]. [shift] doubles the block size that often.
Uint8List n3dsImage({
  bool flagged = true,
  bool readable = true,
  bool savesThere = false,
  int shift = 0,
  List<int>? filler,
}) {
  const le = Endian.little;
  final unit = 0x200 << shift;
  final h = ByteData(unit);
  h.buffer.asUint8List().setAll(0x100, 'NCSD'.codeUnits);
  h.setUint32(0x104, 8, le); // the whole cartridge: 8 blocks
  h.setUint32(0x10C, 0x00040000, le);
  h.setUint32(0x120, 1, le); // the game: blocks 1 to 3
  h.setUint32(0x124, 3, le);
  h.setUint8(0x18D, savesThere ? 2 : 1);
  h.setUint8(0x18E, shift);
  final game = ByteData(3 * unit);
  final bytes = game.buffer.asUint8List();
  bytes.setAll(0x100, 'NCCH'.codeUnits);
  game.setUint8(0x18E, shift);
  game.setUint8(0x18F, flagged ? 0x84 : 0x80);
  game.setUint32(0x1B0, 1, le);
  bytes.setAll(unit, (readable ? 'IVFC' : '....').codeUnits);
  return (BytesBuilder()
        ..add(h.buffer.asUint8List())
        ..add(bytes)
        ..add(filler ?? List.filled(4 * unit, 0xFF)))
      .toBytes();
}
