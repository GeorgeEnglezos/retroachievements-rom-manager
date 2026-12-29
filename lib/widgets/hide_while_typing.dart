import 'package:flutter/widgets.dart';

/// Drops [child] while the on-screen keyboard is up, so a floating button does
/// not cover the results. It reads the view itself: a Scaffold above has
/// already taken the keyboard out of MediaQuery.
class HideWhileTyping extends StatefulWidget {
  final Widget child;
  const HideWhileTyping({super.key, required this.child});

  @override
  State<HideWhileTyping> createState() => _HideWhileTypingState();
}

class _HideWhileTypingState extends State<HideWhileTyping>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() => setState(() {});

  @override
  Widget build(BuildContext context) => Visibility(
        visible: View.of(context).viewInsets.bottom == 0,
        child: widget.child,
      );
}
