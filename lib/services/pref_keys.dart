/// Central registry of SharedPreferences keys used by screens/widgets, and of
/// any key read from more than one file. A mistyped key silently returns null
/// instead of erroring, so cross-file keys must live here exactly once.
/// Keys used by a single service stay private constants in that service.
abstract final class PrefKeys {
  // RA credentials + avatar (read by settings, home, game detail).
  static const raUsername = 'ra_username';
  // Legacy plaintext location of the API key. The key now lives in
  // SecretStore (see credentials.dart, which migrates it on first read) and
  // this pref is never written again. SecretStore also reuses this string as
  // its own key name, including on the SharedPreferences fallback path.
  static const raApiKey = 'ra_api_key';
  // ScreenScraper sign-in, SecretStore's own key names (screenscraper.dart).
  static const screenScraperUser = 'screenscraper_user';
  static const screenScraperPassword = 'screenscraper_password';

  /// What SecretStore holds. These are prefs only where it had to fall back,
  /// and a backup must never carry them.
  static const secrets = {raApiKey, screenScraperUser, screenScraperPassword};

  static const raAvatarVersion = 'ra_avatar_version';
  // RA's canonical UserPic path (/UserPic/Name.png). The media host is
  // case-sensitive, so we persist the authoritative path rather than rebuild it
  // from the (possibly wrong-case) typed username.
  static const raAvatarPath = 'ra_avatar_path';

  // Kinds of artwork to download and the site for each, JSON (art_choices.dart).
  static const artworkChoices = 'artwork_choices';

  // Order in which a game's pictures are tried (game_art.dart). Once only for
  // shortcuts, hence the name.
  static const shortcutArtOrder = 'shortcut_art_order';

  // The chdman program the user chose (disc_tools.dart).
  static const chdmanPath = 'chdman_path';

  // Where the user's own Switch keys file is (switch_keys.dart). Only the path.
  static const switchKeysPath = 'switch_keys_path';

  // The library's folders (owned by library_folders.dart), and the single one
  // it had up to 0.1.0, only read while there is no list yet.
  static const libraryFolders = 'library_folders';
  static const lastFolder = 'last_folder';

  // Cleaning vs play surface (owned by app_mode.dart).
  static const appMode = 'app_mode';

  // What clicking a ROM does: details dialog or launch (owned by rom_tap.dart).
  static const romTapAction = 'rom_tap_action';

  // Set once the first-run wizard completes or is skipped. Unset = show it.
  static const setupDone = 'setup_done';

  // Release version the user dismissed in the update banner (owned by
  // update_check.dart). The banner stays hidden until something newer ships.
  static const skippedRelease = 'skipped_release';

  // Android RetroArch core picked per console, JSON, and the consoles whose
  // core the user said works (both owned by retroarch_cores.dart).
  static const retroArchCores = 'retroarch_cores';
  static const retroArchCoresWorking = 'retroarch_cores_working';

  // Screen-level view preferences.
  static const homeSort = 'home_sort';
  static const homeCombineSystems = 'home_combine_systems';
  static const folderSort = 'folder_sort';
  static const folderSortAsc = 'folder_sort_asc';
  static const folderGridView = 'folder_grid_view';
  // Grid tile size (max cross-axis extent, px) for the folder game grid.
  static const folderGridSize = 'folder_grid_size';
  // Desktop side menu shrunk to icons with Ctrl+B (owned by side_menu.dart).
  static const sideMenuHidden = 'side_menu_hidden';
  // Games grid filter side bar hidden with Ctrl+Alt+B (filter_panel_pref.dart).
  static const filterPanelHidden = 'filter_panel_hidden';
  // Play-mode listing settings, one JSON blob (see play_view.dart).
  static const playView = 'play_view';
  static const cleaningView = 'cleaning_view';

  // Games dismissed from Home's mastery/beat spotlight banners (owned by
  // ignored_candidates.dart), a list of member keys.
  static const homeIgnoredSpotlights = 'home_ignored_spotlights';

  // The Home the user arranged, JSON (owned by home_layout.dart). Unset = the
  // standard one.
  static const homeLayout = 'home_layout';

  // When each game was last started from the app (launch_history.dart).
  static const launchHistory = 'launch_history';

  // Games the elimination game has judged (owned by cull_store.dart).
  static const cullDecided = 'cull_decided';

  // Named collections of games (owned by playlist_store.dart).
  static const playlists = 'playlists';

  // Systems pinned to the top of the Library grid (owned by
  // favorite_systems.dart).
  static const favoriteSystems = 'favorite_systems';

  // RA game ids from the last successful Want to Play sync (owned by
  // want_to_play_store.dart). Pure cache of RA state, re-fetched every sync.
  static const raWantToPlayIds = 'ra_want_to_play_ids';
}
