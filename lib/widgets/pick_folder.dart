import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/storage_permission.dart';
import '../strings.dart';

/// The system folder picker, titled [title]. Null when cancelled, when Android
/// still has to grant file access, or when the picker would not open; the user
/// is told about the last two.
Future<String?> pickFolder(BuildContext context, {required String title}) async {
  void say(String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // Android 11+ needs MANAGE_EXTERNAL_STORAGE for raw-path scans;
  // hasAccess() short-circuits true pre-Android-11 and on non-Android.
  if (Platform.isAndroid && !await StoragePermission.hasAccess()) {
    await StoragePermission.openSettings();
    say(WizardStrings.grantFilesAccess);
    return null;
  }
  try {
    // The replacement, pickDirectory, gives a content:// address on Android.
    // RARM has access to all files there and works with plain paths.
    // ignore: deprecated_member_use
    return await FilePicker.getDirectoryPath(dialogTitle: title);
  } catch (_) {
    say(SettingsStrings.folderPickerFailed);
    return null;
  }
}
