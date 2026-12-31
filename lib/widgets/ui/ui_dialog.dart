import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// The one dialog frame: title at the left, a close ✕ at the right, the
/// [child] content, then [actions] right-aligned, under a line when the content
/// scrolls beneath them. An 8px surface card behind a hairline, flat. Show it with `showDialog(builder: (_) => UiDialog(...))`.
class UiDialog extends StatefulWidget {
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
  State<UiDialog> createState() => _UiDialogState();
}

class _UiDialogState extends State<UiDialog> {
  bool _scrolls = false;

  bool _measured(ScrollMetricsNotification n) {
    final scrolls = n.depth == 0 && n.metrics.maxScrollExtent > 0;
    if (n.depth == 0 && scrolls != _scrolls) setState(() => _scrolls = scrolls);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final actions = widget.actions;
    final close = widget.onClose ?? () => Navigator.of(context).maybePop();
    return Dialog(
      // A phone has no width to spare.
      insetPadding: context.hasSideMenuLayout
          ? null
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: ui.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: ui.roundLg,
        side: BorderSide(color: ui.hairline, width: ui.borderWidth),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.width),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              // The cross itself, not its button, ends where the content does.
              padding: EdgeInsets.fromLTRB(
                  22, 14, 22 - (context.controlHeight - 18) / 2, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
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
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: _measured,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
                  child: DefaultTextStyle.merge(
                    style: ui.body.copyWith(height: 20 / 14),
                    child: widget.child,
                  ),
                ),
              ),
            ),
            Container(
              decoration: _scrolls && actions.isNotEmpty
                  ? BoxDecoration(
                      border: Border(top: BorderSide(color: ui.hairline)))
                  : null,
              padding: EdgeInsets.fromLTRB(
                  22, _scrolls ? 14 : 20, 22, actions.isEmpty ? 0 : 20),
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
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: SizedBox.square(
            dimension: context.controlHeight,
            child: Icon(Icons.close, size: 18, color: ui.text),
          ),
        ),
      ),
    );
  }
}
