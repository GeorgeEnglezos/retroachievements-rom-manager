/// One weighted entry in the Storage drill-down. [path] is the on-disk location
/// the entry represents, used to drill down a level; null for synthetic items.
/// [isFile] is set while walking, so the UI never stats the path itself.
/// [parts] are the files of a game that has more than one (discs, updates,
/// DLC), and [note] is the grey text beside the name.
class TreemapItem {
  final String label;
  final int bytes;
  final String? path;
  final bool isFile;
  final List<TreemapItem>? parts;
  final String? note;
  const TreemapItem(this.label, this.bytes, 
      {this.path, this.isFile = false, this.parts, this.note});
}
