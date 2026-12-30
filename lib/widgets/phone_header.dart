import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_focusable.dart';

/// The phone counterpart of PageHeader: 56px over a hairline, the page
/// [title] with an optional small line above it, [actions] on the right. A
/// pushed page passes [onBack] for the arrow. A phone on its side is short, so
/// a header that would only repeat the tab's name draws nothing there.
class PhoneHeader extends StatelessWidget {
  final String title;
  final String? eyebrow;
  final VoidCallback? onBack;
  final List<Widget> actions;

  const PhoneHeader({
    super.key,
    required this.title,
    this.eyebrow,
    this.onBack,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    if (context.isLandscapePhone && onBack == null && actions.isEmpty) {
      return const SizedBox.shrink();
    }
    final ui = context.ui;
    return SafeArea(
      bottom: false,
      child: Container(
        height: 56,
        padding: EdgeInsets.only(left: onBack == null ? 16 : 4, right: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: ui.hairline)),
        ),
        child: Row(
          children: [
            if (onBack != null) ...[
              PhoneIconButton(
                icon: Icons.arrow_back,
                tooltip: FolderStrings.backTooltip,
                onPressed: onBack,
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (eyebrow != null)
                    Text(
                      eyebrow!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(
                          fontSize: 12, height: 14 / 12, color: ui.muted),
                    ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.body.copyWith(
                      fontSize: 20,
                      height: 26 / 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
            for (final a in actions)
              Padding(padding: const EdgeInsets.only(left: 4), child: a),
          ],
        ),
      ),
    );
  }
}

/// A bare 44px icon button, the smallest comfortable touch target.
class PhoneIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final Color? color;

  const PhoneIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 22,
    this.color,
  });

  @override
  Widget build(BuildContext context) => UiFocusZoom(
    child: IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: size, color: color ?? context.ui.text),
    ),
  );
}

/// A phone list's group heading: the name with a short grey [note] after it.
class PhoneGroupTitle extends StatelessWidget {
  final String title;
  final String? note;

  const PhoneGroupTitle(this.title, {super.key, this.note});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text.rich(
        TextSpan(
          text: title,
          children: [
            if (note != null) ...[
              const TextSpan(text: '  '),
              TextSpan(
                text: note,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                  color: ui.muted,
                ),
              ),
            ],
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ui.body.copyWith(
            fontSize: 16, height: 22 / 16, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Grows the text fields and Material buttons under it to the 44px a thumb
/// needs; the app theme sizes them for a mouse. Sits over the whole app and
/// changes nothing on desktop.
class PhoneFormTheme extends StatelessWidget {
  final Widget child;
  const PhoneFormTheme({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (context.hasSideMenuLayout) return child;
    final theme = Theme.of(context);
    const size = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(44, 44)),
      visualDensity: VisualDensity.standard,
    );
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          visualDensity: VisualDensity.standard,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11.5,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: size.merge(theme.outlinedButtonTheme.style),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: size.merge(theme.filledButtonTheme.style),
        ),
        textButtonTheme: TextButtonThemeData(
          style: size.merge(theme.textButtonTheme.style),
        ),
      ),
      child: child,
    );
  }
}
