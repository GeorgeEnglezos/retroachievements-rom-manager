import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/library_folder.dart';
import '../services/log_service.dart';
import '../services/pref_keys.dart';
import '../strings.dart';
import 'pick_folder.dart';

/// Prompts for a ROM folder, persists it, and publishes it to
/// [libraryFolderListenable]. Returns the picked path, or null if cancelled or
/// blocked on permissions. Lives in widgets/ (not services/) because it drives
/// UI: a system picker dialog and a SnackBar.
Future<String?> pickLibraryFolder(BuildContext context) async {
  final result = await pickFolder(context, title: WizardStrings.selectRomFolder);
  if (result == null) return null;
  LogService.info('LibraryFolder/pick', 'Selected root folder: $result');
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(PrefKeys.lastFolder, result);
  libraryFolderListenable.value = result;
  return result;
}
