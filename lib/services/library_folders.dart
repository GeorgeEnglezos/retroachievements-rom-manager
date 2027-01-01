import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../strings.dart';
import 'pref_keys.dart';
import 'scraper/rom_path_key.dart';

/// The folders the library is made of, in the order the user added them; each
/// holds one subfolder per system. Screens listen so a change applies
/// instantly (IndexedStack keeps them alive). Picking lives in
/// pick_library_folder.dart.
final ValueNotifier<List<String>> libraryFoldersListenable =
    ValueNotifier(const []);

/// The [romPathKey]s of the library folders that couldn't be reached when last
/// looked at (an unplugged drive). Kept up to date by
/// `Library.refreshMissingSystems`.
final ValueNotifier<Set<String>> offlineFoldersListenable =
    ValueNotifier(const {});

/// Reads the saved folders into [libraryFoldersListenable]. Call once at
/// startup before runApp so the first build uses the saved value.
Future<void> initLibraryFolders() async =>
    libraryFoldersListenable.value = await savedLibraryFolders();

Future<List<String>> savedLibraryFolders() async =>
    await chosenLibraryFolders() ?? const [];

/// The saved folders, or null while none was ever added. An empty list means
/// the user removed them all.
Future<List<String>?> chosenLibraryFolders() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getStringList(PrefKeys.libraryFolders);
  if (saved != null) return saved;
  // Up to 0.1.0 there was one; a backup from then still says so.
  final only = prefs.getString(PrefKeys.lastFolder);
  return only == null || only.isEmpty ? null : [only];
}

Future<void> saveLibraryFolders(List<String> folders) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(PrefKeys.libraryFolders, folders);
  libraryFoldersListenable.value = List.unmodifiable(folders);
}

/// The one of [folders] the system folder [systemPath] is in, or null.
String? libraryFolderOf(String systemPath, Iterable<String> folders) {
  final parent = romPathKey(p.dirname(systemPath));
  return folders.where((f) => romPathKey(f) == parent).firstOrNull;
}

/// The library folder [path] is somewhere in, for telling the user; its own
/// folder when it is in none.
String libraryFolderAround(String path) =>
    libraryFoldersListenable.value
        .where((f) => p.isWithin(f, path))
        .firstOrNull ??
    p.dirname(path);

/// [name] of the system at [systemPath], saying which library folder it is in
/// while there are several: two of them can each have an "snes".
String withPlace(String name, String systemPath) =>
    libraryFoldersListenable.value.length > 1
    ? WizardStrings.folderIn(name, p.dirname(systemPath))
    : name;

/// Whether [path], a game or a system folder, is in a library folder that
/// wasn't reachable when last looked at.
bool isOffline(String path) {
  final offline = offlineFoldersListenable.value;
  if (offline.isEmpty) return false;
  final key = romPathKey(path);
  return offline.any((folder) => p.isWithin(folder, key));
}

/// Why a folder can't join the library: its games would be listed twice.
enum FolderClash { same, inside, around }

/// How [folder] overlaps one of [folders], with the one it overlaps.
(FolderClash, String)? folderClash(String folder, Iterable<String> folders) {
  final key = romPathKey(folder);
  for (final other in folders) {
    final otherKey = romPathKey(other);
    if (key == otherKey) return (FolderClash.same, other);
    if (p.isWithin(otherKey, key)) return (FolderClash.inside, other);
    if (p.isWithin(key, otherKey)) return (FolderClash.around, other);
  }
  return null;
}
