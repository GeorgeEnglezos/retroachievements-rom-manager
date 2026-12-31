import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/shortcut_art.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';

/// The pictures a shortcut's icon can come from, dragged into the order to try
/// them in.
class ShortcutArtList extends StatelessWidget {
  const ShortcutArtList({super.key});

  static const _looks = {
    ShortcutArt.retroAchievements: (Icons.emoji_events_outlined, SettingsStrings.iconRetroAchievements),
    ShortcutArt.media: (Icons.album_outlined, SettingsStrings.iconMedia),
    ShortcutArt.cover: (Icons.image_outlined, SettingsStrings.iconCover),
    ShortcutArt.screenshot: (Icons.sports_esports_outlined, SettingsStrings.iconScreenshot),
    ShortcutArt.logo: (Icons.title, SettingsStrings.iconLogo),
    ShortcutArt.fanArt: (Icons.brush_outlined, SettingsStrings.iconFanArt),
  };

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          SettingsStrings.shortcutIconsHelp,
          style: ui.body.copyWith(fontSize: 13, color: ui.muted),
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<List<ShortcutArt>>(
          valueListenable: shortcutArtListenable,
          builder: (context, order, _) => ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: shortcutArtListenable.move,
            proxyDecorator: (child, _, _) =>
                Material(color: Colors.transparent, child: child),
            children: [
              for (final (i, art) in order.indexed)
                _Row(
                  key: ValueKey(art),
                  index: i,
                  last: i == order.length - 1,
                  icon: _looks[art]!.$1,
                  label: _looks[art]!.$2,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  final int index;
  final bool last;
  final IconData icon;
  final String label;

  const _Row({
    super.key,
    required this.index,
    required this.last,
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final handle = Tooltip(
      message: SettingsStrings.dragToReorder,
      child: CallbackShortcuts(
        bindings: {
          if (index > 0)
            const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
                shortcutArtListenable.move(index, index - 1),
          if (!last)
            const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
                shortcutArtListenable.move(index, index + 1),
        },
        child: Focus(
          child: Builder(
            builder: (context) => SizedBox.square(
              dimension: context.controlHeight,
              child: Icon(
                Icons.drag_handle,
                size: 20,
                color: Focus.of(context).hasFocus ? ui.accent : ui.muted,
              ),
            ),
          ),
        ),
      ),
    );
    final row = Container(
      margin: EdgeInsets.only(bottom: last ? 0 : 6),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: ui.surface,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(
              (index + 1).toString(),
              style: ui.body.copyWith(fontSize: 13, color: ui.muted),
            ),
          ),
          Icon(icon, size: 18, color: ui.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: ui.body.copyWith(fontSize: 14))),
          // On a phone only the handle drags, so the page still scrolls.
          context.hasSideMenuLayout
              ? handle
              : ReorderableDragStartListener(index: index, child: handle),
        ],
      ),
    );
    return context.hasSideMenuLayout
        ? ReorderableDragStartListener(
            index: index,
            child: MouseRegion(cursor: SystemMouseCursors.grab, child: row),
          )
        : row;
  }
}
