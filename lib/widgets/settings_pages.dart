import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import 'app_shell.dart' show kSettingsDest, shellNavigate;

/// The pages of Settings, in the order its list shows them.
enum SettingsPage {
  accounts(Icons.person_outline, SettingsStrings.accountsTitle,
      SettingsStrings.accountsAbout, SettingsStrings.accountsIntro),
  library(Icons.folder_outlined, SettingsStrings.libraryPage,
      SettingsStrings.libraryAbout, SettingsStrings.libraryIntro),
  artwork(Icons.image_outlined, SettingsStrings.artworkPage,
      SettingsStrings.artworkAbout, SettingsStrings.artworkIntro),
  modes(Icons.desktop_windows_outlined, SettingsStrings.modesPage,
      SettingsStrings.modesAbout, AppearanceStrings.modeHelp),
  look(Icons.palette_outlined, SettingsStrings.lookPage,
      SettingsStrings.lookAbout, SettingsStrings.lookIntro),
  systems(Icons.sports_esports_outlined, SettingsStrings.systems,
      SettingsStrings.systemsAbout, SettingsStrings.systemsIntro),
  data(Icons.storage_outlined, SettingsStrings.dataTitle,
      SettingsStrings.dataAbout, SettingsStrings.dataIntro);

  const SettingsPage(this.icon, this.label, this.about, this.intro);
  final IconData icon;
  final String label;

  /// The line under the name in the list, and the one over the open page.
  final String about, intro;
}

/// The open page. Null is the list on a phone, and the first page where the
/// list has room beside one.
final ValueNotifier<SettingsPage?> settingsPageListenable = ValueNotifier(null);

/// Goes to [page] of Settings from anywhere under the shell.
void openSettingsPage(SettingsPage page) {
  settingsPageListenable.value = page;
  shellNavigate?.call(kSettingsDest);
}
