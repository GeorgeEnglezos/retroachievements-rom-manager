import 'package:material_ui/material_ui.dart';
import '../theme/ui_tokens.dart';
import 'confirm_recycle_dialog.dart' show deleteActionLabel;
import 'filter_panel.dart' show kPhoneOneRowToolbar;
import 'phone_header.dart';
import 'rom_badges.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_progress_bar.dart';
import '../strings.dart';

/// The floating selection bar, as drawn: "N selected", then Add to favorites,
/// Add to playlist, Exclude from scans and the red Move to Recycle Bin, "Esc
/// clears" and an X. While a delete runs it shows the progress instead. Null
/// action callbacks hide their button.
///
/// On a phone it is a plain band over the list: the count, the "..." menu of a
/// lone selected game ([onMore]) and the X, over one icon and label per action.
class BulkActionBar extends StatelessWidget {
  final int selectedCount;
  final bool deleting;
  final int deleteDone;
  final int deleteTotal;
  final VoidCallback? onFavorites;
  final VoidCallback? onPlaylist;
  final VoidCallback? onDelete;
  final VoidCallback? onExclude;
  final VoidCallback onClose;

  /// Opens the one selected game's own menu; null when several are selected.
  final void Function(Offset globalPosition)? onMore;

  const BulkActionBar({
    super.key,
    required this.selectedCount,
    required this.deleting,
    required this.deleteDone,
    required this.deleteTotal,
    this.onFavorites,
    this.onPlaylist,
    this.onDelete,
    this.onExclude,
    required this.onClose,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (!context.hasSideMenuLayout) return _phone(ui);
    return Container(
      key: const ValueKey('bulk-bar'),
      height: 48,
      padding: const EdgeInsets.fromLTRB(18, 0, 8, 0),
      // The raised grey bar with light buttons on it, as drawn.
      decoration: BoxDecoration(
        color: ui.surfaceAlt,
        borderRadius: ui.roundLg,
        border: Border.all(color: ui.hairline, width: ui.borderWidth),
      ),
      child: deleting ? _deletingRow(ui) : _actionsRow(ui),
    );
  }

  Widget _phone(UiTokens ui) {
    final count = Text(
      FolderStrings.selectedCount(selectedCount),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: ui.body.copyWith(fontWeight: FontWeight.w600),
    );
    final buttons = [
      if (onFavorites != null)
        _PhoneAction(
          icon: Icons.favorite_border,
          label: FolderStrings.favoritesShort,
          name: FolderStrings.favoritesAction,
          onTap: onFavorites!,
        ),
      if (onPlaylist != null)
        _PhoneAction(
          icon: Icons.playlist_add,
          label: FolderStrings.playlistShort,
          name: FolderStrings.playlistAction,
          onTap: onPlaylist!,
        ),
      if (onExclude != null)
        _PhoneAction(
          icon: Icons.block,
          label: FolderStrings.excludeShort,
          name: FolderStrings.excludeAction,
          onTap: onExclude!,
        ),
      if (onDelete != null)
        _PhoneAction(
          icon: Icons.delete_outline,
          label: FolderStrings.deleteShort,
          name: deleteActionLabel,
          onTap: onDelete!,
          color: ui.danger,
        ),
    ];
    final corner = [
      if (onMore != null) RomMoreButton(onOpen: onMore!),
      PhoneIconButton(
        icon: Icons.close,
        size: 20,
        tooltip: FolderStrings.clearSelection,
        onPressed: onClose,
      ),
    ];
    return Container(
      key: const ValueKey('bulk-bar'),
      padding: const EdgeInsets.only(left: 16, right: 4),
      decoration: BoxDecoration(
        color: ui.surfaceAlt,
        border: Border(bottom: BorderSide(color: ui.hairline)),
      ),
      child: deleting
          ? SizedBox(
              height: 52,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      FolderStrings.deletingProgress(deleteDone, deleteTotal),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _deleteBar),
                  const SizedBox(width: 12),
                ],
              ),
            )
          : LayoutBuilder(
              builder: (context, box) => box.maxWidth >= kPhoneOneRowToolbar
                  ? Row(
                      children: [
                        Expanded(child: count),
                        for (final b in buttons) SizedBox(width: 92, child: b),
                        ...corner,
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(children: [Expanded(child: count), ...corner]),
                        Row(
                          children: [
                            for (final b in buttons) Expanded(child: b),
                            const SizedBox(width: 12),
                          ],
                        ),
                      ],
                    ),
            ),
    );
  }

  Widget get _deleteBar => UiProgressBar(
    value: deleteTotal == 0 ? 0 : deleteDone / deleteTotal,
    segments: 20,
  );

  Widget _deletingRow(UiTokens ui) => Row(
    children: [
      Text(
        FolderStrings.deletingProgress(deleteDone, deleteTotal),
        style: ui.body.copyWith(fontWeight: FontWeight.w600),
      ),
      const SizedBox(width: 12),
      Expanded(child: _deleteBar),
      const SizedBox(width: 10),
    ],
  );

  Widget _actionsRow(UiTokens ui) => Row(
    children: [
      Text(
        FolderStrings.selectedCount(selectedCount),
        style: ui.body.copyWith(fontWeight: FontWeight.w600),
      ),
      const SizedBox(width: 10),
      // Scrolls sideways where a narrow window can't fit every button.
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (onFavorites != null)
                _BarButton(
                  label: FolderStrings.favoritesAction,
                  onTap: onFavorites!,
                ),
              if (onPlaylist != null)
                _BarButton(
                  label: FolderStrings.playlistAction,
                  onTap: onPlaylist!,
                ),
              if (onExclude != null)
                _BarButton(
                  label: FolderStrings.excludeAction,
                  onTap: onExclude!,
                ),
              if (onDelete != null)
                Tooltip(
                  message: CommonStrings.withHint(
                    deleteActionLabel,
                    FolderStrings.deleteKey,
                  ),
                  child: _BarButton(
                    label: deleteActionLabel,
                    onTap: onDelete!,
                    danger: true,
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(width: 10),
      UiFocusZoom(
        child: IconButton(
          icon: Icon(Icons.close, size: 16, color: ui.text),
          // The only bare icon on the bar; the rest carry visible text.
          tooltip: FolderStrings.clearSelectionTooltip,
          visualDensity: VisualDensity.compact,
          onPressed: onClose,
        ),
      ),
    ],
  );
}

/// A phone bar action: the icon over a one-word [label]; screen readers get
/// the full [name].
class _PhoneAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String name;
  final VoidCallback onTap;
  final Color? color;

  const _PhoneAction({
    required this.icon,
    required this.label,
    required this.name,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final ink = color ?? ui.text;
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: UiFocusZoom(
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: ink),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(
                    fontSize: 12,
                    height: 16 / 12,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A 32px light bar button on the bar's raised fill. [danger] is the red one, outlined.
class _BarButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool danger;

  const _BarButton({
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: UiFocusable(
        onPressed: onTap,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 32,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: ui.surface,
              borderRadius: ui.roundMd,
              border: danger ? Border.all(color: ui.danger, width: 1.5) : null,
            ),
            child: Text(
              label,
              style: ui.body.copyWith(color: danger ? ui.danger : ui.text),
            ),
          ),
        ),
      ),
    );
  }
}
