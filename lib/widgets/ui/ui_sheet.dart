import 'package:material_ui/material_ui.dart';

import '../../theme/ui_tokens.dart';
import '../phone_header.dart';
import 'ui_focusable.dart';
import '../../strings.dart';

/// Opens a [UiSheet] (or any widget) from the bottom edge, the phone
/// counterpart of a dialog or a menu.
Future<T?> showUiSheet<T>(BuildContext context, WidgetBuilder builder) {
  final ui = context.ui;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: ui.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      side: BorderSide(color: ui.hairline),
    ),
    builder: builder,
  );
}

/// A bottom sheet's frame: grab handle, optional title row with a close
/// button, the scrolling [child], and a [footer] that stays in sight.
class UiSheet extends StatelessWidget {
  final String? title;

  /// Sits between the title and the close button (Clear all).
  final Widget? action;
  final Widget child;
  final Widget? footer;

  const UiSheet({
    super.key,
    this.title,
    this.action,
    required this.child,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return SafeArea(
      top: false,
      child: Padding(
        // Lifts the sheet over the keyboard.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 8, bottom: 4),
                decoration: BoxDecoration(
                  color: ui.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            if (title != null)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 0, 4, 4),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: ui.hairline)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.body.copyWith(
                            fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                    ),
                    ?action,
                    PhoneIconButton(
                      icon: Icons.close,
                      size: 20,
                      tooltip: CommonStrings.close,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            Flexible(child: SingleChildScrollView(child: child)),
            if (footer != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: ui.hairline)),
                ),
                child: footer,
              ),
          ],
        ),
      ),
    );
  }
}

/// One 48px line in a sheet or a phone page's action list: icon, then the
/// full label.
class UiActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final bool selected;

  const UiActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final ink = onTap == null ? ui.muted : color ?? ui.text;
    return Semantics(
      button: true,
      selected: selected,
      child: UiFocusZoom(
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: selected ? ui.surfaceAlt : null,
            child: Row(
              children: [
                Icon(icon, size: 20, color: ink),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: ui.body.copyWith(
                      color: ink,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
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
