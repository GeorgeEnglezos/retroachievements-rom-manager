import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_card.dart';

/// A [UiCard] whose header is the toggle: tapping the title row folds the blurb
/// and body away. The card's own padding lives inside the tap target, so a
/// collapsed card is clickable edge to edge instead of only on the text.
class UiCollapsibleCard extends StatefulWidget {
  final String title;

  /// Grey text beside the title ("25 folders in D:\Roms").
  final String? note;
  final String description;
  final Widget child;
  final double padding;

  const UiCollapsibleCard({
    super.key,
    required this.title,
    required this.description,
    required this.child,
    this.note,
    this.padding = 20,
  });

  @override
  State<UiCollapsibleCard> createState() => _UiCollapsibleCardState();
}

class _UiCollapsibleCardState extends State<UiCollapsibleCard> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final pad = widget.padding;
    return UiCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // GestureDetector, not InkWell: no hover highlight or splash wanted.
          UiFocusZoom(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              // Plain header like every other card title; the boxed chevron
              // marks it as the toggle.
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    pad, pad - 2, pad - 2, _expanded ? 0 : pad - 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: widget.title,
                            style: ui.body.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (widget.note != null) ...[
                            const TextSpan(text: '   '),
                            TextSpan(
                              text: widget.note,
                              style: ui.body
                                  .copyWith(fontSize: 13, color: ui.muted),
                            ),
                          ],
                        ]),
                      ),
                    ),
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: ui.surfaceAlt,
                        borderRadius: ui.roundMd,
                      ),
                      child: Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                        color: ui.text,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 6, pad, pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.description,
                    style: ui.body.copyWith(
                      fontSize: 13,
                      height: 18 / 13,
                      color: ui.muted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  widget.child,
                ],
              ),
            ),
        ],
      ),
    );
  }
}
