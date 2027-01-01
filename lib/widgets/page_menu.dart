import 'package:material_ui/material_ui.dart';

import '../theme/ui_tokens.dart';
import 'ui/ui_focusable.dart';

/// One entry of a [PageMenuLayout]: an [icon], a [name] over a line [about]
/// it, and a [count] where there is something to count.
class PageMenuItem {
  final IconData icon;
  final String name;
  final String about;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  const PageMenuItem({
    required this.icon,
    required this.name,
    required this.about,
    required this.onTap,
    this.count,
    this.selected = false,
  });
}

/// A page with its own menu on a computer: [items] on a card at the left,
/// [more] on a second card under it, and the open one, [child], beside them.
/// A phone lists [PageMenuRow]s and opens one at a time.
class PageMenuLayout extends StatelessWidget {
  final List<PageMenuItem> items;
  final List<PageMenuItem> more;
  final Widget child;

  const PageMenuLayout({
    super.key,
    required this.items,
    required this.child,
    this.more = const [],
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final narrow = box.maxWidth < 900;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 29),
          SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: SizedBox(
              width: narrow ? 220 : 330,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _card(context, items, narrow),
                  if (more.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _card(context, more, narrow),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 28),
          Expanded(child: child),
        ],
      );
    },
  );

  Widget _card(BuildContext context, List<PageMenuItem> items, bool narrow) =>
      Container(
        decoration: pageMenuCard(context),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, item) in items.indexed)
              PageMenuRow(item, last: i == items.length - 1, short: narrow),
          ],
        ),
      );
}

/// The card both the menu and the lists beside it are on.
BoxDecoration pageMenuCard(BuildContext context) => BoxDecoration(
  color: context.ui.surface,
  borderRadius: context.ui.roundLg,
  border: Border.all(color: context.ui.hairline),
);

class PageMenuRow extends StatelessWidget {
  final PageMenuItem item;
  final bool last, phone, short;

  const PageMenuRow(
    this.item, {
    super.key,
    this.last = false,
    this.phone = false,
    this.short = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final count = item.count;
    return Semantics(
      button: true,
      selected: item.selected,
      child: UiFocusable(
        onPressed: item.onTap,
        borderRadius: ui.roundSm,
        flourish: FocusFlourish.none,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: item.onTap,
            child: Container(
              constraints: BoxConstraints(
                minHeight: phone
                    ? 72
                    : short
                    ? 44
                    : 60,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: phone ? 0 : 14,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: item.selected ? ui.surfaceAlt : null,
                border: last
                    ? null
                    : Border(bottom: BorderSide(color: ui.hairline)),
              ),
              child: Row(
                children: [
                  Icon(
                    item.icon,
                    size: 20,
                    color: item.selected ? ui.text : ui.muted,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: ui.body.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (!short)
                          Text(
                            item.about,
                            style: ui.body.copyWith(
                              fontSize: 13,
                              height: 18 / 13,
                              color: ui.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 12),
                    Text(
                      '$count',
                      style: ui.mono.copyWith(
                        fontWeight: count == 0
                            ? FontWeight.w400
                            : FontWeight.w700,
                        color: count == 0 ? ui.muted : ui.text,
                      ),
                    ),
                  ],
                  if (phone) ...[
                    const SizedBox(width: 12),
                    Icon(Icons.chevron_right, size: 18, color: ui.muted),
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

/// What is open, over what it is for. A phone's header has the [title].
class PageMenuHeading extends StatelessWidget {
  final String title;
  final String about;
  const PageMenuHeading({super.key, required this.title, required this.about});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (context.hasSideMenuLayout)
          Text(
            title,
            style: ui.body.copyWith(
              fontSize: 18,
              height: 24 / 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        Text(about, style: ui.body.copyWith(color: ui.muted)),
      ],
    );
  }
}
