import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../services/cull_deck_builder.dart';
import '../services/cull_store.dart';
import '../services/file_actions.dart';
import '../services/playlist_store.dart';
import '../theme/ui_tokens.dart';
import '../widgets/cull_card.dart';
import '../widgets/page_back_crumb.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../widgets/side_menu_frame.dart';
import '../widgets/ui/ui_button.dart';
import '../widgets/ui/ui_dialog.dart';
import '../widgets/ui/ui_focusable.dart';
import '../widgets/ui/ui_progress_bar.dart';
import '../strings.dart';

/// The swiping view for one console: one card at a time, the next peeking
/// behind. Swipe/arrow left = trash, right = keep; favorite counts as keep.
class CullDeck extends StatefulWidget {
  final String consoleName;

  /// Every card for the console, decided ones included (see buildCullDeck).
  final List<CullCardData> allCards;

  /// Member keys already decided when the deck opened.
  final Set<String> decided;

  /// Next console with games still to decide, when the picker knows of one.
  /// Null hides the jump and means this was the last one.
  final String? nextConsoleName;

  /// Opens that next console's deck. The deck pops itself first, so the picker
  /// stays the only route underneath.
  final VoidCallback? onNextConsole;

  const CullDeck({
    super.key,
    required this.consoleName,
    required this.allCards,
    required this.decided,
    this.nextConsoleName,
    this.onNextConsole,
  });

  @override
  State<CullDeck> createState() => _CullDeckState();
}

class _CullDeckState extends State<CullDeck> {
  final CullStore _store = CullStore();
  // The deck's own copy of the console's cards: a ROM deleted mid-run is
  // removed from here so the header total and "start over" both forget it
  // instead of resurrecting a card for a file that no longer exists.
  late final List<CullCardData> _cards = [...widget.allCards];
  late final List<CullCardData> _pending = [
    for (final c in _cards)
      if (!widget.decided.contains(c.memberKey)) c
  ];
  // Cards decided in this deck, newest last, each with the in-flight store
  // write that will report the playlist keys the verdict actually added.
  // Per-deck and session-only, so undo can never reach a verdict made in
  // another console's run; the added keys keep it from taking back a
  // Trash/Favorites membership that predates the swipe.
  final List<(CullCardData, CullVerdict, Future<Set<String>>)> _history = [];

  // The first trash explains the Trash playlist in a banner over the deck for
  // a few seconds.
  bool _showTrashHint = false;
  Timer? _hintTimer;

  bool get _canUndo => _history.isNotEmpty;
  int get _total => _cards.length;
  int get _done => _total - _pending.length;

  @override
  void dispose() {
    _hintTimer?.cancel();
    super.dispose();
  }

  Future<void> _decide(CullVerdict verdict) async {
    if (_pending.isEmpty) return;
    final card = _pending.removeAt(0);
    // The entry goes in as the card leaves, so undo lights up with the swipe.
    // It holds the write itself rather than its result: undo awaits it, which
    // both gets the keys this verdict added and keeps the two writes in order
    // if the button is hit before the store has finished.
    final decided =
        _store.decide(card.memberKey, verdict, trashKeys: card.memberKeys);
    setState(() => _history.add((card, verdict, decided)));
    await decided;
    if (verdict == CullVerdict.trash &&
        await _store.takeTrashHint() &&
        mounted) {
      setState(() => _showTrashHint = true);
      _hintTimer?.cancel();
      _hintTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _showTrashHint = false);
      });
    }
  }

  // A ROM deleted from within the detail dialog: drop that card from the deck
  // without recording a verdict, so it never touches the decided set or the
  // undo history. Keyed rather than positional because the dialog fires once
  // per disc and stays open for the rest, so repeat calls for a card that has
  // already gone must not eat the next, never-shown card.
  void _drop(String memberKey) {
    if (!_pending.any((c) => c.memberKey == memberKey)) return;
    setState(() {
      _pending.removeWhere((c) => c.memberKey == memberKey);
      _cards.removeWhere((c) => c.memberKey == memberKey);
    });
  }

  Future<void> _undo() async {
    if (_history.isEmpty) return;
    final (card, verdict, decided) = _history.removeLast();
    setState(() => _pending.insert(0, card));
    await _store.undecide(card.memberKey, verdict, addedKeys: await decided);
  }

  Future<void> _startOver() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => UiDialog(
        title: CullStrings.startOverTitle,
        actions: [
          UiButton(
            label: PlaylistStrings.cancel,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(context, false),
          ),
          UiButton(
            label: CullStrings.startOver,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
        child: Text(CullStrings.startOverConfirm(widget.consoleName)),
      ),
    );
    if (ok != true) return;
    await _store.resetConsole([for (final c in _cards) c.memberKey]);
    if (!mounted) return;
    setState(() {
      _history.clear();
      _pending
        ..clear()
        ..addAll(_cards);
    });
  }

  Future<void> _openUrl(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await FileActions.openUrl(url)) {
      messenger.showSnackBar(
          const SnackBar(content: Text(CullStrings.browserOpenFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final wide = context.hasSideMenuLayout;
    final body = Stack(
      children: [
        Positioned.fill(
          child: _pending.isEmpty ? _empty(ui) : _deck(ui, wide: wide),
        ),
        if (_showTrashHint)
          const Positioned(
            top: 16,
            left: 0,
            right: 0,
            child: Center(child: _TrashHint()),
          ),
      ],
    );
    if (!wide) {
      final sideways = context.isLandscapePhone;
      final bar = UiProgressBar.count(
        earned: _done,
        total: _total,
        color: ui.primary,
      );
      final count = _DecidedCount(done: _done, total: _total);
      return Scaffold(
        backgroundColor: ui.background,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PhoneHeader(
              title: widget.consoleName,
              eyebrow: ShellStrings.navCull,
              onBack: () => Navigator.of(context).maybePop(),
              actions: [
                // On its side the progress shares the header's line, so the
                // card keeps the height.
                if (sideways) ...[
                  SizedBox(width: 160, child: bar),
                  const SizedBox(width: 6),
                  count,
                  const SizedBox(width: 12),
                ],
                UiButton(
                  label: CullStrings.startOver,
                  tooltip: CullStrings.startOverTooltip,
                  icon: Icons.refresh,
                  variant: UiButtonVariant.secondary,
                  onPressed: _startOver,
                ),
              ],
            ),
            if (sideways)
              const SizedBox(height: 10)
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(child: bar),
                    const SizedBox(width: 10),
                    count,
                  ],
                ),
              ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: ui.background,
      body: SideMenuFrame(
        active: 3,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: widget.consoleName,
              leading: const PageBackCrumb(crumb: CullStrings.crumbCull),
              titleTrailing: _DeckProgress(done: _done, total: _total),
              actions: [
                UiButton(
                  label: CullStrings.startOver,
                  tooltip: CullStrings.startOverTooltip,
                  icon: Icons.refresh,
                  variant: UiButtonVariant.secondary,
                  onPressed: _startOver,
                ),
              ],
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  // Finishing a console offers the next one as the main action; starting this
  // one over stays available underneath (and in the header).
  Widget _empty(UiTokens ui) {
    final next = widget.nextConsoleName;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(CullStrings.allGamesDecided(widget.consoleName),
              style: ui.body.copyWith(fontSize: 18, fontWeight: FontWeight.w600)),
          if (next == null) ...[
            const SizedBox(height: 4),
            Text(CullStrings.everyConsoleDone,
                style: ui.body.copyWith(color: ui.muted)),
          ],
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (next != null)
                UiButton(
                  icon: Icons.skip_next,
                  label: CullStrings.nextConsole(next),
                  onPressed: widget.onNextConsole,
                ),
              // Undo lives with the verdict buttons, which are gone once the
              // deck empties, so the finished screen keeps its own way back to
              // the last card.
              UiButton(
                icon: Icons.undo,
                label: CullStrings.undoLastCard,
                variant: UiButtonVariant.secondary,
                onPressed: _canUndo ? _undo : null,
              ),
              UiButton(
                icon: Icons.refresh,
                label: CullStrings.startOver,
                tooltip: CullStrings.startOverTooltip,
                variant: UiButtonVariant.secondary,
                onPressed: _startOver,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _deck(UiTokens ui, {required bool wide}) {
    final top = _pending.first;
    final next = _pending.length > 1 ? _pending[1] : null;
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        // The next card peeks out under this one.
        if (next != null)
          Transform.translate(
            offset: const Offset(0, 16),
            child: Transform.scale(
              scale: 0.95,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.5,
                  child: CullCard(card: next, onSearch: () {}),
                ),
              ),
            ),
          ),
        Dismissible(
          key: ValueKey(top.memberKey),
          // Left-to-right reveal: keep (green).
          background:
              _reveal(ui, Icons.check, ui.supported, Alignment.centerLeft),
          // Right-to-left reveal: trash (red).
          secondaryBackground:
              _reveal(ui, Icons.delete, ui.danger, Alignment.centerRight),
          onDismissed: (dir) => _decide(dir == DismissDirection.startToEnd
              ? CullVerdict.keep
              : CullVerdict.trash),
          child: CullCard(
            card: top,
            onSearch: () =>
                _openUrl(FileActions.googleSearchUrl(top.rom.filePath)),
            onDeleted: () => _drop(top.memberKey),
          ),
        ),
      ],
    );
    final Widget main;
    if (wide) {
      // The card as drawn (board Y-10): up to 960 wide and at most 560 tall,
      // the verdict row 48 under it, the pair centred in the window. The
      // swipe hints sit in 125px columns hugging the card's sides.
      main = Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 125,
                child: _SwipeHint(
                  icon: Icons.chevron_left,
                  label: CullStrings.swipeLeftToTrash,
                  danger: true,
                ),
              ),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Takes what the buttons leave, up to 560.
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 560),
                          child: stack,
                        ),
                      ),
                      const SizedBox(height: 48),
                      _buttons(ui, top),
                    ],
                  ),
                ),
              ),
              const SizedBox(
                width: 125,
                child: _SwipeHint(
                  icon: Icons.chevron_right,
                  label: CullStrings.swipeRightToKeep,
                ),
              ),
            ],
          ),
        ),
      );
    } else if (context.isLandscapePhone) {
      // On its side the height goes to the card, the verdicts beside it.
      main = Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: stack),
            const SizedBox(width: 16),
            SizedBox(width: 168, child: _phoneButtons(ui, top, columns: 2)),
          ],
        ),
      );
    } else {
      main = Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: stack,
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _SwipeHintRow(),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: _phoneButtons(ui, top),
            ),
          ),
        ],
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _decide(CullVerdict.trash),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _decide(CullVerdict.keep),
      },
      child: Focus(autofocus: true, child: main),
    );
  }

  Widget _reveal(UiTokens ui, IconData icon, Color color, Alignment align) =>
      Container(
        decoration: BoxDecoration(color: color, borderRadius: ui.roundLg),
        alignment: align,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Icon(icon, color: kOnScrim, size: 36),
      );

  // Mouse path for the two swipe verdicts, with favorite (which also counts as
  // a keep) between them and undo at the left.
  Widget _buttons(UiTokens ui, CullCardData top) => Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          CullVerdictButton(
            label: CullStrings.undoAction,
            icon: Icons.undo,
            width: 150,
            onPressed: _canUndo ? _undo : null,
          ),
          CullVerdictButton(
            label: CullStrings.trashAction,
            icon: Icons.delete_outline,
            keyHint: CullStrings.keyLeft,
            kind: CullVerdictKind.danger,
            width: 200,
            onPressed: () => _decide(CullVerdict.trash),
          ),
          CullVerdictButton(
            label: CullStrings.favoriteAction,
            icon: PlaylistStore().isFavorite(top.memberKey)
                ? Icons.favorite
                : Icons.favorite_border,
            iconColor:
                PlaylistStore().isFavorite(top.memberKey) ? ui.favoriteFill : null,
            width: 150,
            onPressed: () => _decide(CullVerdict.favorite),
          ),
          CullVerdictButton(
            label: CullStrings.keepAction,
            icon: Icons.check,
            keyHint: CullStrings.keyRight,
            kind: CullVerdictKind.primary,
            width: 200,
            onPressed: () => _decide(CullVerdict.keep),
          ),
        ],
      );

  // The same four verdicts as equal thumb-sized buttons.
  Widget _phoneButtons(UiTokens ui, CullCardData top, {int columns = 4}) {
    final favorite = PlaylistStore().isFavorite(top.memberKey);
    final buttons = [
      CullVerdictButton(
        label: CullStrings.undoAction,
        icon: Icons.undo,
        stacked: true,
        onPressed: _canUndo ? _undo : null,
      ),
      CullVerdictButton(
        label: CullStrings.trashAction,
        icon: Icons.delete_outline,
        kind: CullVerdictKind.danger,
        stacked: true,
        onPressed: () => _decide(CullVerdict.trash),
      ),
      CullVerdictButton(
        label: CullStrings.favoriteAction,
        icon: favorite ? Icons.favorite : Icons.favorite_border,
        iconColor: favorite ? ui.favoriteFill : null,
        stacked: true,
        onPressed: () => _decide(CullVerdict.favorite),
      ),
      CullVerdictButton(
        label: CullStrings.keepAction,
        icon: Icons.check,
        kind: CullVerdictKind.primary,
        stacked: true,
        onPressed: () => _decide(CullVerdict.keep),
      ),
    ];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: columns == 4 ? MainAxisSize.min : MainAxisSize.max,
      children: [
        for (var r = 0; r < buttons.length; r += columns) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var i = r; i < r + columns; i++) ...[
                if (i > r) const SizedBox(width: 8),
                Expanded(child: buttons[i]),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// "35/48 decided" behind its bar, beside the console name in the header.
class _DeckProgress extends StatelessWidget {
  final int done;
  final int total;
  const _DeckProgress({required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    // The header gives this its natural width, so a narrow window drops the
    // bar and keeps the count rather than overflowing.
    final roomy = MediaQuery.sizeOf(context).width >= 1200;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (roomy) ...[
          SizedBox(
            width: 180,
            child: UiProgressBar.count(
              earned: done,
              total: total,
              color: ui.primary,
            ),
          ),
          const SizedBox(width: 8),
        ],
        _DecidedCount(done: done, total: total),
      ],
    );
  }
}

class _DecidedCount extends StatelessWidget {
  final int done;
  final int total;
  const _DecidedCount({required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(CommonStrings.fraction(done, total),
            style: ui.mono.copyWith(fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(width: 8),
        Text(CullStrings.decided, style: ui.body.copyWith(color: ui.muted)),
      ],
    );
  }
}

/// The first-trash note, floating over the top of the deck.
class _TrashHint extends StatelessWidget {
  const _TrashHint();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      height: 40,
      padding: const EdgeInsets.fromLTRB(14, 0, 18, 0),
      decoration: BoxDecoration(
        color: ui.primary,
        borderRadius: ui.roundLg,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.info_outline, size: 16, color: ui.onPrimary),
          const SizedBox(width: 10),
          Flexible(
            child: Text(CullStrings.trashHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.body.copyWith(color: ui.onPrimary)),
          ),
        ],
      ),
    );
  }
}

/// A chevron over "Swipe left to trash" in a margin beside the card.
class _SwipeHint extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool danger;
  const _SwipeHint(
      {required this.icon, required this.label, this.danger = false});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final color = danger ? ui.danger : ui.text;
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 24, color: color),
          const SizedBox(height: 8),
          Text(label,
              textAlign: TextAlign.center,
              style: ui.body
                  .copyWith(color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// The two swipe directions on one line, over a phone's buttons.
class _SwipeHintRow extends StatelessWidget {
  const _SwipeHintRow();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final style =
        ui.body.copyWith(fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w600);
    return ExcludeSemantics(
      child: Row(
        children: [
          Icon(Icons.chevron_left, size: 18, color: ui.danger),
          Expanded(
            child: Text(CullStrings.swipeLeftToTrashPhone,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: ui.danger)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(CullStrings.swipeRightToKeepPhone,
                maxLines: 1,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: style),
          ),
          Icon(Icons.chevron_right, size: 18, color: ui.text),
        ],
      ),
    );
  }
}

enum CullVerdictKind { outline, danger, primary }

/// One of the deck's 48px verdict buttons: an icon and label. [keyHint], the
/// arrow key that does the same thing, shows on hover.
class CullVerdictButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color? iconColor;
  final String? keyHint;
  final CullVerdictKind kind;
  final double? width;

  /// The phone form: the icon over the label, 58px high.
  final bool stacked;
  final VoidCallback? onPressed;

  const CullVerdictButton({
    super.key,
    required this.label,
    required this.icon,
    this.iconColor,
    this.keyHint,
    this.kind = CullVerdictKind.outline,
    this.width,
    this.stacked = false,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final enabled = onPressed != null;
    final (Color bg, Color fg, Color? edge) = !enabled
        ? (ui.trough, ui.muted, null)
        : switch (kind) {
            CullVerdictKind.outline => (ui.surface, ui.text, ui.border),
            CullVerdictKind.danger => (ui.surface, ui.danger, ui.danger),
            CullVerdictKind.primary => (ui.primary, ui.onPrimary, null),
          };
    final button = UiFocusable(
      onPressed: onPressed,
      borderRadius: ui.roundMd,
      flourish: FocusFlourish.none,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          width: width,
          height: stacked ? 58 : 48,
          padding: EdgeInsets.symmetric(horizontal: stacked ? 4 : 16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: ui.roundMd,
            border: edge == null
                ? null
                : Border.all(color: edge, width: ui.borderWidth),
          ),
          child: Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: stacked ? 20 : 16,
                  color: enabled ? iconColor ?? fg : fg),
              SizedBox(width: stacked ? 0 : 8, height: stacked ? 2 : 0),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body
                        .copyWith(color: fg, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
    return keyHint == null
        ? button
        : Tooltip(
            message: CommonStrings.withHint(label, keyHint!),
            child: button,
          );
  }
}
