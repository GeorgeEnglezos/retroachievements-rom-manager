import 'package:material_ui/material_ui.dart';
import '../services/playlist_store.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_checkbox.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';
import '../strings.dart';

/// Played and Want to Play are fully re-derived on every library refresh (see
/// HomeScreen._refreshPlaylists), so a manual add/remove here would just be
/// silently overwritten on the next fetch. Disabled rather than hidden, so the
/// picker still shows a game's membership in them.
bool _isAutoManaged(String playlistId) =>
    playlistId == playedId || playlistId == wantToPlayId;

/// Asks for a new playlist name; null on cancel or empty input.
Future<String?> _promptPlaylistName(BuildContext context) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _NewPlaylistDialog(),
  );
  return (name == null || name.isEmpty) ? null : name;
}

/// Owns its controller so it outlives the close animation, which still
/// renders the TextField after the dialog's future completes.
class _NewPlaylistDialog extends StatefulWidget {
  const _NewPlaylistDialog();

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(PlaylistStrings.newPlaylistTitle),
      content: UiFocusZoom(
        child: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: PlaylistStrings.playlistNameHint,
          ),
        ),
      ),
      actions: [
        UiFocusZoom(
          child: TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(PlaylistStrings.cancel),
          ),
        ),
        UiFocusZoom(
          child: TextButton(
            onPressed: () => Navigator.pop(context, _controller.text.trim()),
            child: const Text(PlaylistStrings.create),
          ),
        ),
      ],
    );
  }
}

/// The "Add to playlist" card: a check row per playlist (Played and Want to
/// Play greyed, "Auto-managed"), "New playlist...", then Done. Works on one
/// game or a selection: a box is ticked when every game in [memberKeys] is in
/// that playlist, and ticking it adds them all (unticking takes them all out).
class PlaylistPicker extends StatefulWidget {
  final PlaylistStore store;
  final List<String> memberKeys;

  /// The game's name under the title, for a single game.
  final String? subject;

  const PlaylistPicker({
    super.key,
    required this.store,
    required this.memberKeys,
    this.subject,
  });

  static Future<void> show(
    BuildContext context,
    PlaylistStore store,
    String memberKey, {
    String? subject,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => PlaylistPicker(
        store: store,
        memberKeys: [memberKey],
        subject: subject,
      ),
    );
  }

  static Future<void> showBulk(
    BuildContext context,
    PlaylistStore store,
    List<String> memberKeys,
  ) {
    return showDialog<void>(
      context: context,
      builder: (_) => PlaylistPicker(store: store, memberKeys: memberKeys),
    );
  }

  @override
  State<PlaylistPicker> createState() => _PlaylistPickerState();
}

class _PlaylistPickerState extends State<PlaylistPicker> {
  List<Playlist> _playlists = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.store.all();
    if (!mounted) return;
    setState(() => _playlists = all);
  }

  bool _holdsAll(Playlist pl) => widget.memberKeys.every(pl.members.contains);

  Future<void> _toggle(Playlist pl, bool on) async {
    for (final key in widget.memberKeys) {
      if (on) {
        await widget.store.addMember(pl.id, key);
      } else {
        await widget.store.removeMember(pl.id, key);
      }
    }
    await _load();
  }

  Future<void> _createNew() async {
    final name = await _promptPlaylistName(context);
    if (name == null) return;
    final pl = await widget.store.create(name);
    for (final key in widget.memberKeys) {
      await widget.store.addMember(pl.id, key);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final n = widget.memberKeys.length;
    return UiDialog(
      title: n == 1
          ? PlaylistStrings.addToPlaylistTitle
          : PlaylistStrings.addRomsToPlaylist(n),
      actions: [
        UiButton(
          label: PlaylistStrings.done,
          onPressed: () => Navigator.pop(context),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.subject != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                widget.subject!,
                style: ui.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          if (_playlists.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(PlaylistStrings.noPlaylistsYet),
            ),
          for (final pl in _playlists)
            PlaylistCheckRow(
              label: pl.name,
              checked: _holdsAll(pl),
              note: _isAutoManaged(pl.id) ? PlaylistStrings.autoManaged : null,
              onChanged: _isAutoManaged(pl.id) ? null : (v) => _toggle(pl, v),
            ),
          UiFocusZoom(
            child: InkWell(
              onTap: _createNew,
              child: SizedBox(
                height: 42,
                child: Row(
                  children: [
                    Icon(Icons.add, size: 16, color: ui.text),
                    const SizedBox(width: 8),
                    Text(
                      PlaylistStrings.newPlaylistEllipsis,
                      style: ui.body.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One playlist line in the picker: the box, the name and, for an
/// auto-managed list, the grey note at the right. A null [onChanged] greys it.
class PlaylistCheckRow extends StatelessWidget {
  final String label;
  final bool checked;
  final String? note;
  final ValueChanged<bool>? onChanged;

  const PlaylistCheckRow({
    super.key,
    required this.label,
    required this.checked,
    this.note,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final enabled = onChanged != null;
    void tap() => onChanged?.call(!checked);
    return Semantics(
      checked: checked,
      enabled: enabled,
      child: UiFocusable(
        onPressed: enabled ? tap : null,
        borderRadius: ui.roundSm,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? tap : null,
          child: Container(
            height: 37,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: ui.hairline)),
            ),
            child: Opacity(
              opacity: enabled ? 1 : 0.5,
              child: Row(
                children: [
                  UiCheckbox(checked: checked),
                  const SizedBox(width: 10),
                  Expanded(child: Text(label, style: ui.body)),
                  if (note != null)
                    Text(
                      note!,
                      style: ui.body.copyWith(fontSize: 13, color: ui.muted),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
