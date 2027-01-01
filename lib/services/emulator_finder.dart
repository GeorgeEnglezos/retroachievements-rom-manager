import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'android_emulators.dart';
import 'emulator_catalog.dart';
import 'emulator_places.dart';
import 'emulator_store.dart';
import 'file_actions.dart';
import 'flatpak_host.dart';

/// A program recognised as an emulator, not yet added.
class FoundEmulator {
  final String kindId;
  final String exePath;
  final EmulatorSource source;

  const FoundEmulator(this.kindId, this.exePath,
      [this.source = EmulatorSource.folder]);
}

/// A [FoundEmulator] worth showing: either new, or the new home of [moved],
/// an added emulator whose saved exe is gone.
class EmulatorOffer {
  final FoundEmulator found;
  final String name;
  final Emulator? moved;

  /// An emulator of this kind is added, but its drive isn't connected.
  final bool savedDriveMissing;

  const EmulatorOffer(this.found, this.name,
      {this.moved, this.savedDriveMissing = false});

  /// Adds the emulator, or repoints [moved] so its systems keep working.
  Future<void> accept() => moved == null
      ? EmulatorStore.addEmulator(Emulator(
          id: '${DateTime.now().microsecondsSinceEpoch}-${found.kindId}',
          name: name,
          exePath: found.exePath,
          kindId: found.kindId,
        ))
      : EmulatorStore.updateEmulatorExe(moved!.id, found.exePath);
}

/// Every emulator in the usual places on this computer.
Future<List<FoundEmulator>> findInstalledEmulators() async => searchPlaces(
    await installedEmulatorPlaces(),
    timeLimit: const Duration(seconds: 5));

/// What of this device's emulators is worth offering: apps on Android,
/// programs in the usual places elsewhere.
Future<List<EmulatorOffer>> installedEmulatorOffers() async {
  final existing = await EmulatorStore.emulators();
  if (!Platform.isAndroid) {
    return offersFor(await findInstalledEmulators(), existing);
  }
  return [
    for (final app in emulatorsFromApps(await AndroidEmulators.installedApps(),
        existing: existing))
      EmulatorOffer(FoundEmulator(app.kindId, app.exePath), app.name),
  ];
}

/// Every emulator anywhere under [root], for portable installs.
Future<List<FoundEmulator>> findEmulators(Directory root) =>
    searchPlaces([EmulatorPlace(root.path, depth: null)]);

/// Emulators in [places], best copy of each kind first. Folders that can't be
/// read are skipped; running out of [timeLimit], or of [maxFiles] in one place,
/// keeps what was found.
Future<List<FoundEmulator>> searchPlaces(
  List<EmulatorPlace> places, {
  Duration? timeLimit,
  int maxFiles = 50000,
  Future<Map<String, String>> Function(List<String>) resolveShortcuts =
      FileActions.resolveShortcuts,
}) async {
  final clock = Stopwatch()..start();
  final hits = <FoundEmulator>[];
  final shortcuts = <String>[]; // .lnk paths, resolved in one go at the end

  search:
  for (final place in places) {
    var seen = 0;
    // Nearest folders first, so a limit cuts off the deepest ones.
    final queue = Queue.of([
      (Directory(inFlatpak ? sandboxPath(place.path) : place.path), 0),
    ]);
    walk:
    while (queue.isNotEmpty) {
      final (dir, level) = queue.removeFirst();
      final List<FileSystemEntity> entries;
      try {
        final listing = dir.list(followLinks: false).toList();
        entries = timeLimit == null
            ? await listing
            : await listing.timeout(timeLimit - clock.elapsed);
      } on FileSystemException {
        continue; // Not there, or not ours to read.
      } on TimeoutException {
        break search;
      }
      for (final entity in entries) {
        if (entity is Directory) {
          if (place.depth == null || level < place.depth!) {
            queue.add((entity, level + 1));
          }
          continue;
        }
        // ponytail: a flat file cap per place, so pointing the folder scan at
        // a whole drive still finishes. Raise it if real layouts hit it.
        if (++seen > maxFiles) break walk;
        final path = inFlatpak ? hostPath(entity.path) : entity.path;
        if (p.windows.extension(path).toLowerCase() == '.lnk') {
          shortcuts.add(path);
        } else {
          final kind = emulatorKindAt(path, place);
          // Flatpak and Snap programs are links; a dead one is no program.
          if (kind == null || (entity is Link && !await programExists(path))) {
            continue;
          }
          // A program kept among the shortcuts is just a program in a folder.
          hits.add(FoundEmulator(
              kind,
              path,
              place.source == EmulatorSource.shortcut
                  ? EmulatorSource.folder
                  : place.source));
        }
      }
    }
  }

  // Generic launchers (EmuDeck's shortcuts start powershell.exe) match no
  // kind, and a shortcut can outlive its program.
  if (shortcuts.isNotEmpty) {
    const place = EmulatorPlace('', source: EmulatorSource.shortcut);
    final targets = await resolveShortcuts(shortcuts);
    for (final target in targets.values.toSet()) {
      final kind = emulatorKindAt(target, place);
      if (kind != null && await exeState(target) == ExeState.present) {
        hits.add(FoundEmulator(kind, target, place.source));
      }
    }
  }
  return _bestFirst(hits);
}

/// Drops repeats of one program and sorts by kind, then best copy: one the
/// user has a shortcut to, 64-bit over 32-bit, then the shallowest, since an
/// install sits above its bundled or backed-up copies.
List<FoundEmulator> _bestFirst(List<FoundEmulator> hits) {
  final order = {
    for (final (i, kind) in EmulatorCatalog.kinds.indexed) kind.id: i,
  };
  int rank(FoundEmulator f) =>
      (f.source == EmulatorSource.shortcut ? 0 : 1000) +
      (p.windows.basename(f.exePath).contains('64') ? 0 : 100) +
      p.windows.split(f.exePath).length;
  final sorted = [...hits]..sort((a, b) {
      final byKind = order[a.kindId]!.compareTo(order[b.kindId]!);
      if (byKind != 0) return byKind;
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.exePath.compareTo(b.exePath);
    });
  final taken = <String>{};
  return [
    for (final f in sorted)
      if (taken.add('${f.kindId}|${_identity(f.exePath)}')) f,
  ];
}

/// What makes two paths the same install. Builds sharing a Windows folder
/// (PPSSPPWindows and PPSSPPWindows64) are one; a Linux folder of programs
/// holds separate ones, with links (/bin to /usr/bin) followed.
String _identity(String path) {
  if (p.windows.extension(path).toLowerCase() == '.exe') {
    return p.windows.normalize(p.windows.dirname(path)).toLowerCase();
  }
  try {
    return resolveProgram(path);
  } on IOException {
    return path;
  }
}

/// What to show for [found] given the emulators already added: programs in use
/// are left out, and an added one whose exe is gone gets the found path.
Future<List<EmulatorOffer>> offersFor(
  List<FoundEmulator> found,
  List<Emulator> existing, {
  Future<ExeState> Function(String) stateOf = exeState,
}) async {
  final states = {for (final e in existing) e: await stateOf(e.exePath)};
  final used = {
    for (final MapEntry(key: e, value: state) in states.entries)
      if (state == ExeState.present) '${e.kindId}|${_identity(e.exePath)}',
  };
  final open = [
    for (final f in found)
      if (!used.contains('${f.kindId}|${_identity(f.exePath)}')) f,
  ];
  Emulator? added(FoundEmulator f, ExeState state) => states.entries
      .where((e) => e.key.kindId == f.kindId && e.value == state)
      .firstOrNull
      ?.key;
  final offers = [
    for (final f in open)
      EmulatorOffer(
        f,
        _nameFor(f, found),
        moved: added(f, ExeState.missing),
        savedDriveMissing: added(f, ExeState.driveMissing) != null,
      ),
  ];
  return [
    ...offers.where((o) => o.moved != null),
    ...offers.where((o) => o.moved == null),
  ];
}

/// The kind's name, plus the folder when several copies need telling apart and
/// the folder says something new: "Dolphin (PrimeHack)".
String _nameFor(FoundEmulator f, List<FoundEmulator> all) {
  final name = EmulatorCatalog.kindById(f.kindId)?.name ?? f.kindId;
  final folder = p.windows.basename(p.windows.dirname(f.exePath));
  final alone = all.where((o) => o.kindId == f.kindId).length < 2;
  final plain = alone ||
      p.windows.extension(f.exePath).toLowerCase() != '.exe' ||
      folder.isEmpty ||
      folder.toLowerCase().contains(name.toLowerCase());
  return plain ? name : '$name ($folder)';
}

/// The [apps] we recognise as emulators, ready to hand to
/// [EmulatorStore.addEmulator]. One per catalog kind (phones often carry both
/// com.retroarch and com.retroarch.aarch64), kinds already in [existing]
/// skipped. The app's own label is kept as the name so the list matches what
/// the launcher shows.
List<Emulator> emulatorsFromApps(
  List<InstalledApp> apps, {
  List<Emulator> existing = const [],
}) {
  final taken = {for (final e in existing) e.kindId};
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final found = <Emulator>[];
  for (final app in apps) {
    final kindId = EmulatorCatalog.detectKindFromPackage(app.package);
    if (kindId == EmulatorCatalog.customKindId || !taken.add(kindId)) continue;
    found.add(Emulator(
      id: '$stamp-$kindId',
      name: app.label,
      exePath: app.package, // Android stores the package here, not a path.
      kindId: kindId,
    ));
  }
  return found;
}
