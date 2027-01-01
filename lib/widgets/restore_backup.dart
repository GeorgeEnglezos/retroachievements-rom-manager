import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../services/backup_service.dart';
import '../services/log_service.dart';
import 'space_dialogs.dart' show mustWait;
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import '../strings.dart';

/// Confirms, asks for a backup zip and restores it, then blocks the UI until
/// the app is restarted. Used by Settings and the setup wizard. Lives in
/// widgets/ (not services/) because it drives dialogs and SnackBars.
Future<void> restoreBackup(BuildContext context) async {
  if (mustWait(context)) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => UiDialog(
      title: WizardStrings.restoreConfirmTitle,
      actions: [
        UiButton(
          label: ShellStrings.cancel,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(ctx, false),
        ),
        UiButton(
          label: WizardStrings.restoreButton,
          variant: UiButtonVariant.danger,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
      child: const Text(WizardStrings.restoreConfirmBody),
    ),
  );
  if (ok != true || !context.mounted) return;

  void toast(String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  try {
    final file = await FilePicker.pickFile(
      dialogTitle: WizardStrings.chooseBackupZip,
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    final path = file?.path;
    if (path == null) return; // cancelled
    await const BackupService().restore(path);
    if (!context.mounted) return;
    // Every in-memory store still holds the pre-restore data, and the next
    // save would write it back over the files just restored. Block the UI
    // until the app is restarted rather than trust a dismissable toast. Not a
    // UiDialog: its close button would be a way out.
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const AlertDialog(
        title: Text(WizardStrings.restoredTitle),
        content: Text(WizardStrings.restoredBody),
      ),
    );
  } on FormatException {
    toast(WizardStrings.notABackup);
  } catch (e) {
    LogService.error('Settings/restore', 'restore failed', err: e);
    toast(WizardStrings.restoreFailed);
  }
}
