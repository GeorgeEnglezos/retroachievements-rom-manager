import 'package:flutter/material.dart';
import '../theme/ui_tokens.dart';
import 'confirm_recycle_dialog.dart' show deleteActionLabel;
import 'ui/ui_focusable.dart';
import 'ui/ui_progress_bar.dart';
import '../strings.dart';

/// The floating selection bar, as drawn: "N selected", then Add to favorites,
/// Add to playlist, Exclude from scans and the red Move to Recycle Bin, "Esc
/// clears" and an X. While a delete runs it shows the progress instead. Null
/// action callbacks hide their button.
class BulkActionBar extends StatelessWidget {
  final int selectedCount;
  final bool deleting;
  final int deleteDone;
  final int deleteTotal;
  final VoidCallback? onFavorites;
  final VoidCallback? onPlaylist;
  final VoidCallback onDelete;
  final VoidCallback? onExclude;
  final VoidCallback onClose;

  const BulkActionBar({
    super.key,
    required this.selectedCount,
    required this.deleting,
    required this.deleteDone,
    required this.deleteTotal,
    this.onFavorites,
    this.onPlaylist,
    required this.onDelete,
    this.onExclude,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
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

  Widget _deletingRow(UiTokens ui) => Row(
    children: [
      Text(
        FolderStrings.deletingProgress(deleteDone, deleteTotal),
        style: ui.body.copyWith(fontWeight: FontWeight.w600),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: UiProgressBar(
          value: deleteTotal == 0 ? 0 : deleteDone / deleteTotal,
          segments: 20,
        ),
      ),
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
              _BarButton(
                label: deleteActionLabel,
                onTap: onDelete,
                danger: true,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(width: 10),
      Text(
        FolderStrings.escClears,
        style: ui.body.copyWith(fontSize: 13, color: ui.muted),
      ),
      const SizedBox(width: 6),
      UiFocusZoom(
        child: IconButton(
          icon: Icon(Icons.close, size: 16, color: ui.text),
          // The only bare icon on the bar; the rest carry visible text.
          tooltip: FolderStrings.clearSelection,
          visualDensity: VisualDensity.compact,
          onPressed: onClose,
        ),
      ),
    ],
  );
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
