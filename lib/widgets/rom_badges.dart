import 'package:material_ui/material_ui.dart';

import '../strings.dart';

import '../models/rom_result.dart';
import '../models/rom_version.dart';
import '../models/rom_tags.dart';
import '../services/app_mode.dart';
import '../services/hotness.dart';
import '../services/library_folders.dart';
import '../services/play_view.dart';
import '../services/title_parts.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_badge.dart';
import 'ui/ui_focusable.dart';
import 'rom_tag_badge.dart';

/// Badge/chip builders shared by [RomRowTile] and [RomGridItem] so the rules
/// (labels, colors, tooltips, thresholds) cannot drift between the list and
/// grid views. Builders return null when the badge does not apply.
///
/// Each also honours the play-mode listing settings ([playView]), which read as
/// all-on while cleaning, so the two views stay in step there too.

Widget romBadge(String text, Color color, {String? tooltip, IconData? icon}) {
  final chip = UiBadge(label: text, color: color, icon: icon);
  return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
}

/// "Not connected": the library folder the file is in can't be reached.
Widget? offlineBadge(RomResult rom, UiTokens ui) => !isOffline(rom.filePath)
    ? null
    : romBadge(
        LibraryStrings.notConnected,
        ui.warning,
        tooltip: LibraryStrings.notConnectedTooltip,
        icon: Icons.link_off,
      );

/// "DUP": another copy of this game exists in the folder. Never shown in play
/// mode, which hides every action that could resolve a duplicate anyway.
Widget? dupBadge(RomResult rom, UiTokens ui) =>
    rom.duplicateGroupId == null || gamingMode
    ? null
    : romBadge(
        GameStrings.dupBadge,
        ui.text,
        tooltip: GameStrings.dupTooltip,
        icon: Icons.content_copy,
      );

/// "HOT": the game's RA set has a large active player base.
Widget? hotBadge(RomResult rom) => !isHotGame(rom) || !playView.hot
    ? null
    : romBadge(
        GameStrings.hotBadge,
        Colors.deepOrange,
        tooltip: GameStrings.hotTooltip(rom.numPlayersCasual),
        icon: Icons.local_fire_department,
      );

/// "NO ACH": the game has no achievements: either its hash matched nothing on
/// RA, or the whole console isn't on RA (localOnly).
Widget? noAchBadge(RomResult rom) {
  if (!playView.noAchievements) return null;
  final tooltip = switch (rom.status) {
    RomStatus.unsupported => GameStrings.noAchGameTooltip,
    RomStatus.localOnly => GameStrings.noAchConsoleTooltip,
    _ => null,
  };
  return tooltip == null
      ? null
      : romBadge(GameStrings.noAchBadge, kDangerColor, tooltip: tooltip);
}

/// "N ACH": the game's achievement count.
Widget? achBadge(RomResult rom, UiTokens ui) =>
    rom.achievementCount == null || !playView.achievementCount
    ? null
    : UiBadge(
        label: GameStrings.achBadge(rom.achievementCount!),
        color: ui.accentGames,
      );

/// Disc icon + N: this listing collapses N discs of a multi-disc game. For a
/// Switch or 3DS title the N files are its base, updates and DLC, not discs, so it
/// reads as a plain file count instead. [path] is the collapsed row's
/// representative file.
Widget? discBadge(int? count, UiTokens ui, {String? path}) {
  if (count == null || count < 2) return null;
  if (path != null && isTitlePart(path)) {
    return romBadge(
      GameStrings.switchFilesBadge(count),
      ui.accent,
      tooltip: GameStrings.switchFilesTooltip(count),
    );
  }
  return romBadge(
    GameStrings.discsBadge(count),
    ui.accent,
    tooltip: GameStrings.discsTooltip(count),
    icon: Icons.album,
  );
}

/// Filename-derived tag chips (region, HACK, ENG, …).
List<Widget> tagBadges(String fileName) => playView.fileTags
    ? [for (final tag in romTags(fileName)) RomTagBadge(tag: tag)]
    : const [];

/// A phone row's tag chips: the first two, then "+N" for the rest. Languages
/// come last, so a disc in six of them reads "EUR +5".
List<Widget> phoneTagBadges(String fileName, UiTokens ui) {
  if (!playView.fileTags) return const [];
  final tags = romTags(fileName);
  final main = tags.where((t) => t.kind != RomTagKind.language).toList();
  final shown = (main.isEmpty ? tags : main).take(2).toList();
  final rest = tags.length - shown.length;
  return [
    for (final tag in shown) RomTagBadge(tag: tag),
    if (rest > 0) UiBadge(label: GameStrings.moreTags(rest), color: ui.accent),
  ];
}

/// The tag a phone cover wears: the first one, unless it is a language or the
/// region most files have anyway (USA).
RomTag? coverTag(String fileName) {
  final first = playView.fileTags ? romTags(fileName).firstOrNull : null;
  return first == null ||
          first.label == RomTagStrings.usa ||
          first.kind == RomTagKind.language
      ? null
      : first;
}

/// The fetch status line under a ROM, or null where there is none to report:
/// the error message for errors, the plain status label otherwise. A matched
/// game only has one when RA doesn't accept this version of the file.
String? romStatusText(RomResult rom) => switch (rom.status) {
  RomStatus.supported => rom.wrongVersion ? romVersionLabel(rom.version) : null,
  RomStatus.localOnly => null,
  RomStatus.error => rom.errorMessage ?? statusLabel(rom.status),
  final s => statusLabel(s),
};

/// The "..." game menu button on a row or a grid tile. [onOpen] gets the spot
/// under the button to drop the menu at. [filled] is the tile's dark square
/// over the art; a row has a plain one.
class RomMoreButton extends StatelessWidget {
  final void Function(Offset globalPosition) onOpen;
  final bool filled;

  const RomMoreButton({super.key, required this.onOpen, this.filled = false});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    void open() {
      final box = context.findRenderObject() as RenderBox?;
      if (box == null) return;
      onOpen(box.localToGlobal(box.size.bottomLeft(Offset.zero)));
    }

    // A row's button on a phone is a thumb target.
    final thumb = !filled && !context.hasSideMenuLayout;
    final width = filled
        ? 26.0
        : thumb
        ? 36.0
        : 28.0;
    return Tooltip(
      message: FolderStrings.gameActions,
      child: UiFocusable(
        onPressed: open,
        borderRadius: ui.roundSm,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          onTap: open,
          child: Container(
            width: width,
            height: thumb ? 44 : width,
            decoration: BoxDecoration(
              color: filled ? ui.primary : null,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Icon(Icons.more_horiz,
                size: thumb ? 18 : 16, color: filled ? ui.onPrimary : ui.muted),
          ),
        ),
      ),
    );
  }
}

/// The line under a game whose file RA doesn't accept: a triangle and why.
class VersionWarning extends StatelessWidget {
  final RomResult rom;
  /// A grid tile's shorter, smaller line.
  final bool short;

  /// Overrides the warning colour (a favorite row's favoriteInk).
  final Color? color;

  const VersionWarning({
    super.key,
    required this.rom,
    this.short = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final fontSize = short ? 12.0 : 13.0;
    final ink = color ?? ui.warning;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.warning_amber_rounded, size: fontSize + 2, color: ink),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            romVersionLabel(rom.version, short: short) ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.body.copyWith(
              fontSize: fontSize,
              height: (fontSize + 4) / fontSize,
              color: ink,
            ),
          ),
        ),
      ],
    );
  }
}
