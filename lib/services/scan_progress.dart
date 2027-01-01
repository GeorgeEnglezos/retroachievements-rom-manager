import 'package:flutter/foundation.dart';

import '../strings.dart';

/// App-scoped scan progress so the loading bar can render above every route
/// (home, folder view, …) while a background sweep keeps running. Runs publish
/// here through ScanRun; the bar widget only listens.
class ScanProgress extends ChangeNotifier {
  static final ScanProgress instance = ScanProgress._();
  ScanProgress._();

  bool running = false;
  bool cancelling = false;
  double? value; // null => indeterminate
  String label = '';
  // What the run is, when it isn't a library update.
  String? title;
  // Items done out of [total]; total is 0 while the count is unknown.
  int done = 0;
  int total = 0;
  VoidCallback? onCancel;

  /// Shows what else is waiting, for a run with a queue.
  VoidCallback? onOpen;

  /// The count for the shrunk menu, for a run whose bar doesn't show it.
  String? short;

  /// How the button that ends a run with a [title] is called.
  String stopLabel = ShellStrings.stop;

  /// That list is open. It tells the same as the bar, which would cover it.
  bool get listOpen => _listOpen;
  bool _listOpen = false;
  set listOpen(bool open) {
    _listOpen = open;
    notifyListeners();
  }

  /// The words on the button that ends the run.
  String get cancelLabel => title == null
      ? (cancelling ? ShellStrings.cancelling : ShellStrings.cancel)
      : (cancelling ? ShellStrings.stopping : stopLabel);

  void publish({
    required bool running,
    double? value,
    String label = '',
    String? title,
    int done = 0,
    int total = 0,
    VoidCallback? onCancel,
    VoidCallback? onOpen,
    String? short,
    String stopLabel = ShellStrings.stop,
  }) {
    if (!this.running && running) cancelling = false; // a new run starts clean
    this.running = running;
    this.value = value;
    this.label = label;
    this.title = title;
    this.done = done;
    this.total = total;
    this.onCancel = onCancel;
    this.onOpen = onOpen;
    this.short = short;
    this.stopLabel = stopLabel;
    notifyListeners();
  }

  /// Fires [onCancel] once and latches the bar into its cancelling state, so
  /// repeat presses do nothing and the label shows the press landed. The sweep
  /// still finishes the ROM it is on before it stops.
  void requestCancel() {
    if (cancelling || onCancel == null) return;
    cancelling = true;
    notifyListeners();
    onCancel!();
  }

  void stop() {
    running = false;
    cancelling = false;
    value = null;
    label = '';
    title = null;
    done = 0;
    total = 0;
    onCancel = null;
    onOpen = null;
    short = null;
    stopLabel = ShellStrings.stop;
    _listOpen = false;
    notifyListeners();
  }
}
