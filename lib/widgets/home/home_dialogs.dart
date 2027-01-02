import 'package:material_ui/material_ui.dart';

import '../../models/rom_result.dart';
import '../../services/home_content.dart';
import '../../services/home_layout.dart';
import '../../services/play_view.dart' show listingTitle;
import '../../services/playlist_store.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../rom_thumb.dart';
import '../ui/ui_button.dart';
import '../ui/ui_dialog.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_search_field.dart';
import '../ui/ui_segmented.dart';
import 'home_controls.dart';
import 'home_grid_dialog.dart';
import 'home_page.dart';
import 'home_row_dialog.dart';
import 'home_section.dart';

/// Asks for a title. Null on cancel; empty goes back to the usual one.
Future<String?> askHomeTitle(BuildContext context, String current) =>
    showDialog<String>(
        context: context, builder: (_) => _TitleDialog(current: current));

class _TitleDialog extends StatefulWidget {
  final String current;
  const _TitleDialog({required this.current});

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  late final _controller = TextEditingController(text: widget.current)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.current.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) => UiDialog(
        title: HomeEditStrings.rename,
        actions: [
          UiButton(
            label: HomeEditStrings.cancel,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(context),
          ),
          UiButton(label: HomeEditStrings.save, onPressed: _save),
        ],
        child: TextField(
          controller: _controller,
          autofocus: true,
          onSubmitted: (_) => _save(),
          decoration:
              const InputDecoration(hintText: HomeEditStrings.titleHint),
        ),
      );
}

/// Lets the user pick one game of the library. Null on cancel.
Future<HomeGame?> chooseHomeGame(BuildContext context, HomeContent content,
        {String title = HomeEditStrings.chooseGame}) async =>
    (await showDialog<List<HomeGame>>(
      context: context,
      builder: (_) => _GameDialog(title: title, games: content.choices),
    ))
        ?.firstOrNull;

/// Lets the user tick up to [free] games of the library, in the order they
/// are to be put in. Null on cancel.
Future<List<HomeGame>?> chooseHomeGames(
        BuildContext context, HomeContent content, {required int free}) =>
    showDialog<List<HomeGame>>(
      context: context,
      builder: (_) => _GameDialog(
          title: HomeEditStrings.chooseGames,
          games: content.choices,
          free: free),
    );

class _GameDialog extends StatefulWidget {
  final String title;
  final List<RomResult> games;

  /// How many can be ticked. Null picks the one that is clicked.
  final int? free;
  const _GameDialog({required this.title, required this.games, this.free});

  @override
  State<_GameDialog> createState() => _GameDialogState();
}

class _GameDialogState extends State<_GameDialog> {
  final _controller = TextEditingController();
  String _query = '';

  // The ticked games by file, in the order they were ticked.
  final _ticked = <String, HomeGame>{};

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final words = _query.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final found = [
      for (final rom in widget.games)
        if (listingTitle(rom.gameTitle, rom.fileName) case final name
            when words.every(name.toLowerCase().contains))
          (rom: rom, name: name),
    ];
    return UiDialog(
      title: widget.title,
      width: 520,
      actions: [
        UiButton(
          label: HomeEditStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        if (widget.free != null)
          UiButton(
            label: HomeEditStrings.addGames(_ticked.length),
            onPressed: _ticked.isEmpty
                ? null
                : () => Navigator.pop(context, _ticked.values.toList()),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiSearchField(
            controller: _controller,
            hintText: HomeEditStrings.searchGames,
            onChanged: (q) => setState(() => _query = q),
          ),
          if (widget.free case final free?) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(HomeEditStrings.cellsFree(free - _ticked.length),
                  style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.45,
            child: found.isEmpty
                ? Center(
                    child: Text(HomeEditStrings.noGames,
                        style: ui.body.copyWith(color: ui.muted)))
                : ListView.builder(
                    itemExtent: 52,
                    itemCount: found.length,
                    itemBuilder: (context, i) {
                      final path = found[i].rom.filePath;
                      final game = HomeGame.of(found[i].rom, found[i].name);
                      final ticked = _ticked.containsKey(path);
                      return _PickRow(
                        leading: ClipRRect(
                          borderRadius: ui.roundSm,
                          child: RomThumb(rom: found[i].rom, size: null),
                        ),
                        title: found[i].name,
                        subtitle: found[i].rom.consoleName ?? '',
                        ticked: widget.free == null ? null : ticked,
                        onTap: switch (widget.free) {
                          null => () => Navigator.pop(context, [game]),
                          // Full: only a ticked one can be clicked.
                          final free when !ticked && _ticked.length >= free =>
                            null,
                          _ => () => setState(() => ticked
                              ? _ticked.remove(path)
                              : _ticked[path] = game),
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// A picture or icon, a name and a line about it. Dimmed without [onTap].
class _PickRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final int lines;

  /// Draws a tick box at the end, ticked or not. Null draws none.
  final bool? ticked;

  const _PickRow({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.lines = 1,
    this.ticked,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Semantics(
      checked: ticked,
      child: Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: UiFocusZoom(
        scale: uiRowZoom,
        child: InkWell(
          onTap: onTap,
          borderRadius: ui.roundMd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                SizedBox.square(dimension: 36, child: leading),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              height: 20 / 14, fontWeight: FontWeight.w600)),
                      Text(subtitle,
                          maxLines: lines,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              fontSize: 13, height: 18 / 13, color: ui.muted)),
                    ],
                  ),
                ),
                if (ticked case final ticked?) ...[
                  const SizedBox(width: 12),
                  Icon(
                      ticked
                          ? Icons.check_box
                          : Icons.check_box_outline_blank,
                      size: 22,
                      color: ticked ? ui.primary : ui.muted),
                ],
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

const _icons = {
  HomeKind.game: Icons.push_pin_outlined,
  HomeKind.playlist: Icons.playlist_play,
  HomeKind.systems: Icons.grid_view,
  HomeKind.jumpBackIn: Icons.history,
  HomeKind.closestToBeat: Icons.flag_outlined,
  HomeKind.closestToMastery: Icons.emoji_events_outlined,
  HomeKind.popular: Icons.people_outline,
  HomeKind.randomPicks: Icons.shuffle,
  HomeKind.unlocks: Icons.military_tech_outlined,
  HomeKind.numbers: Icons.bar_chart,
  HomeKind.ownRow: Icons.tune,
  HomeKind.gameGrid: Icons.apps,
  HomeKind.mostPlayed: Icons.leaderboard_outlined,
  HomeKind.sessions: Icons.schedule,
  HomeKind.recentlyAdded: Icons.add_to_photos_outlined,
  HomeKind.picture: Icons.image_outlined,
  HomeKind.text: Icons.notes,
};

String homeKindAbout(HomeKind kind) => switch (kind) {
      HomeKind.game => HomeEditStrings.pinnedAbout,
      HomeKind.playlist => HomeEditStrings.playlistAbout,
      HomeKind.systems => HomeEditStrings.systemsAbout,
      HomeKind.jumpBackIn => HomeEditStrings.jumpBackInAbout,
      HomeKind.closestToBeat => HomeEditStrings.closestToBeatAbout,
      HomeKind.closestToMastery => HomeEditStrings.closestToMasteryAbout,
      HomeKind.popular => HomeEditStrings.popularAbout,
      HomeKind.randomPicks => HomeEditStrings.randomAbout,
      HomeKind.unlocks => HomeEditStrings.unlocksAbout,
      HomeKind.numbers => HomeEditStrings.numbersAbout,
      HomeKind.ownRow => HomeEditStrings.ownRowAbout,
      HomeKind.gameGrid => HomeEditStrings.gameGridAbout,
      HomeKind.mostPlayed => HomeEditStrings.mostPlayedAbout,
      HomeKind.sessions => HomeEditStrings.sessionsAbout,
      HomeKind.recentlyAdded => HomeEditStrings.recentlyAddedAbout,
      HomeKind.picture => HomeEditStrings.ownPictureAbout,
      HomeKind.text => HomeEditStrings.textAbout,
    };

/// The same for a section that shows one game of [kind].
String homeSingleAbout(HomeKind kind) => switch (kind) {
      HomeKind.jumpBackIn => HomeEditStrings.lastPlayedAbout,
      HomeKind.closestToBeat => HomeEditStrings.oneBeatAbout,
      HomeKind.closestToMastery => HomeEditStrings.oneMasteryAbout,
      HomeKind.popular => HomeEditStrings.onePopularAbout,
      HomeKind.randomPicks => HomeEditStrings.surpriseAbout,
      _ => homeKindAbout(kind),
    };

// What Add a section offers under each heading, in its order.
const _oneGame = [
  HomeKind.game,
  HomeKind.jumpBackIn,
  HomeKind.closestToBeat,
  HomeKind.closestToMastery,
  HomeKind.popular,
  HomeKind.randomPicks,
];
const _rows = [
  HomeKind.jumpBackIn,
  HomeKind.recentlyAdded,
  HomeKind.mostPlayed,
  HomeKind.closestToBeat,
  HomeKind.closestToMastery,
  HomeKind.popular,
  HomeKind.randomPicks,
];
const _more = [
  HomeKind.systems,
  HomeKind.sessions,
  HomeKind.unlocks,
  HomeKind.numbers,
  HomeKind.picture,
  HomeKind.text,
];

/// Asks which section to add; it gets [id]. Null on cancel.
Future<HomeSection?> chooseHomeSection(BuildContext context,
    HomeContent content, HomeActions actions, int id) async {
  final picked = await showDialog<HomeSection>(
    context: context,
    builder: (context) {
      final ui = context.ui;
      Widget row(HomeKind kind, {Playlist? playlist, bool single = false}) {
        final needs = !content.dashboard.hasContent && kind.needsAchievements;
        final about = single ? homeSingleAbout(kind) : homeKindAbout(kind);
        return _PickRow(
          leading: Icon(
              single && kind == HomeKind.randomPicks
                  ? Icons.casino_outlined
                  : _icons[kind],
              size: 22,
              color: ui.muted),
          title: playlist?.name ??
              (single ? homeSingleName(kind) : homeKindName(kind)),
          subtitle: needs
              ? HomeEditStrings.about(about, HomeEditStrings.needsAccount)
              : about,
          lines: 2,
          onTap: needs
              ? null
              : () => Navigator.pop(
                    context,
                    HomeSection(
                      id: id,
                      kind: kind,
                      design:
                          single ? HomeDesign.banner : kind.designs.first,
                      playlistId: playlist?.id,
                      rules: kind == HomeKind.ownRow ? const HomeRules() : null,
                      grid: kind == HomeKind.gameGrid
                          ? const HomeGameGrid()
                          : null,
                    ),
                  ),
        );
      }

      Widget heading(String text) => Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
            child: Semantics(
                header: true, child: Text(text, style: ui.labelCaps)),
          );

      return UiDialog(
        title: HomeEditStrings.addTitle,
        width: 520,
        actions: [
          UiButton(
            label: HomeEditStrings.cancel,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(context),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(HomeEditStrings.groupOne),
            for (final kind in _oneGame) row(kind, single: true),
            heading(HomeEditStrings.groupSeveral),
            row(HomeKind.ownRow),
            row(HomeKind.gameGrid),
            for (final pl in content.playlists)
              row(HomeKind.playlist, playlist: pl),
            for (final kind in _rows) row(kind),
            heading(HomeEditStrings.groupMore),
            for (final kind in _more) row(kind),
          ],
        ),
      );
    },
  );
  if (picked == null || !context.mounted) return picked;
  if (picked.kind == HomeKind.ownRow) {
    return editHomeRow(context, content, actions, picked, adding: true);
  }
  if (picked.kind == HomeKind.gameGrid) {
    return editHomeGrid(context, content, picked, adding: true);
  }
  if (picked.kind == HomeKind.text) {
    return editHomeText(context, picked, adding: true);
  }
  if (picked.kind == HomeKind.picture) {
    final image = await actions.choosePicture?.call();
    return image == null ? null : picked.copyWith(image: image);
  }
  if (picked.kind != HomeKind.game) return picked;
  final game = await chooseHomeGame(context, content);
  return game == null ? null : picked.copyWith(game: game);
}

/// Lets the user write the text section [section]: its heading, its text and
/// how it is set. Null on cancel.
Future<HomeSection?> editHomeText(BuildContext context, HomeSection section,
        {bool adding = false}) =>
    showDialog<HomeSection>(
        context: context,
        builder: (_) => _TextDialog(section: section, adding: adding));

class _TextDialog extends StatefulWidget {
  final HomeSection section;
  final bool adding;
  const _TextDialog({required this.section, required this.adding});

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late HomeText _text = widget.section.text ?? const HomeText();
  late final _heading =
      TextEditingController(text: widget.section.title ?? '');
  late final _body = TextEditingController(text: _text.body);

  @override
  void dispose() {
    _heading.dispose();
    _body.dispose();
    super.dispose();
  }

  void _save() {
    final heading = _heading.text.trim();
    Navigator.pop(
        context,
        widget.section.copyWith(
          text: _text.copyWith(body: _body.text.trim()),
          title: () => heading.isEmpty ? null : heading,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(text,
              style:
                  ui.body.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
        );
    return UiDialog(
      title: HomeEditStrings.text,
      width: 560,
      actions: [
        UiButton(
          label: HomeEditStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        UiButton(
          label:
              widget.adding ? HomeEditStrings.addToHome : HomeEditStrings.save,
          onPressed: _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _heading,
            maxLength: HomeText.maxHeading,
            decoration: const InputDecoration(
                hintText: HomeEditStrings.textHeading, counterText: ''),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _body,
            autofocus: true,
            minLines: 4,
            maxLines: 8,
            maxLength: HomeText.maxLength,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(hintText: HomeEditStrings.text),
          ),
          label(HomeEditStrings.textSize),
          UiSegmented<HomeTextSize>(
            value: _text.size,
            expand: true,
            segments: const [
              (
                value: HomeTextSize.small,
                label: HomeEditStrings.textSmall,
                icon: null
              ),
              (
                value: HomeTextSize.medium,
                label: HomeEditStrings.textMedium,
                icon: null
              ),
              (
                value: HomeTextSize.large,
                label: HomeEditStrings.textLarge,
                icon: null
              ),
            ],
            onChanged: (size) =>
                setState(() => _text = _text.copyWith(size: size)),
          ),
          const SizedBox(height: 12),
          UiSegmented<bool>(
            value: _text.centred,
            expand: true,
            segments: const [
              (value: false, label: HomeEditStrings.textLeft, icon: null),
              (value: true, label: HomeEditStrings.textCentre, icon: null),
            ],
            onChanged: (centred) =>
                setState(() => _text = _text.copyWith(centred: centred)),
          ),
          const SizedBox(height: 8),
          HomeSwitchRow(
            label: HomeEditStrings.showCard,
            value: _text.card,
            onChanged: (card) =>
                setState(() => _text = _text.copyWith(card: card)),
          ),
        ],
      ),
    );
  }
}

/// What the user decided about how Home starts.
sealed class HomeStart {}

class KeepHome extends HomeStart {}

class StandardHome extends HomeStart {}

class ImportedHome extends HomeStart {}

class PresetHome extends HomeStart {
  final HomeLayout layout;
  PresetHome(this.layout);
}

/// Shows the ready-made Homes, each [presets] entry with the user's own games.
/// [canReset] adds the way back to the standard Home. Null when dismissed.
Future<HomeStart?> chooseHomeStart(
  BuildContext context, {
  required Map<HomePreset, HomeLayout> presets,
  required HomeContent content,
  required HomeActions actions,
  required bool canReset,
}) =>
    showDialog<HomeStart>(
      context: context,
      builder: (_) => _StartDialog(
          presets: presets,
          content: content,
          actions: actions,
          canReset: canReset),
    );

class _StartDialog extends StatefulWidget {
  final Map<HomePreset, HomeLayout> presets;
  final HomeContent content;
  final HomeActions actions;
  final bool canReset;

  const _StartDialog({
    required this.presets,
    required this.content,
    required this.actions,
    required this.canReset,
  });

  @override
  State<_StartDialog> createState() => _StartDialogState();
}

class _StartDialogState extends State<_StartDialog> {
  HomePreset _picked = HomePreset.shelf;

  static (String, String) _words(HomePreset p) => switch (p) {
        HomePreset.shelf => (HomeEditStrings.shelf, HomeEditStrings.shelfAbout),
        HomePreset.nowPlaying => (
            HomeEditStrings.nowPlaying,
            HomeEditStrings.nowPlayingAbout
          ),
        HomePreset.trophies => (
            HomeEditStrings.trophies,
            HomeEditStrings.trophiesAbout
          ),
        HomePreset.icons => (HomeEditStrings.icons, HomeEditStrings.iconsAbout),
        HomePreset.consoles => (
            HomeEditStrings.consoles,
            HomeEditStrings.consolesAbout
          ),
        HomePreset.oneConsole => (
            HomeEditStrings.oneConsole,
            HomeEditStrings.oneConsoleAbout
          ),
        HomePreset.surprise => (
            HomeEditStrings.surprisePreset,
            HomeEditStrings.surprisePresetAbout
          ),
        HomePreset.diary => (HomeEditStrings.diary, HomeEditStrings.diaryAbout),
      };

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final wide = context.hasSideMenuLayout;
    final cards = [
      for (final e in widget.presets.entries)
        _card(context, e.key, e.value, wide),
    ];
    return UiDialog(
      title: HomeEditStrings.chooserTitle,
      width: wide ? 1168 : 520,
      actions: [
        if (widget.canReset)
          UiButton(
            label: HomeEditStrings.standard,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(context, StandardHome()),
          ),
        UiButton(
          label: HomeEditStrings.keep,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context, KeepHome()),
        ),
        UiButton(
          label: HomeEditStrings.use(_words(_picked).$1),
          onPressed: () =>
              Navigator.pop(context, PresetHome(widget.presets[_picked]!)),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(HomeEditStrings.chooserBody,
                    style: ui.body.copyWith(color: ui.muted)),
              ),
              const SizedBox(width: 12),
              UiButton(
                label: HomeEditStrings.importHome,
                tooltip: HomeEditStrings.importTip,
                variant: UiButtonVariant.secondary,
                onPressed: () => Navigator.pop(context, ImportedHome()),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (wide)
            for (var at = 0; at < cards.length; at += 3) ...[
              if (at > 0) const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, card) in cards.skip(at).take(3).indexed) ...[
                    if (i > 0) const SizedBox(width: 18),
                    Expanded(child: card),
                  ],
                  // The last line's cards are as wide as the others.
                  for (var i = cards.length - at; i < 3; i++) ...[
                    const SizedBox(width: 18),
                    const Spacer(),
                  ],
                ],
              ),
            ]
          else
            for (final (i, card) in cards.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              card,
            ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _card(
      BuildContext context, HomePreset preset, HomeLayout layout, bool wide) {
    final ui = context.ui;
    final (name, about) = _words(preset);
    final picked = preset == _picked;
    // Without an account there is nothing to put in it.
    final empty = layout.sections.isEmpty;
    final pick = empty ? null : () => setState(() => _picked = preset);
    // The page as it would look, shrunk.
    final view = wide ? const Size(1254, 750) : const Size(390, 240);
    return Semantics(
      button: true,
      selected: picked,
      child: Opacity(
        opacity: empty ? 0.6 : 1,
        child: UiFocusable(
          onPressed: pick,
          borderRadius: ui.roundLg,
          flourish: FocusFlourish.none,
          focusScale: 1.01,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: pick,
            child: Container(
              clipBehavior: Clip.antiAlias,
              foregroundDecoration: BoxDecoration(
                borderRadius: ui.roundLg,
                border: Border.all(
                    color: picked ? ui.primary : ui.border,
                    width: picked ? 3 : 1),
              ),
              decoration:
                  BoxDecoration(color: ui.surface, borderRadius: ui.roundLg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: view.aspectRatio,
                    child: ExcludeSemantics(
                      child: ExcludeFocus(
                        child: IgnorePointer(
                          child: FittedBox(
                            child: SizedBox.fromSize(
                              size: view,
                              child: MediaQuery(
                                data: MediaQuery.of(context).copyWith(
                                  size: wide
                                      ? const Size(1500, 900)
                                      : const Size(390, 800),
                                  textScaler: TextScaler.noScaling,
                                  padding: EdgeInsets.zero,
                                ),
                                child: ColoredBox(
                                  color: ui.background,
                                  child: HomePage(
                                    layout: layout,
                                    content: widget.content,
                                    actions: widget.actions,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    constraints: BoxConstraints(minHeight: wide ? 90 : 0),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: ui.hairline)),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            style: ui.body.copyWith(
                                fontSize: 16,
                                height: 22 / 16,
                                fontWeight: FontWeight.w600)),
                        Text(
                          empty
                              ? HomeEditStrings.about(
                                  about.replaceFirst(RegExp(r'\.$'), ''),
                                  HomeEditStrings.needsAccount)
                              : about,
                          style: ui.body.copyWith(
                              fontSize: 13, height: 18 / 13, color: ui.muted),
                        ),
                      ],
                    ),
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
