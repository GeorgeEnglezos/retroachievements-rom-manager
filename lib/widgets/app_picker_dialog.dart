import 'package:material_ui/material_ui.dart';

import '../services/android_emulators.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';

/// Android app picker: lists installed launchable apps (known emulators first)
/// and returns the chosen one, or null on cancel. Android-only.
Future<InstalledApp?> showAppPickerDialog(BuildContext context) {
  return showDialog<InstalledApp>(
    context: context,
    builder: (_) => const _AppPickerDialog(),
  );
}

class _AppPickerDialog extends StatefulWidget {
  const _AppPickerDialog();

  @override
  State<_AppPickerDialog> createState() => _AppPickerDialogState();
}

class _AppPickerDialogState extends State<_AppPickerDialog> {
  List<InstalledApp>? _apps;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final apps = await AndroidEmulators.installedApps();
    if (mounted) setState(() => _apps = apps);
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    final ui = context.ui;
    return UiDialog(
      title: SettingsStrings.appPickerTitle,
      actions: [
        UiButton(
          label: SettingsStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
      ],
      // A plain column: the dialog already scrolls its content.
      child: apps == null
          ? const SizedBox(
              height: 80, child: Center(child: CircularProgressIndicator()))
          : apps.isEmpty
              ? const Text(SettingsStrings.noApps)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final app in apps)
                      UiFocusZoom(
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                              app.known
                                  ? Icons.videogame_asset
                                  : Icons.android,
                              color: ui.text),
                          title: Text(app.label),
                          subtitle: Text(app.package,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.pop(context, app),
                        ),
                      ),
                  ],
                ),
    );
  }
}
