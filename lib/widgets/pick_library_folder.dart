import 'package:material_ui/material_ui.dart';

import '../services/library.dart';
import '../services/library_folders.dart';
import '../services/log_service.dart';
import '../services/move_library_folder.dart';
import '../strings.dart';
import 'pick_folder.dart';
import 'space_dialogs.dart' show mustWait;
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';

// Changing which folders the library is made of. Lives in widgets/ (not
// services/) because it drives UI: the system picker, a dialog and SnackBars.

void _say(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

/// Picks a folder that [others] don't already cover. Null when cancelled,
/// blocked on permissions or refused; the user is told why.
Future<String?> _pick(
    BuildContext context, String title, Iterable<String> others) async {
  final picked = await pickFolder(context, title: title);
  if (picked == null || !context.mounted) return null;
  if (folderClash(picked, others) case (final clash, final other)) {
    _say(context, LibraryFolderStrings.clash(clash, other));
    return null;
  }
  return picked;
}

/// Adds a folder the user picks to the library. Null when none was added.
Future<String?> addLibraryFolder(BuildContext context,
    {Library? library}) async {
  if (mustWait(context)) return null;
  final folders = await savedLibraryFolders();
  if (!context.mounted) return null;
  final picked = await _pick(context, WizardStrings.selectRomFolder, folders);
  if (picked == null) return null;
  LogService.info('LibraryFolders/add', picked);
  await saveLibraryFolders([...folders, picked]);
  await (library ?? Library.instance).refreshMissingSystems();
  return picked;
}

/// Asks where [folder] is now and takes everything known about its games
/// there.
Future<void> findLibraryFolder(BuildContext context, String folder,
    {Library? library}) async {
  if (mustWait(context)) return;
  final folders = await savedLibraryFolders();
  if (!context.mounted) return;
  final picked = await _pick(context, LibraryFolderStrings.findTitle(folder),
      folders.where((f) => f != folder));
  if (picked == null || picked == folder) return;
  if (await systemsAlsoIn(folder, picked, library: library) == 0) {
    if (context.mounted) _say(context, LibraryFolderStrings.otherFolder(folder));
    return;
  }
  // A scan may have started while the picker was open.
  if (!context.mounted || mustWait(context)) return;
  LogService.info('LibraryFolders/move', '$folder is now $picked');
  await moveLibraryFolder(folder, picked, library: library);
  if (context.mounted) _say(context, LibraryFolderStrings.found);
}

/// Takes [folder] out of the library, once the user agrees.
Future<void> removeLibraryFolder(
    BuildContext context, String folder, int games,
    {Library? library}) async {
  if (mustWait(context)) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => UiDialog(
      title: LibraryFolderStrings.removeTitle,
      actions: [
        UiButton(
          label: LibraryStrings.cancelButton,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(ctx, false),
        ),
        UiButton(
          label: LibraryStrings.removeButton,
          variant: UiButtonVariant.danger,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
      child: Text(LibraryFolderStrings.removeBody(folder, games)),
    ),
  );
  if (ok != true || !context.mounted || mustWait(context)) return;
  LogService.info('LibraryFolders/remove', folder);
  await saveLibraryFolders([
    for (final f in await savedLibraryFolders())
      if (f != folder) f,
  ]);
  await (library ?? Library.instance).refreshMissingSystems();
}
