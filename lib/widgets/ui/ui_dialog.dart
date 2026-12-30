import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// The one dialog frame: title at the left, a 36px close ✕ at the right, the
/// [child] content, then [actions] right-aligned. An 8px surface card behind a
/// hairline, flat. Show it with `showDialog(builder: (_) => UiDialog(...))`.
class UiDialog extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;

  /// Called by the ✕. Defaults to popping the dialog's route.
  final VoidCallback? onClose;
  final double width;

  const UiDialog({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.onClose,
    this.width = 440,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final close = onClose ?? () => Navigator.of(context).maybePop();
    return Dialog(
      backgroundColor: ui.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: ui.roundLg,
        side: BorderSide(color: ui.hairline, width: ui.borderWidth),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 18, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: ui.body.copyWith(
                        fontSize: 18,
                        height: 24 / 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _CloseButton(onPressed: close),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
                child: DefaultTextStyle.merge(
                  style: ui.body.copyWith(height: 20 / 14),
                  child: child,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(22, 20, 22, actions.isEmpty ? 0 : 20),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _CloseButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: MaterialLocalizations.of(context).closeButtonTooltip,
      child: UiFocusable(
        onPressed: onPressed,
        borderRadius: ui.roundMd,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          onTap: onPressed,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: ui.surfaceAlt,
              borderRadius: ui.roundMd,
            ),
            child: Icon(Icons.close, size: 16, color: ui.text),
          ),
        ),
      ),
    );
  }
}
