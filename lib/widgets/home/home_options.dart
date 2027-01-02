import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../models/rom_result.dart';
import '../../services/game_art.dart' show GamePicture;
import '../../services/home_content.dart';
import '../../services/home_grid.dart';
import '../../services/home_layout.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../rom_thumb.dart';
import '../ui/ui_button.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_segmented.dart';
import '../ui/ui_sheet.dart';
import '../ui/ui_switch.dart';
import 'home_controls.dart';
import 'home_dialogs.dart';
import 'home_section.dart';

String homeDesignName(HomeDesign d) => switch (d) {
      HomeDesign.banner => HomeEditStrings.designBanner,
      HomeDesign.covers => HomeEditStrings.designCovers,
      HomeDesign.namedCovers => HomeEditStrings.designNamedCovers,
      HomeDesign.icons => HomeEditStrings.designIcons,
      HomeDesign.stack => HomeEditStrings.designStack,
      HomeDesign.list => HomeEditStrings.designList,
      HomeDesign.badges => HomeEditStrings.designBadges,
      HomeDesign.pictures => HomeEditStrings.designPictures,
      HomeDesign.tiles => HomeEditStrings.designTiles,
      HomeDesign.grid => HomeEditStrings.designGrid,
      HomeDesign.image => HomeEditStrings.picture,
      HomeDesign.text => HomeEditStrings.text,
    };

/// Whether leaving games without achievements out of [s] changes what it
/// shows, so that the switch for it says something.
bool homeOffersIncludeAll(HomeSection s, HomeContent content) =>
    const {HomeKind.jumpBackIn, HomeKind.randomPicks, HomeKind.ownRow}
        .contains(s.kind) &&
    // The whole row, also for one game: its first may be the same today.
    // Surprise me has a list of its own to pick from.
    !listEquals(
        content.gamesOf(s.copyWith(
            includeAll: true,
            design: s.surprise ? null : HomeDesign.covers)),
        content.gamesOf(s.copyWith(
            includeAll: false,
            design: s.surprise ? null : HomeDesign.covers)));

/// Whether [s] draws games, so that their type of picture can be chosen.
bool homeHasPictures(HomeSection s) => !const {
      HomeKind.systems,
      HomeKind.numbers,
      HomeKind.unlocks,
      HomeKind.picture,
      HomeKind.text,
    }.contains(s.kind);

/// Opens [child] as a card under the title of the section at [anchor] (in the
/// overlay's coordinates), kept inside the window.
Future<void> showHomePopover(
        BuildContext context, Rect anchor, WidgetBuilder child) =>
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => CustomSingleChildLayout(
        delegate: _Under(anchor),
        child: Builder(builder: (context) {
          final ui = context.ui;
          return Material(
            color: ui.surface,
            elevation: 12,
            shape: RoundedRectangleBorder(
              borderRadius: ui.roundMd,
              side: BorderSide(color: ui.border),
            ),
            child: SizedBox(
              width: 470,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: child(context),
              ),
            ),
          );
        }),
      ),
    );

class _Under extends SingleChildLayoutDelegate {
  final Rect anchor;
  const _Under(this.anchor);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) =>
      c.loosen().deflate(const EdgeInsets.all(8));

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
        // Beside the section where there is room, so its changes show.
        anchor.right + 16 + child.width + 8 <= size.width
            ? anchor.right + 16
            : anchor.left - 16 - child.width >= 8
                ? anchor.left - 16 - child.width
                : (anchor.right - 10 - child.width)
                    .clamp(8, math.max(8, size.width - child.width - 8)),
        (anchor.top + 52)
            .clamp(8, math.max(8, size.height - child.height - 8)),
      );

  @override
  bool shouldRelayout(_Under old) => old.anchor != anchor;
}

/// What the button that opens a section's games says; null where it has
/// none to choose.
String? _games(HomeSection s) => switch (s.kind) {
      HomeKind.ownRow || HomeKind.gameGrid => HomeEditStrings.changeGames,
      HomeKind.game => HomeEditStrings.chooseGame,
      HomeKind.picture => HomeEditStrings.changePicture,
      HomeKind.text => HomeEditStrings.changeText,
      // The systems Surprise me picks from.
      HomeKind.randomPicks when s.surprise => HomeEditStrings.surpriseSystems,
      _ => null,
    };

/// What can be changed about one section, for the desktop's popover.
class HomeSectionOptions extends StatelessWidget {
  final HomeSection section;
  final HomeContent content;
  final HomeLayout layout;
  final ValueChanged<HomeLayout> onChanged;

  /// Opens the rules of an own row, or the games to pin one of.
  final VoidCallback onChangeGames;
  final VoidCallback onRemove;

  const HomeSectionOptions({
    super.key,
    required this.section,
    required this.content,
    required this.layout,
    required this.onChanged,
    required this.onChangeGames,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final r = section.rect;
    final pictures = homeSectionPictures(section, content);
    void size(int w, int h) =>
        onChanged(layout.placing(section.id, HomeRect(r.x, r.y, w, h)));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                homeTitle(section, content),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    ui.body.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 12),
            MergeSemantics(
              child: Row(
                children: [
                  Text(HomeEditStrings.showTitle,
                      style: ui.body.copyWith(fontSize: 13)),
                  const SizedBox(width: 8),
                  UiSwitch(
                    value: homeShowsTitle(section),
                    onChanged: (on) => onChanged(
                        layout.replacing(section.copyWith(showTitle: on))),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (content.designsFor(section).length > 1) ...[
          const SizedBox(height: 10),
          HomeDesignChoices(
            section: section,
            content: content,
            onPick: (d) =>
                onChanged(layout.replacing(section.copyWith(design: d))),
          ),
        ],
        if (homeHasPictures(section)) ...[
          const SizedBox(height: 14),
          HomePictureField(
            value: section.picture,
            pictures: pictures,
            onChanged: (type) => onChanged(
                layout.replacing(section.copyWith(picture: () => type))),
          ),
        ],
        if (section.single) ...[
          const SizedBox(height: 10),
          HomeSwitchRow(
            label: HomeEditStrings.showProgress,
            value: section.showProgress,
            onChanged: (on) => onChanged(
                layout.replacing(section.copyWith(showProgress: on))),
          ),
          HomeSwitchRow(
            label: HomeEditStrings.showButtons,
            value: section.showButtons,
            onChanged: (on) =>
                onChanged(layout.replacing(section.copyWith(showButtons: on))),
          ),
        ],
        if (section.surprise)
          HomeSwitchRow(
            label: HomeEditStrings.skipFinished,
            value: section.skipFinished,
            onChanged: (on) => onChanged(
                layout.replacing(section.copyWith(skipFinished: on))),
          ),
        if (section.kind == HomeKind.picture) ...[
          const SizedBox(height: 10),
          HomeSwitchRow(
            label: HomeEditStrings.fillSpace,
            value: section.fill,
            onChanged: (on) =>
                onChanged(layout.replacing(section.copyWith(fill: on))),
          ),
        ],
        if (homeOffersIncludeAll(section, content)) ...[
          if (!section.single) const SizedBox(height: 10),
          HomeSwitchRow(
            label: HomeEditStrings.includeAll,
            value: section.includeAll,
            onChanged: (on) =>
                onChanged(layout.replacing(section.copyWith(includeAll: on))),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  HomeStepper(
                    label: HomeEditStrings.width,
                    value: r.w,
                    less: HomeEditStrings.narrower,
                    more: HomeEditStrings.wider,
                    min: section.min.w,
                    max: homeColumns,
                    onChanged: (w) => size(w, r.h),
                  ),
                  HomeStepper(
                    label: HomeEditStrings.height,
                    value: r.h,
                    less: HomeEditStrings.shorter,
                    more: HomeEditStrings.taller,
                    min: section.min.h(r.w),
                    max: homeMaxRows,
                    onChanged: (h) => size(r.w, h),
                  ),
                  if (section.grid case final grid?)
                    ...homeGridSteppers(
                        grid,
                        (next) => onChanged(
                            layout.replacing(section.copyWith(grid: next)))),
                ],
              ),
            ),
            UiButton(
              label: HomeEditStrings.fullWidth,
              variant: UiButtonVariant.secondary,
              onPressed: r.w == homeColumns
                  ? null
                  : () => onChanged(layout.placing(
                      section.id, HomeRect(0, r.y, homeColumns, r.h))),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_games(section) case final label?)
                    UiButton(
                      label: label,
                      variant: UiButtonVariant.secondary,
                      onPressed: onChangeGames,
                    ),
                  UiButton(
                    label: HomeEditStrings.rename,
                    variant: UiButtonVariant.secondary,
                    onPressed: () => renameSection(
                        context, section, content, layout, onChanged),
                  ),
                ],
              ),
            ),
            UiButton(
              label: HomeEditStrings.remove,
              variant: UiButtonVariant.secondary,
              onPressed: onRemove,
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> renameSection(
    BuildContext context,
    HomeSection section,
    HomeContent content,
    HomeLayout layout,
    ValueChanged<HomeLayout> onChanged) async {
  final title = await askHomeTitle(context, homeTitle(section, content));
  if (title != null) onChanged(layout.replacing(section.withTitle(title)));
}

/// A phone's sheet of the same changes.
Future<void> showHomeSectionSheet(
  BuildContext context, {
  required HomeSection section,
  required HomeContent content,
  required HomeLayout layout,
  required ValueChanged<HomeLayout> onChanged,
  required VoidCallback onChangeGames,
  required VoidCallback onRemove,
}) async {
  final at = layout.sections.indexWhere((s) => s.id == section.id);
  final pictures = homeSectionPictures(section, content);
  final action = await showUiSheet<VoidCallback>(context, (sheet) {
    Widget row(IconData icon, String label, VoidCallback? run) => UiActionRow(
          icon: icon,
          label: label,
          onTap: run == null ? null : () => Navigator.of(sheet).pop(run),
        );
    return UiSheet(
      title: homeTitle(section, content),
      child: Column(
        children: [
          row(Icons.arrow_upward, HomeEditStrings.moveUp,
              at > 0 ? () => onChanged(layout.moved(at, at - 1)) : null),
          row(
              Icons.arrow_downward,
              HomeEditStrings.moveDown,
              at < layout.sections.length - 1
                  ? () => onChanged(layout.moved(at, at + 1))
                  : null),
          if (content.designsFor(section).length > 1)
            row(
              Icons.dashboard_outlined,
              HomeEditStrings.changeDesign,
              () => showUiSheet<void>(
                context,
                (sheet) => UiSheet(
                  title: HomeEditStrings.changeDesign,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: HomeDesignChoices(
                      section: section,
                      content: content,
                      onPick: (d) {
                        Navigator.of(sheet).pop();
                        onChanged(
                            layout.replacing(section.copyWith(design: d)));
                      },
                    ),
                  ),
                ),
              ),
            ),
          if (_games(section) case final label?)
            row(Icons.sports_esports_outlined, label, onChangeGames),
          if (homeHasPictures(section))
            row(
              Icons.image_outlined,
              HomeEditStrings.picture,
              () => showUiSheet<void>(
                context,
                (sheet) => UiSheet(
                  title: HomeEditStrings.picture,
                  child: Column(
                    children: [
                      for (final type in <GamePicture?>[
                        null,
                        ...GamePicture.values,
                      ])
                        UiActionRow(
                          icon: type ==
                                  (pictures.found.contains(section.picture)
                                      ? section.picture
                                      : null)
                              ? Icons.check
                              : Icons.image_outlined,
                          label: type == null
                              ? HomeEditStrings.pictureAuto
                              : homePictureChoice(type, pictures),
                          onTap: type != null && !pictures.found.contains(type)
                              ? null
                              : () {
                                  Navigator.of(sheet).pop();
                                  onChanged(layout.replacing(section.copyWith(
                                      picture: () => type)));
                                },
                        ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          if (section.single) ...[
            row(
                Icons.trending_up,
                section.showProgress
                    ? HomeEditStrings.hideProgress
                    : HomeEditStrings.showProgress,
                () => onChanged(layout.replacing(
                    section.copyWith(showProgress: !section.showProgress)))),
            row(
                Icons.smart_button_outlined,
                section.showButtons
                    ? HomeEditStrings.hideButtons
                    : HomeEditStrings.showButtons,
                () => onChanged(layout.replacing(
                    section.copyWith(showButtons: !section.showButtons)))),
          ],
          if (section.surprise)
            row(
                Icons.emoji_events_outlined,
                section.skipFinished
                    ? HomeEditStrings.includeFinished
                    : HomeEditStrings.skipFinished,
                () => onChanged(layout.replacing(
                    section.copyWith(skipFinished: !section.skipFinished)))),
          if (section.kind == HomeKind.picture)
            row(
                Icons.aspect_ratio,
                section.fill
                    ? HomeEditStrings.showWhole
                    : HomeEditStrings.fillSpace,
                () => onChanged(layout
                    .replacing(section.copyWith(fill: !section.fill)))),
          if (homeOffersIncludeAll(section, content))
            row(
                Icons.filter_alt_outlined,
                section.includeAll
                    ? HomeEditStrings.leaveOutOthers
                    : HomeEditStrings.includeAll,
                () => onChanged(layout.replacing(
                    section.copyWith(includeAll: !section.includeAll)))),
          row(
              Icons.edit_outlined,
              HomeEditStrings.rename,
              () =>
                  renameSection(context, section, content, layout, onChanged)),
          row(
              homeShowsTitle(section)
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              homeShowsTitle(section)
                  ? HomeEditStrings.hideTitle
                  : HomeEditStrings.showTitle,
              () => onChanged(layout.replacing(
                  section.copyWith(showTitle: !homeShowsTitle(section))))),
          row(Icons.close, HomeEditStrings.removeFromHome, onRemove),
          const SizedBox(height: 8),
        ],
      ),
    );
  });
  action?.call();
}

/// What can be changed about the header, in the popover or the sheet.
class HomeHeaderOptions extends StatelessWidget {
  final HomeContent content;
  final HomeLayout layout;
  final ValueChanged<HomeLayout> onChanged;

  const HomeHeaderOptions({
    super.key,
    required this.content,
    required this.layout,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final header = layout.header;
    void set(HomeHeader next) => onChanged(layout.withHeader(next));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The phone's sheet has it as its title.
        Row(
          children: [
            Expanded(
              child: context.hasSideMenuLayout
                  ? Text(HomeEditStrings.header,
                      style: ui.body
                          .copyWith(fontSize: 15, fontWeight: FontWeight.w600))
                  : const SizedBox.shrink(),
            ),
            MergeSemantics(
              child: Row(
                children: [
                  Text(HomeEditStrings.showHeader,
                      style: ui.body.copyWith(fontSize: 13)),
                  const SizedBox(width: 8),
                  UiSwitch(
                    value: header.style != HomeHeaderStyle.none,
                    onChanged: (on) => set(header.copyWith(
                        style: !on
                            ? HomeHeaderStyle.none
                            : header.game == null
                                ? HomeHeaderStyle.plain
                                : HomeHeaderStyle.picture)),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (header.style != HomeHeaderStyle.none) ...[
          const SizedBox(height: 12),
          UiSegmented<HomeHeaderStyle>(
            value: header.style,
            expand: true,
            segments: const [
              (
                value: HomeHeaderStyle.picture,
                label: HomeEditStrings.headerPicture,
                icon: null
              ),
              (
                value: HomeHeaderStyle.plain,
                label: HomeEditStrings.headerPlain,
                icon: null
              ),
            ],
            onChanged: (style) => set(header.copyWith(style: style)),
          ),
          const SizedBox(height: 14),
          Text(HomeEditStrings.lineUnder, style: ui.labelCaps),
          const SizedBox(height: 6),
          UiSegmented<HomeHeaderLine>(
            value: header.line,
            expand: true,
            segments: const [
              (
                value: HomeHeaderLine.library,
                label: HomeEditStrings.lineLibrary,
                icon: null
              ),
              (
                value: HomeHeaderLine.mastered,
                label: HomeEditStrings.lineMastered,
                icon: null
              ),
            ],
            onChanged: (line) => set(header.copyWith(line: line)),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              UiButton(
                label: HomeEditStrings.rename,
                variant: UiButtonVariant.secondary,
                onPressed: () async {
                  final title = await askHomeTitle(
                      context, header.title ?? HomeStrings.title);
                  if (title != null) set(header.withTitle(title));
                },
              ),
              if (header.style == HomeHeaderStyle.picture)
                UiButton(
                  label: HomeEditStrings.choosePicture,
                  variant: UiButtonVariant.secondary,
                  onPressed: () async {
                    final game = await chooseHomeGame(context, content,
                        title: HomeEditStrings.gamePictureTitle);
                    if (game != null) set(header.copyWith(game: game));
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The designs a section can have, each with a small picture of it.
class HomeDesignChoices extends StatelessWidget {
  final HomeSection section;
  final HomeContent content;
  final ValueChanged<HomeDesign> onPick;

  const HomeDesignChoices({
    super.key,
    required this.section,
    required this.content,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final designs = content.designsFor(section);
    final games = content.gamesOf(section).take(4).toList();
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 8.0;
        final columns = math.min(3, designs.length);
        final width =
            ((c.maxWidth - gap * (columns - 1)) / columns).floorToDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final d in designs)
              Semantics(
                button: true,
                selected: d == section.design,
                child: UiFocusable(
                  onPressed: () => onPick(d),
                  borderRadius: ui.roundMd,
                  flourish: FocusFlourish.none,
                  child: GestureDetector(
                    onTap: () => onPick(d),
                    child: Container(
                      width: width,
                      // In front, so a thicker one doesn't move the content.
                      foregroundDecoration: BoxDecoration(
                        borderRadius: ui.roundMd,
                        border: Border.all(
                          color: d == section.design ? ui.primary : ui.border,
                          width: d == section.design ? 3 : 1,
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 54,
                            child: ExcludeSemantics(
                                child: _DesignPicture(d, games)),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            homeDesignName(d),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.body.copyWith(
                              fontSize: 13,
                              height: 18 / 13,
                              fontWeight: d == section.design
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DesignPicture extends StatelessWidget {
  final HomeDesign design;
  final List<RomResult> games;
  const _DesignPicture(this.design, this.games);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    Widget line(double width, {double height = 4, Color? color}) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
              color: color ?? ui.border,
              borderRadius: BorderRadius.circular(2)),
        );
    Widget blank() => DecoratedBox(
        decoration:
            BoxDecoration(color: ui.trough, borderRadius: ui.roundSm));
    Widget cover(int i) =>
        i < games.length ? HomeCover(rom: games[i]) : blank();
    Widget icon(int i) => i < games.length
        ? ClipRRect(
            borderRadius: ui.roundSm,
            child: RomThumb(rom: games[i], size: null))
        : blank();
    Widget row(List<Widget> tiles) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (i, t) in tiles.indexed) ...[
              if (i > 0) const SizedBox(width: 5),
              Flexible(child: SizedBox(width: 34, child: t)),
            ],
          ],
        );
    Widget captioned(Widget picture, List<Widget> under) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [picture, const SizedBox(height: 4), ...under],
        );
    switch (design) {
      case HomeDesign.covers:
        return row([
          for (var i = 0; i < 3; i++) SizedBox(height: 50, child: cover(i)),
        ]);
      case HomeDesign.namedCovers:
        return row([
          for (var i = 0; i < 3; i++)
            captioned(SizedBox(height: 42, width: 32, child: cover(i)),
                [line(28)]),
        ]);
      case HomeDesign.icons:
        return row([
          for (var i = 0; i < 3; i++)
            captioned(SizedBox.square(dimension: 32, child: icon(i)), [
              line(32),
              const SizedBox(height: 3),
              line(32, color: ui.progress),
            ]),
        ]);
      case HomeDesign.stack:
        return Center(
          child: SizedBox(
            width: 34 + 3 * 21,
            child: Stack(
              children: [
                for (var i = 0; i < 4; i++)
                  Positioned(
                      left: i * 21, top: 2, bottom: 2, width: 34, child: cover(i)),
              ],
            ),
          ),
        );
      case HomeDesign.list:
        return Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (var i = 0; i < 3; i++)
              Row(
                children: [
                  SizedBox.square(dimension: 14, child: icon(i)),
                  const SizedBox(width: 6),
                  Expanded(child: line(double.infinity)),
                ],
              ),
          ],
        );
      case HomeDesign.banner:
        return Center(
          child: Container(
            width: 84,
            height: 32,
            padding: const EdgeInsets.all(6),
            decoration:
                BoxDecoration(color: kScrim, borderRadius: ui.roundSm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(36, color: kOnScrim),
                const Spacer(),
                line(44, color: ui.progress),
              ],
            ),
          ),
        );
      case HomeDesign.badges:
        return Center(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < 8; i++)
                Icon(Icons.emoji_events, size: 20, color: ui.accentGames),
            ],
          ),
        );
      case HomeDesign.pictures ||
            HomeDesign.tiles ||
            HomeDesign.grid ||
            HomeDesign.image ||
            HomeDesign.text:
        return row([for (var i = 0; i < 3; i++) blank()]);
    }
  }
}
