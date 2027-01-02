import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../models/folder_stats.dart' show groupedCount;
import '../../services/favorite_systems.dart';
import '../../services/game_art.dart' show GamePicture;
import '../../services/home_content.dart';
import '../../services/home_layout.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../filter_helpers.dart';
import '../phone_header.dart';
import '../positioned_menu.dart';
import '../ui/ui_button.dart';
import '../ui/ui_check_row.dart';
import '../ui/ui_chip.dart';
import '../ui/ui_dialog.dart';
import '../ui/ui_dropdown.dart';
import '../ui/ui_focusable.dart';
import '../ui/ui_section_title.dart';
import 'home_controls.dart';
import 'home_section.dart';

/// Lets the user set which games the own row [section] shows, how they are
/// ordered and what it is called: a window on the desktop, a page on a phone.
/// [adding] words the button for a row that is not on Home yet. Null on
/// cancel.
Future<HomeSection?> editHomeRow(
  BuildContext context,
  HomeContent content,
  HomeActions actions,
  HomeSection section, {
  bool adding = false,
}) {
  final editor =
      _RowEditor(content: content, actions: actions, section: section, adding: adding);
  return context.hasSideMenuLayout
      ? showDialog<HomeSection>(context: context, builder: (_) => editor)
      : Navigator.of(context).push(MaterialPageRoute<HomeSection>(
          fullscreenDialog: true, builder: (_) => editor));
}

/// The systems [r] can be set to: each one of the library, then chosen ones
/// that are gone, so they can be taken out.
List<_Option> _systemOptions(HomeContent content, HomeRules r) {
  final found = content.systemsOf(r);
  bool of(HomeSystem s, String value) => s.paths.any((path) =>
      path == value ||
      FavoriteSystems.nameOf(path) == FavoriteSystems.nameOf(value));
  return [
    for (final s in content.systems)
      (
        label: s.name,
        on: found.contains(s),
        toggled: r.copyWith(
          systems: found.contains(s)
              ? {...r.systems.where((v) => !of(s, v))}
              : {...r.systems, ...s.paths},
        ),
      ),
    for (final v in r.systems)
      if (!found.any((s) => of(s, v)))
        (
          label: p.basename(v),
          on: true,
          toggled: r.copyWith(systems: withoutSet(r.systems, v)),
        ),
  ];
}

/// Lets the user tick the systems of [rules]; none ticked means all. Gives
/// the rules as they are when the window closes.
Future<HomeRules> chooseHomeSystems(
    BuildContext context, HomeContent content, HomeRules rules) async {
  var r = rules;
  await showDialog<void>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, redraw) => UiDialog(
        title: HomeEditStrings.ruleSystem,
        actions: [
          UiButton(
            label: HomeEditStrings.done,
            onPressed: () => Navigator.of(dialog).pop(),
          ),
        ],
        child: Column(
          children: [
            for (final o in _systemOptions(content, r))
              UiCheckRow(
                value: o.on,
                title: o.label,
                onChanged: (_) => redraw(() => r = o.toggled),
              ),
          ],
        ),
      ),
    ),
  );
  return r;
}

enum _Rule { system, progress, genre, tags, playlist }

/// One value of a rule: its name, whether it is chosen, and the rules with
/// that turned around.
typedef _Option = ({String label, bool on, HomeRules toggled});

class _RowEditor extends StatefulWidget {
  final HomeContent content;
  final HomeActions actions;
  final HomeSection section;
  final bool adding;

  const _RowEditor({
    required this.content,
    required this.actions,
    required this.section,
    required this.adding,
  });

  @override
  State<_RowEditor> createState() => _RowEditorState();
}

class _RowEditorState extends State<_RowEditor> {
  late HomeRules _rules = widget.section.rules ?? const HomeRules();
  late GamePicture? _picture = widget.section.picture;
  late bool _includeAll = widget.section.includeAll;

  /// The row with what is set here so far.
  HomeSection get _section => widget.section.copyWith(
      rules: _rules, picture: () => _picture, includeAll: _includeAll);

  // The rules that have a field, in the order they were added.
  late final _shown = [
    for (final rule in _Rule.values)
      if (_options(rule).any((o) => o.on)) rule,
  ];

  // The name follows the rules until the user writes one.
  late bool _typed =
      widget.section.title != null && widget.section.title != _suggested;
  late final _name =
      TextEditingController(text: widget.section.title ?? _suggested);

  @override
  void initState() {
    super.initState();
    // Worked out from the rules as they are now, before any change.
    _shown;
    _typed;
    _name;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  static String _ruleName(_Rule rule) => switch (rule) {
        _Rule.system => HomeEditStrings.ruleSystem,
        _Rule.progress => FilterStrings.progressSection,
        _Rule.genre => FilterStrings.genreSection,
        _Rule.tags => FilterStrings.tagsSection,
        _Rule.playlist => HomeEditStrings.playlist,
      };

  /// What [rule] can be set to: the values some game in this library has,
  /// then chosen ones that none has any more, so they can be taken out.
  List<_Option> _options(_Rule rule) {
    final r = _rules;
    List<_Option> texts(List<String> known, Set<String> chosen,
            HomeRules Function(Set<String>) set,
            [String Function(String)? label]) =>
        [
          for (final v in {...known, ...chosen})
            (
              label: known.contains(v) ? (label ?? (v) => v)(v) : p.basename(v),
              on: chosen.contains(v),
              toggled: set(toggleSet(chosen, v)),
            ),
        ];
    switch (rule) {
      case _Rule.system:
        return _systemOptions(widget.content, r);
      case _Rule.progress:
        return [
          for (final state in widget.content.progressStates)
            (
              label: progressLabel(state),
              on: r.progress.contains(state),
              toggled: r.copyWith(progress: toggleSet(r.progress, state)),
            ),
        ];
      case _Rule.genre:
        return texts(widget.content.genres, r.genres,
            (v) => r.copyWith(genres: v));
      case _Rule.tags:
        return texts(
            widget.content.tags, r.tags, (v) => r.copyWith(tags: v));
      case _Rule.playlist:
        final lists = widget.content.filledPlaylists;
        return texts(
          [for (final pl in lists) pl.id],
          r.playlists,
          (v) => r.copyWith(playlists: v),
          (id) => lists.firstWhere((pl) => pl.id == id).name,
        );
    }
  }

  String get _suggested {
    final chosen = [
      for (final rule in _Rule.values)
        for (final o in _options(rule))
          if (o.on) o.label,
    ];
    return chosen.isEmpty
        ? HomeEditStrings.rowDefaultName
        : chosen.join(CommonStrings.listSep);
  }

  String get _title =>
      _name.text.trim().isEmpty ? _suggested : _name.text.trim();

  void _set(HomeRules rules) => setState(() {
        _rules = rules;
        if (!_typed) _name.text = _suggested;
      });

  void _save() =>
      Navigator.of(context).pop(_section.copyWith(title: () => _title));

  Future<void> _pick(_Rule rule) => showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, redraw) => UiDialog(
            title: _ruleName(rule),
            actions: [
              UiButton(
                label: HomeEditStrings.done,
                onPressed: () => Navigator.of(dialog).pop(),
              ),
            ],
            child: Column(
              children: [
                for (final o in _options(rule))
                  UiCheckRow(
                    value: o.on,
                    title: o.label,
                    onChanged: (_) {
                      _set(o.toggled);
                      redraw(() {});
                    },
                  ),
              ],
            ),
          ),
        ),
      );

  Future<void> _addRule(BuildContext button) async {
    final box = button.findRenderObject() as RenderBox;
    final rule = await showPositionedMenu<_Rule>(
      context,
      box.localToGlobal(box.size.bottomLeft(Offset.zero)),
      [
        for (final rule in _free)
          PopupMenuItem(
            value: rule,
            child: UiFocusZoom(child: Text(_ruleName(rule))),
          ),
      ],
    );
    if (rule == null || !mounted) return;
    setState(() => _shown.add(rule));
    await _pick(rule);
  }

  /// The rules not added yet that some game here could match.
  List<_Rule> get _free => [
        for (final rule in _Rule.values)
          if (!_shown.contains(rule) && _options(rule).isNotEmpty) rule,
      ];

  void _removeRule(_Rule rule) {
    _shown.remove(rule);
    _set(switch (rule) {
      _Rule.system => _rules.copyWith(systems: const {}),
      _Rule.progress => _rules.copyWith(progress: const {}),
      _Rule.genre => _rules.copyWith(genres: const {}),
      _Rule.tags => _rules.copyWith(tags: const {}),
      _Rule.playlist => _rules.copyWith(playlists: const {}),
    });
  }

  static String _orderName(HomeRowOrder order) => switch (order) {
        HomeRowOrder.name => HomeEditStrings.orderName,
        HomeRowOrder.players => HomeEditStrings.orderPlayers,
        HomeRowOrder.lastPlayed => HomeEditStrings.orderLastPlayed,
        HomeRowOrder.progress => HomeEditStrings.orderProgress,
        HomeRowOrder.achievements => HomeEditStrings.orderAchievements,
        HomeRowOrder.random => HomeEditStrings.orderRandom,
        HomeRowOrder.mostPlayed => HomeEditStrings.orderMostPlayed,
        HomeRowOrder.added => HomeEditStrings.orderAdded,
      };

  List<Widget> _form(BuildContext context, {required bool lines}) {
    final ui = context.ui;
    final line = Container(height: 1, color: ui.hairline);
    // The orders by achievements say nothing in a library without any, and
    // the ones by play nothing before a game was started from here.
    final played = widget.content.mostPlayed.isNotEmpty;
    final orders = [
      for (final order in HomeRowOrder.values)
        if (order == _rules.order ||
            switch (order) {
              HomeRowOrder.name || HomeRowOrder.random => true,
              HomeRowOrder.mostPlayed => played,
              HomeRowOrder.added => widget.content.recentlyAdded.isNotEmpty,
              HomeRowOrder.lastPlayed =>
                played || widget.content.progressStates.isNotEmpty,
              _ => widget.content.progressStates.isNotEmpty,
            })
          order,
    ];
    final counts = {0, 4, 6, 8, 10, 12, 16, 20, 30, _rules.count ?? 0}.toList()
      ..sort();
    return [
      _Field(
        label: HomeEditStrings.rowName,
        child: TextField(
          controller: _name,
          onChanged: (text) => setState(() => _typed = text.trim().isNotEmpty),
        ),
      ),
      if (lines) line,
      for (final rule in _shown)
        _Field(
          label: _ruleName(rule),
          child: Row(
            children: [
              Expanded(
                child: _Values(
                  name: _ruleName(rule),
                  chosen: [
                    for (final o in _options(rule))
                      if (o.on) o,
                  ],
                  onOpen: () => _pick(rule),
                  onRemove: (o) => _set(o.toggled),
                ),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: HomeEditStrings.removeRule,
                child: UiFocusable(
                  onPressed: () => _removeRule(rule),
                  borderRadius: ui.roundMd,
                  flourish: FocusFlourish.none,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _removeRule(rule),
                    child: SizedBox.square(
                      dimension: context.controlHeight,
                      child: Icon(Icons.close, size: 18, color: ui.text),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: Builder(
          builder: (button) => UiButton(
            label: HomeEditStrings.addRule,
            icon: Icons.add,
            variant: UiButtonVariant.secondary,
            onPressed: _free.isEmpty ? null : () => _addRule(button),
          ),
        ),
      ),
      if (lines) line,
      _Field(
        label: HomeEditStrings.order,
        child: UiDropdown<HomeRowOrder>(
          value: _rules.order,
          expand: true,
          items: [
            for (final order in orders)
              (value: order, label: _orderName(order)),
          ],
          onChanged: (order) => _set(_rules.copyWith(order: order)),
        ),
      ),
      _Field(
        label: HomeEditStrings.howMany,
        child: UiDropdown<int>(
          value: _rules.count ?? 0,
          expand: true,
          items: [
            for (final n in counts)
              (
                value: n,
                label: n == 0
                    ? HomeEditStrings.asManyAsFit
                    : HomeEditStrings.games(n)
              ),
          ],
          onChanged: (n) =>
              _set(_rules.copyWith(count: () => n == 0 ? null : n)),
        ),
      ),
      HomePictureField(
        value: _picture,
        pictures: homeLibraryPictures(widget.content),
        onChanged: (type) => setState(() => _picture = type),
      ),
      if (widget.content.mixed)
        HomeSwitchRow(
          label: HomeEditStrings.includeAll,
          value: _includeAll,
          onChanged: (on) => setState(() => _includeAll = on),
        ),
    ];
  }

  /// The row as Home would draw it, [height] tall, or at its own height on a
  /// phone.
  Widget _preview(int found, {double? height}) {
    final section = _section;
    return found == 0
        ? HomeNote(HomeEditStrings.noMatch, height: height ?? 120)
        : SizedBox(
            height: height,
            child: ExcludeFocus(
              child: IgnorePointer(
                child: HomeSectionBody(
                  section: section,
                  content: widget.content,
                  layout: HomeLayout(sections: [section]),
                  actions: widget.actions,
                ),
              ),
            ),
          );
  }

  static List<Widget> _spaced(List<Widget> children, double gap) => [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) SizedBox(height: gap),
          child,
        ],
      ];

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final found = widget.content.matching(_rules, all: _includeAll).length;
    final count = Text(
      HomeEditStrings.matches(groupedCount(found)),
      style: ui.body.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
    );
    if (!context.hasSideMenuLayout) {
      return Scaffold(
        backgroundColor: ui.background,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: ui.surface,
              child: PhoneHeader(
                title: HomeEditStrings.ownRowShort,
                onBack: () => Navigator.of(context).pop(),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: UiButton(
                      label: widget.adding
                          ? HomeEditStrings.add
                          : HomeEditStrings.save,
                      height: 36,
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _spaced([
                        ..._form(context, lines: false),
                        Container(height: 1, color: ui.hairline),
                        count,
                      ], 14),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Rows of covers slide out to the screen's edge.
                  Padding(
                    padding: EdgeInsets.symmetric(
                        horizontal:
                            found == 0 || _padded(widget.section) ? 16 : 0),
                    child: _preview(found),
                  ),
                ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _spaced(_form(context, lines: true), 16),
    );
    final preview = Container(
      padding: const EdgeInsets.all(18),
      decoration:
          BoxDecoration(color: ui.background, borderRadius: ui.roundLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              count,
              Text(HomeEditStrings.previewHint,
                  style: ui.body.copyWith(fontSize: 13, color: ui.muted)),
            ],
          ),
          const SizedBox(height: 14),
          UiSectionTitle(_title),
          const SizedBox(height: 10),
          _preview(found, height: 372),
        ],
      ),
    );
    return UiDialog(
      title: HomeEditStrings.ownRow,
      width: 1130,
      actions: [
        UiButton(
          label: HomeEditStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        UiButton(
          label:
              widget.adding ? HomeEditStrings.addToHome : HomeEditStrings.save,
          onPressed: _save,
        ),
      ],
      child: LayoutBuilder(
        // Side by side where both have room, as in a narrow window they
        // would each be too small to use.
        builder: (context, c) => c.maxWidth < 760
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [form, const SizedBox(height: 16), preview],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 430, child: form),
                  const SizedBox(width: 26),
                  Expanded(child: preview),
                ],
              ),
      ),
    );
  }

  /// Whether a phone draws this design inside the page's padding.
  static bool _padded(HomeSection s) =>
      s.design == HomeDesign.stack || s.design == HomeDesign.list;
}

/// A bold label over what it names.
class _Field extends StatelessWidget {
  final String label;
  final Widget child;
  const _Field({required this.label, required this.child});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: context.ui.body
                  .copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          child,
        ],
      );
}

/// A rule's chosen values as chips in a field. Clicking the field opens the
/// list of all its values; a chip's cross takes that value out.
class _Values extends StatelessWidget {
  final String name;
  final List<_Option> chosen;
  final VoidCallback onOpen;
  final ValueChanged<_Option> onRemove;

  const _Values({
    required this.name,
    required this.chosen,
    required this.onOpen,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Semantics(
      button: true,
      label: name,
      child: UiFocusable(
        onPressed: onOpen,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpen,
          child: Container(
            constraints: BoxConstraints(minHeight: context.controlHeight + 4),
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
            decoration: BoxDecoration(
              color: ui.surface,
              borderRadius: ui.roundMd,
              border: Border.all(color: ui.border, width: ui.borderWidth),
            ),
            child: Row(
              children: [
                Expanded(
                  child: chosen.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Text(HomeEditStrings.chooseValues,
                              style: ui.body.copyWith(color: ui.muted)),
                        )
                      : Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final o in chosen)
                              UiChip(
                                  label: o.label, onRemove: () => onRemove(o)),
                          ],
                        ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.keyboard_arrow_down, size: 18, color: ui.text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
