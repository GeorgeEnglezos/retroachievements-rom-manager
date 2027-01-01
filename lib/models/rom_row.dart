import 'package:flutter/widgets.dart' show VoidCallback;
import '../services/disc_grouping.dart';
import '../services/play_view.dart' show listingTitle;
import '../services/title_parts.dart' show titleName;
import '../services/storage_treemap.dart' show TreemapItem;
import 'folder_stats.dart' show formatBytes;
import 'rom_result.dart';

/// View-model for one listing row; every renderable field optional so
/// non-ROM screens reuse the same tile. [rom] backs actions that need it.
class RomRow {
  final String title;
  final String? subtitle;
  final String? filePath;
  final RomStatus? status;
  final String? imageIcon;
  final int? sizeBytes;
  final double? sizeFraction;
  final int? earnedAchievements;
  final int? totalAchievements;
  final VoidCallback? onTap;
  final bool showChevron;
  final RomResult? rom;
  // >1 when this row collapses a multi-disc set; drives the disc badge and the
  // grid's group-open behavior.
  final int? discCount;
  // Every file this row represents (all discs of the set). Null for single
  // files. Group-wide delete/exclude act on these instead of just [filePath].
  final List<String>? groupPaths;
  // Small trailing metric (e.g. the least-played score), shown right of the title.
  final String? scoreLabel;

  const RomRow({
    required this.title,
    this.subtitle,
    this.filePath,
    this.status,
    this.imageIcon,
    this.sizeBytes,
    this.sizeFraction,
    this.earnedAchievements,
    this.totalAchievements,
    this.onTap,
    this.showChevron = false,
    this.rom,
    this.discCount,
    this.groupPaths,
    this.scoreLabel,
  });

  /// Every file a delete or exclude on this row must cover: the whole set for
  /// a group row, else the row's own file.
  List<String> get paths => groupPaths ?? [filePath!];

  String? get sizeLabel => sizeBytes == null ? null : formatBytes(sizeBytes!);

  factory RomRow.fromRom(RomResult rom,
          {VoidCallback? onTap, String? scoreLabel}) =>
      RomRow(
        title: listingTitle(rom.gameTitle, rom.fileName),
        subtitle: rom.fileName,
        filePath: rom.filePath,
        status: rom.status,
        imageIcon: rom.thumbArt,
        sizeBytes: rom.fileSize,
        earnedAchievements: rom.earnedAchievements,
        totalAchievements: rom.achievementCount, // RomResult.achievementCount is the total
        onTap: onTap,
        rom: rom,
        scoreLabel: scoreLabel,
      );

  /// One listing entry: a lone file, or a multi-disc set / Switch or 3DS title
  /// collapsed onto its representative, with the whole set's size and paths.
  factory RomRow.fromGroup(DiscGroup g,
      {VoidCallback? onTap, String? scoreLabel}) {
    final rep = g.representative;
    if (!g.isMultiDisc) {
      return RomRow.fromRom(rep, onTap: onTap, scoreLabel: scoreLabel);
    }
    return RomRow(
      title: g.isTitle
          ? titleName([for (final d in g.discs) d.filePath])
          : listingTitle(rep.gameTitle, stripDiscToken(rep.fileName)),
      filePath: rep.filePath,
      status: rep.status,
      imageIcon: rep.imageIcon,
      sizeBytes: g.totalSize,
      earnedAchievements: rep.earnedAchievements,
      totalAchievements: rep.achievementCount,
      rom: rep,
      discCount: g.discs.length,
      groupPaths: [for (final d in g.discs) d.filePath],
      onTap: onTap,
      scoreLabel: scoreLabel,
    );
  }

  /// [title] overrides the item's folder/file name (system rows show the
  /// display name instead); [subtitle] is the grey note beside it.
  factory RomRow.fromTreemap(TreemapItem item,
          {required double fraction,
          required bool isFolder,
          String? title,
          String? subtitle,
          VoidCallback? onTap}) =>
      RomRow(
        title: title ?? item.label,
        subtitle: subtitle ?? item.note,
        filePath: isFolder ? null : item.path,
        groupPaths: item.parts == null
            ? null
            : [for (final part in item.parts!) part.path!],
        sizeBytes: item.bytes,
        sizeFraction: fraction,
        showChevron: true,
        onTap: onTap,
      );
}
