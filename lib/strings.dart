// Every piece of text the app shows, in one place, grouped by tab and feature.
// Widgets reference these instead of writing string literals;
// test/tool/list_ui_strings_test.dart fails if a new literal slips into
// lib/screens or lib/widgets.

import 'services/library_folders.dart' show FolderClash;

/// Shared formatting: separators and value shapes used across tabs.
abstract final class CommonStrings {
  static const dotSep = ' · ';
  static const dotSepWide = '  ·  ';
  static const listSep = ', ';
  static const pathSep = ' / ';
  static const noValue = '-';
  static const close = 'Close';
  static const loading = '…';
  /// A name and its shortcut or detail, for a tooltip.
  static String withHint(String label, String hint) => '$label ($hint)';
  static String fraction(Object done, Object total) => '$done/$total';
  static String percent(num value) => '${value.round()}%';
  static String version(String version) => 'v$version';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// App shell: nav, side menu, update banner, scan progress bar.
abstract final class ShellStrings {
  // -- Nav
  static const navHome = 'Home';
  static const navLibrary = 'Library';
  static const navPlayNext = 'Play next';
  static const navCull = 'Cull';
  static const navStorage = 'Storage';
  static const navLogs = 'Logs';
  static const navSettings = 'Settings';
  static const navMore = 'More';
  static const logsHelp = 'What RARM did, for when something goes wrong';
  static const storageHelp =
      'What takes up space, tools that make files smaller, and a history of '
      'changes';
  static const cullHelp =
      'Go through your games one by one, and choose which to keep and which '
      'to trash';
  static const playNextHelp =
      'The games most people play on RetroAchievements, for each of your '
      'systems';
  static String shortcutLaunchFailed(String err) =>
      "Couldn't launch shortcut: $err";
  static String retryFailed(String err) => "Couldn't start the game: $err";
  static const author = 'by George Englezos';

  // -- Did the game start? (RetroArch core on Android)
  static const didItStartTitle = 'Did the game start?';
  static String coreMissing(String core) =>
      'A black screen usually means the $core core is not installed in '
      'RetroArch.';
  static const tryAnotherCore = 'Try another one:';
  static const installCore =
      'To install it, open RetroArch, then Load Core, Download a Core.';
  static const itWorked = 'It worked';
  static const tryAgain = 'Try again';

  // -- Side menu
  static const groupPlay = 'Play';
  static const groupMaintenance = 'Maintenance';
  static const shrinkMenuTooltip = 'Shrink menu to icons (Ctrl+B)';
  static const expandMenuTooltip = 'Expand menu (Ctrl+B)';
  static const updatingLibrary = 'Updating library';
  static String newFilesNotice(int n) =>
      '$n new ${n == 1 ? 'file' : 'files'} found since the last scan. ';
  static String versionOut(String version) => 'Version $version is out. ';
  static const getUpdate = 'Get update';
  static const skipVersionTooltip = 'Skip this version';

  // -- Update banner
  static String browserOpenFailed(String url) =>
      "Couldn't open your browser. The link is on your "
      'clipboard: $url';
  static const updateAvailable = 'UPDATE AVAILABLE';
  static const getUpdateButton = 'GET IT';
  static const hideUpdateTooltip = 'Hide until the next release';

  // -- Scan progress bar
  static const cancelling = 'Cancelling…';
  static const cancel = 'Cancel';
  static const stopping = 'Stopping…';
  static const stop = 'Stop';
  static const stopAll = 'Stop all';
  static const showList = 'Show list';
  static String runProgress(String title, int done, int total, String label) =>
      total > 0 ? '$title, $done of $total' : '$title\n$label';
}

/// Setup wizard, restore backup, pick library folder.
abstract final class WizardStrings {
  static const setupTitle = 'Set up RARM';
  // -- Wizard frame
  static const skipSetup = 'Skip setup';
  static const backButton = 'Back';
  static const continueButton = 'Continue';
  static const continueWithoutAccount = 'Continue without an account';
  static String addAndContinue(int n) => 'Add $n and continue';
  static const laterButton = 'Later';
  static const startScanButton = 'Start scan';
  static const stepWelcome = 'Welcome';
  static const stepAccounts = 'Accounts';
  static const stepLibrary = 'Library';
  static const stepEmulators = 'Emulators';
  static const stepStyle = 'Style';
  static const scan = 'Scan';
  static String stepOf(int step, int total) => 'Step $step of $total';
  static String stepOfNext(int step, int total, String next) =>
      '${stepOf(step, total)}, next: $next';
  static String stepSemantics(int step, int total, String name) =>
      'Step $step of $total, $name';

  // -- Welcome step
  static const welcomeTitle = 'Welcome to RARM';
  static const welcomeBody =
      'RARM scans your ROM folders and looks each game up on '
      'RetroAchievements. It shows which games you are close to mastering and '
      'which ones you could delete.';
  static const welcomeSetupCovers =
      'Setup takes about two minutes. You sign in, add your library folder and '
      'emulators, pick a look and run the first scan.';
  static const welcomeRestoreHint =
      'Moving from another device? Restore a backup instead.';
  static const restoreFromBackupButton = 'Restore from backup';

  // -- Style step
  static const styleTitle = 'Pick a style';
  static const modeLabel = 'Mode';
  static const modeNote =
      'Cleaning shows every tool. Kiosk is browse and play only.';
  static const themeLabel = 'Theme';
  static const uiScaleLabel = 'UI scale';
  static const uiScaleNote = 'You can change all of this later in Settings.';

  // -- Credentials step
  static const credentialsRejected =
      "Couldn't sign in. Check the username and key.";
  static const accountsTitle = 'Your accounts';
  static const accountsBody =
      'RetroAchievements has the achievements and your progress. Without an '
      'account, RARM still lists and starts your games.';
  static const getApiKeyButton = 'Get my API key';
  static const apiKeyLabel = 'Web API key';

  // -- Emulators step
  static const emulatorsTitle = 'Your emulators';
  static const emulatorsBody =
      'RARM starts each game in an emulator and picks a fitting one for each '
      'system.';
  static const emulatorsTick = 'Continue adds the ticked ones.';
  static const emulatorsAdded = 'Already added';
  static const emulatorsFound = 'Found on this device';
  static const emulatorsSearching = 'Looking for emulators…';
  static const emulatorsNote =
      'You can add more later in Settings, under Systems.';

  // -- Folder step
  static const autoDetect = 'Auto-detect';
  static const folderTitle = 'Your library';
  static const folderBody =
      'One subfolder per system. Untick the folders you do not want scanned.';
  static const noSubfolders = 'No subfolders found in that folder.';
  static String folderIn(String name, String folder) => '$name in $folder';
  static const foldersHeading = 'Folders';
  static String foldersSummary(int found, int scanned) =>
      '$found found, $scanned will be scanned';
  static const folderColumn = 'Folder';
  static const consoleColumn = 'Console';
  static const excludedFolder = 'Excluded, not scanned';
  static const counting = 'counting…';
  static String romCount(int count) => '$count ROM${count == 1 ? '' : 's'}';

  // -- First scan step
  static const readyTitle = 'Ready for the first scan';
  static String readyBody(List<String> folders) =>
      'RARM now reads every file in '
      '${folders.length == 1 ? folders.single : 'your library folders'}, works out '
      'which game it is and looks it up on RetroAchievements. On a large '
      'library this can take a while.';
  static String readyWithoutAccount(List<String> folders) =>
      'RARM now lists every game in '
      '${folders.length == 1 ? folders.single : 'your library folders'}. To see '
      'achievements, sign in to RetroAchievements in Settings and update your '
      'library.';
  static const readyCovers =
      'If games are missing covers, RARM then asks whether to look for them '
      'online.';
  static const readyDuration =
      'You can keep using the app while it runs. Progress shows in the side '
      'menu, where you can cancel at any time.';
  static const readyDurationPhone =
      'You can keep using the app while it runs. Progress shows at the bottom '
      'of the screen, where you can cancel at any time.';

  // -- Restore backup
  static const restoreConfirmTitle = 'Restore from backup?';
  static const restoreConfirmBody =
      'This replaces everything you have now: scan results, imported '
      'metadata, cached artwork and settings. Your RetroAchievements API '
      'key is not in a backup, so the one you have now is kept. Restart '
      'the app afterwards.';
  static const restoreButton = 'Restore';
  static const chooseBackupZip = 'Choose a backup zip';
  static const restoredTitle = 'Restored';
  static const restoredBody =
      'Close and reopen the app to load the backup. Using '
      'it before then can overwrite what was just restored.';
  static const notABackup = 'That zip is not a RARM backup.';
  static const restoreFailed =
      'Restore failed. See the log for details.';

  // -- Pick library folder
  static const grantFilesAccess =
      'Grant "All files access", then tap Pick folder again.';
  static const selectRomFolder = 'Select ROM folder';
}

/// Home: dashboard, big picture, unlock history, dashboard stats.
abstract final class HomeStrings {
  // -- Dashboard
  static String wontSuggest(String title) =>
      'Won\'t suggest "$title" here again';
  static const undo = 'Undo';
  static const emptyTitle = 'Your dashboard fills up as you play';
  static const emptyBody =
      'Add a library folder and run a scan on the Library tab. Games you '
      'have progress on show up here, closest to mastery first.';
  static const goToLibrary = 'Go to Library';

  // -- Couch home
  static const title = 'Home';
  static String summary({
    required String games,
    required int systems,
    required String? size,
    required String achievements,
  }) =>
      '$games games in $systems ${systems == 1 ? 'system' : 'systems'}'
      '${_after(size)}. $achievements achievements earned.';
  static String phoneSummary({
    required String games,
    required int systems,
    required String? size,
  }) =>
      '$games games in $systems ${systems == 1 ? 'system' : 'systems'}'
      '${_after(size)}';
  static const libraryEmpty = 'Your library fills up as you play.';
  static const rowJumpBackIn = 'Jump back in';
  static const rowClosestToMastery = 'Closest to mastery';
  static const rowPopularUnplayed = 'Popular and unplayed';
  static const mastery = 'Closest to mastery';
  static const closestToBeat = 'Closest to beat';

  // -- Couch hero
  static const notInterested = 'Not interested, show next';
  static const moreTooltip = 'More';
  static const gameActionsTooltip = 'Game actions';
  static const play = 'Play';
  static const details = 'Details';
  static String players(String count) => '$count players';

  // -- Console browser
  static const nothingHere = 'Nothing here yet.';
  static String gameCount(int count) =>
      '$count '
      '${count == 1 ? 'game' : 'games'}';

  // -- Unlock history
  static const unlocksLoadFailed = "Couldn't load unlocks.";
  static const noUnlocks =
      'No recent unlocks yet. Earn achievements and they show up '
      'here.';
  static const recentUnlocks = 'Recent unlocks';
  static String unlockLine(String game, DateTime? date) {
    return date == null ? game : '$game, ${dayTime(date)}';
  }

  /// The day and the time, as the lists of Home say when something was.
  static String dayTime(DateTime date) {
    final d = date.toLocal(); // RA dates parse as UTC
    return '${_months[d.month - 1]} ${d.day}, '
        '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
  }

  // -- Dashboard stats
  static const statGames = 'Games';
  static const statMastered = 'Mastered';
  static const statAchievements = 'Achievements earned';
  static const statLibrarySize = 'Library size';
  static const statSystems = 'Systems';
}

/// Arranging Home.
abstract final class HomeEditStrings {
  static const edit = 'Edit Home';
  static const editing = 'Editing Home';
  static const hint =
      'Drag a section to move it. Pull an edge or a corner to resize it.';
  static const phoneHint = 'Drag to move. Tap the dots to change one.';
  static const startOver = 'Presets';
  static const addSection = 'Add section';
  static const done = 'Done';
  static const undo = 'Undo';
  static String removed(String title) => 'Removed "$title"';
  static const replaced = 'Your Home was replaced';
  static const export = 'Export';
  static const exportTip = 'Save this Home as a file, to share it or keep it';
  static const import = 'Import';
  static const importTip = 'Use a Home that was saved as a file';
  static const importHome = 'Import a Home';
  static const exportDialog = 'Save this Home';
  static const exportFile = 'rarm-home.json';
  static const importDialog = 'Choose a Home file';
  static String exported(String where) => 'Your Home was saved: $where';
  static const exportFailed = 'Your Home could not be saved';
  static const importBad = 'This file is not a Home from RARM';
  static const importFailed = 'This file could not be opened';
  static String imported(int missing) => switch (missing) {
        0 => replaced,
        1 => '$replaced. 1 of its games is not in your library.',
        _ => '$replaced. $missing of its games are not in your library.',
      };

  // -- Sections
  static const pinned = 'Pinned game';
  static const playlist = 'Playlist';
  static const systems = 'My systems';
  static const randomPicks = 'Random picks';
  static const numbers = 'My numbers';
  static const pinnedAbout = 'One game you choose';
  static const playlistAbout = 'The games in this playlist';
  static const systemsAbout =
      'Your favorite systems, then the ones with the most games';
  static const jumpBackInAbout = 'Games you started, the latest first';
  static const closestToBeatAbout = 'Started games you have not beaten yet';
  static const closestToMasteryAbout =
      'Started games, the fewest achievements left first';
  static const popularAbout =
      'Games many people play on RetroAchievements and you have not started';
  static const randomAbout = 'Other games from your library every day';
  static const unlocksAbout = 'Your latest achievements';
  static const numbersAbout = 'Achievements, mastered and beaten games';
  static const ownRow = 'Your own row of games';
  static const ownRowAbout = 'Games that match rules you set';
  static const gameGrid = 'Grid of games';
  static const gameGridAbout = 'Games you choose, from any system';
  static const mostPlayed = 'Most played';
  static const mostPlayedAbout = 'The games you started most often from RARM';
  static const sessions = 'Recent sessions';
  static const sessionsAbout = 'The games you started from RARM, the latest first';
  static const startFirst = 'Start a game from RARM and it shows up here';
  static String started(int n) => n == 1 ? 'Started once' : 'Started $n times';
  static const groupOne = 'One game';
  static const groupSeveral = 'Several games';
  static const groupMore = 'More';
  static const lastPlayedGame = 'Last played';
  static const lastPlayedAbout = 'The game you played last';
  static const oneBeatAbout = 'The started game nearest to beaten';
  static const oneMasteryAbout = 'The started game with the fewest achievements left';
  static const popularGame = 'Popular and unplayed game';
  static const onePopularAbout =
      'One game many people play on RetroAchievements and you have not started';
  static const surprise = 'Surprise me';
  static const surpriseAbout = 'A random game, and another one when you ask';
  static const pickAnother = 'Pick another';
  static const surpriseSystems = 'Systems';
  static const skipFinished = 'Leave out finished games';
  static const includeFinished = 'Include finished games';
  static const recentlyAdded = 'Recently added';
  static const recentlyAddedAbout = 'The newest games in your library';
  static const scanFirst = 'Scan your library and new games show up here';
  static String addedWhen(String when, {required bool on}) =>
      on ? 'Added on $when' : 'Added $when';
  static const ownPictureAbout = 'A picture of your own';
  static const changePicture = 'Change picture';
  static const pictureDialog = 'Choose a picture';
  static const pictureBad = 'This file is not a picture that can be shown';
  static const pictureGone = 'This picture cannot be shown. Choose another one.';
  static const fillSpace = 'Fill the space';
  static const showWhole = 'Show it whole';
  static const text = 'Text';
  static const textAbout = 'A heading and a few lines you write';
  static const textSample =
      'Finish the two games I started, then pick a new one.';
  static const changeText = 'Change text';
  static const textHeading = 'Heading';
  static const textSize = 'Text size';
  static const textSmall = 'Small';
  static const textMedium = 'Medium';
  static const textLarge = 'Large';
  static const textLeft = 'Left';
  static const textCentre = 'Centre';
  static const showCard = 'Show card';
  static const gridEmpty = 'No games in this grid yet';
  static const needsAccount = 'Needs a RetroAchievements account.';
  static String about(String about, String needs) => '$about. $needs';
  static const emptyNow = 'Nothing to show right now, so Home leaves it out.';
  static String gone(String title) => '$title is not in your library right now';
  static const nothing = 'Your Home has nothing to show';
  static const nothingBody =
      'Add sections with Edit Home, or pick one of the presets there.';

  // -- Designs
  static const designBanner = 'One game';
  static const designGrid = 'Grid';
  static const picture = 'Picture';
  static const pictureAuto = 'Automatic';
  static const pictureSame = 'Same as the grid';
  static const pictureBoxArt = 'Box art';
  static const pictureBox3d = '3D box';
  static const pictureMedia = 'Cartridge or disc';
  static const pictureScreenshot = 'Screenshot';
  static const pictureTitleScreen = 'Title screen';
  static const pictureLogo = 'Logo';
  static const pictureFanArt = 'Fan art';
  static const pictureIcon = 'RetroAchievements';
  static const noneForGame = 'none for this game';
  static const noneForGames = 'none for these games';
  static const noneInLibrary = 'none in your library';
  static String missing(String kind, String why) => '$kind ($why)';
  static const showProgress = 'Show progress';
  static const hideProgress = 'Hide progress';
  static const showButtons = 'Show buttons';
  static const hideButtons = 'Hide buttons';
  static const includeAll = 'Include games without achievements';
  static const leaveOutOthers = 'Leave out games without achievements';
  static const columns = 'Columns';
  static const rows = 'Rows';
  static const fewerColumns = 'Fewer columns';
  static const moreColumns = 'More columns';
  static const fewerRows = 'Fewer rows';
  static const moreRows = 'More rows';
  static const designCovers = 'Covers';
  static const designNamedCovers = 'Covers with names';
  static const designIcons = 'Progress';
  static const designStack = 'Stack';
  static const designList = 'List';
  static const designBadges = 'Badges';
  static const designPictures = 'Pictures';
  static const designTiles = 'Numbers';
  static const changeDesign = 'Change design';
  static const width = 'Width';
  static const height = 'Height';
  static const showTitle = 'Show title';
  static const hideTitle = 'Hide title';
  static const narrower = 'Narrower';
  static const wider = 'Wider';
  static const shorter = 'Shorter';
  static const taller = 'Taller';
  static String size(int w, int h) => '$w wide, $h tall';
  static const resizeTooltip = 'Pull to resize';
  static const fullWidth = 'Full width';
  static const rename = 'Rename';
  static const remove = 'Remove';
  static const removeFromHome = 'Remove from Home';
  static const options = 'Change this section';
  static const moveUp = 'Move up';
  static const moveDown = 'Move down';
  static const chooseGame = 'Choose game';
  static const changeGames = 'Change games';
  static const dragTooltip =
      'Drag to move, or press Alt and an arrow key. '
      'Alt, Shift and an arrow key resize it.';

  // -- Header
  static const header = 'Header';
  static const headerPicture = 'Picture';
  static const headerPlain = 'Plain';
  static const headerNone = 'Hidden';
  static const showHeader = 'Show header';
  static const choosePicture = 'Choose picture';
  static const lineUnder = 'Under the title';
  static const lineLibrary = 'Games';
  static const lineMastered = 'Mastered';
  static String mastered(int n) => '$n ${n == 1 ? 'game' : 'games'} mastered';
  static String library(String games, int systems) =>
      '$games games in $systems ${systems == 1 ? 'system' : 'systems'}';
  static String lastAchievement(String console, String when) =>
      '$console, last achievement $when';
  static String lastPlayed(String console, String when) =>
      '$console, last played $when';
  static const today = 'today';
  static const yesterday = 'yesterday';
  static String on(DateTime d, {required bool year}) =>
      '${_months[d.month - 1]} ${d.day}${year ? ', ${d.year}' : ''}';

  // -- Windows
  static const titleHint = 'Title';
  static const save = 'Save';
  static const cancel = 'Cancel';
  static const gamePictureTitle = 'Choose a game for its picture';
  static const searchGames = 'Search your games';
  static const noGames = 'No game with that name';
  static const addTitle = 'Add a section';

  // -- Your own row
  static const ownRowShort = 'Your own row';
  static const rowName = 'Name';
  static const rowDefaultName = 'My games';
  static const ruleSystem = 'System';
  static const addRule = 'Add a rule';
  static const removeRule = 'Remove this rule';
  static const chooseValues = 'Choose';
  static const order = 'Order';
  static const orderName = 'Name';
  static const orderPlayers = 'Most players first';
  static const orderLastPlayed = 'Last played first';
  static const orderProgress = 'Closest to done first';
  static const orderAchievements = 'Most achievements first';
  static const orderRandom = 'Random, new every day';
  static const orderMostPlayed = 'Most played first';
  static const orderAdded = 'Recently added first';

  // -- Grid of games
  static const gridShort = 'Grid of games';
  static const addGame = 'Add a game';
  static const chooseGames = 'Choose games';
  static String cellsFree(int n) =>
      n == 1 ? '1 cell is free' : '$n cells are free';
  static String addGames(int n) => switch (n) {
        0 => 'Add games',
        1 => 'Add 1 game',
        _ => 'Add $n games',
      };
  static String dontFit(int n) => n == 1
      ? "1 game doesn't fit. Add rows or columns to show it."
      : "$n games don't fit. Add rows or columns to show them.";
  static const gridHint =
      'Click a cell to choose a game. Drag a game onto another cell to swap them.';
  static const gridTouchHint =
      'Tap a cell to choose a game. Hold a game and drag it onto another cell to swap them.';
  static String cellEmpty(int n) => 'Cell $n, empty';
  static String cellGame(int n, String name) => 'Cell $n, $name';
  static const cellChange = 'Change game';
  static const cellRemove = 'Remove from the grid';
  static const cellLeft = 'Move left';
  static const cellRight = 'Move right';
  static const notInLibrary = 'Not in your library right now';
  static const howMany = 'How many';
  static const asManyAsFit = 'As many as fit';
  static String matches(String n) =>
      n == '1' ? '1 game matches' : '$n games match';
  static const previewHint = 'This is how the row looks on Home';
  static const noMatch = 'No games match these rules';
  static const addToHome = 'Add to Home';
  static const add = 'Add';

  // -- Ready-made Homes
  static const chooserTitle = 'Choose a preset';
  static const chooserBody =
      'Shown with your own games. You can change every part later.';
  static const keep = 'Keep my Home';
  static const standard = 'Use the standard Home';
  static String use(String name) => 'Use $name';
  static const shelf = 'My shelf';
  static const shelfAbout =
      'Systems, playlists and a pinned game. Works without an account.';
  static const nowPlaying = 'Now playing';
  static const nowPlayingAbout = 'One big game and the ones you played last.';
  static const trophies = 'Trophy hunter';
  static const trophiesAbout =
      'Achievements first, close to the standard Home.';
  static const icons = 'Icon wall';
  static const iconsAbout = 'A wall of your games, your favorites first.';
  static const consoles = 'Console shelves';
  static const consolesAbout = 'One row for each of your main systems.';
  static const oneConsole = 'One console';
  static const oneConsoleAbout =
      'All about your first favorite system, or your biggest one.';
  static const surprisePreset = 'Pick for me';
  static const surprisePresetAbout =
      'A random game, and more ideas next to it.';
  static const diary = 'Play diary';
  static const diaryAbout =
      'What you play most, your last sessions and your newest games.';
  static const collectionTitle = 'My collection';
  static const newestTitle = 'Newest';
  static const alphabetTitle = 'From A to Z';
  static const shelfTitle = 'My shelf';
  static const trophiesTitle = 'Trophy cabinet';
  static const nextGame = 'My next game';
  static const almostThere = 'Almost there';
  static const latestBadges = 'Latest badges';

  // -- Numbers and lists
  static const numAchievements = 'Achievements earned';
  static const numMastered = 'Games mastered';
  static const numBeaten = 'Games beaten';
  static const numPoints = 'Points';
  static const numAchievementsShort = 'Achievements';
  static const numMasteredShort = 'Mastered';
  static const numBeatenShort = 'Beaten';
  static String games(int n) => '$n ${n == 1 ? 'game' : 'games'}';
  static String points(int n) => '$n ${n == 1 ? 'point' : 'points'}';
  static const seeAll = 'See all';
}

/// Play Next tab.
abstract final class PlayNextStrings {
  static const emptyMessage =
      'No games with achievements yet. Update your library first.';
  static const subtitle =
      'Pick a system to see its most played games on RetroAchievements';
  static String topByPlayers(int n) => 'Top $n by players';
  static String gameCount(String count, int n) =>
      '$count ${n == 1 ? 'game' : 'games'}';
  static const footnote =
      'Only games matched on RetroAchievements are counted. Folders without '
      'a known console are under Other.';
  static const players = 'players';
}

/// Library tab: systems list, folder cards, search.
abstract final class LibraryStrings {
  // -- Toolbar
  static const scanHealthTooltip =
      'See how many files were found and matched, and save a report';
  static const allGames = 'All games';
  static const sortFoldersTooltip = 'Sort folders';
  static const pickFolderButton = 'Pick folder';

  // -- Sections
  static const shortcutsSection = 'Shortcuts';
  static const favoritesSection = 'Favorites';
  static const systems = 'Systems';
  static const noRetroAchievements = 'No RetroAchievements';

  // -- Grid
  static const pickFolderPrompt = 'Pick a folder to browse subfolders.';
  static String folderCount(int count, {int away = 0}) =>
      away > 0
      ? '${count - away} of $count connected'
      : count == 1
      ? '1 folder'
      : '$count folders';
  static String gameCount(int count) => '$count ${count == 1 ? 'game' : 'games'}';

  // -- Folder card
  static const notScannedYet = 'Not scanned yet';
  static const withAchievements = 'With achievements';

  // -- System menu
  static const removeFromFavorites = 'Remove from favorites';
  static const favorite = 'Favorite';
  static String ignoreFolder(String name) => 'Ignore "$name"';
  static String ignoringFolder(String name) =>
      'Ignoring "$name". Manage the list in Settings.';
  static const undo = 'Undo';

  // -- Playlist menu
  static const rename = 'Rename';
  static const delete = 'Delete';
  static const renamePlaylistTitle = 'Rename playlist';
  static const cancelButton = 'Cancel';
  static const saveButton = 'Save';

  // -- Refresh
  static String newFilesFound(int n) =>
      '$n new file${n == 1 ? '' : 's'} found since the last scan.';
  static const fetchAction = 'Look up';
  static String notScannedOffline(List<String> folders) =>
      'Not scanned, because RARM can\'t find '
      '${folders.length == 1 ? 'this folder' : 'these folders'}: '
      '${folders.join(', ')}';
  static const notConnected = 'Not connected';
  static String notConnectedGames(int games) =>
      '$notConnected, ${gameCount(games)}';
  static const notConnectedTooltip =
      "The library folder this game is in can't be found right now";
  static String refreshedFolders(int added, int removed) =>
      'folders +$added / −$removed';
  static String refreshedFiles(int added, int removed) =>
      'files +$added / −$removed';
  static String refreshed(List<String> parts) =>
      'Refreshed: ${parts.join('  ·  ')}';

  // -- Remove missing systems
  static const noMissingSystems = 'No missing systems to remove.';
  static String removeMissingTitle(int count) =>
      'Remove $count missing system${count == 1 ? '' : 's'}?';
  static String removeMissingBody(List<String> missing) =>
      'These folders are not on disk right now:\n\n'
      '${missing.join('\n')}\n\n'
      'RARM will delete their scan results.';
  static const removeButton = 'Remove';
  static String removedMissing(int count) =>
      'Removed $count missing system${count == 1 ? '' : 's'}.';

  // -- Scan all
  static const noSubfolders = 'No subfolders to scan.';
  static const raListsRefreshed = 'Game lists updated';
  static const noFoldersMatchScope =
      'There are no folders like that to update.';
  static String scanAllProgress(
    int index,
    int count,
    String folder,
    int checked,
    int total,
  ) =>
      'System $index/$count: $folder  •  '
      '${total == 0 ? '$checked' : '$checked/$total'}';
  static String skippedEntry(String folder, String reason) =>
      '$folder ($reason)';
  static String skippedSystems(List<String> skipped) =>
      'Skipped ${skipped.length} '
      'system${skipped.length == 1 ? '' : 's'}: '
      '${skipped.take(3).join(', ')}'
      '${skipped.length > 3 ? '…' : ''}';
  static const listedWithoutAccount =
      'Your games are listed. Sign in to RetroAchievements in Settings to see '
      'their achievements.';
  static String setUpdates(int n, String sample) =>
      '$n game${n == 1 ? '' : 's'} got new achievements: '
      '$sample${n > 3 ? '…' : ''}';

  // -- Search
  static const searchHint = 'Search games…';
  static const excludeHint = 'Exclude results containing… (Enter to add)';
  static const excludeWords = 'Exclude words';
  static const excludeHintPhone = 'Word to leave out';
  static const searchOptions = 'Search options';
  static String gamesFound(int games) => '${_n(games, 'game')} found';
  static const flatListTooltip = 'Flat list';
  static const groupedListTooltip = 'Grouped list';
  static const refreshResultsTooltip = 'Refresh results';
  static String nothingFound(String query) => 'Nothing found for "$query"';
  static String searchSystemSubtitle(String name, int count) =>
      '$name · $count ${count == 1 ? 'game' : 'games'}';
  static String excludedFiles(int count) =>
      'Excluded $count file${count == 1 ? '' : 's'}';
  static String searchSummary(String query, int systems, int games) =>
      '${systems + games} result${systems + games == 1 ? '' : 's'} for '
      '"$query": ${_n(systems, 'system')}, ${_n(games, 'game')}';
  static String excludeTag(String term) => 'Not "$term"';
  static String resultCount(int n) => _n(n, 'result');
  static const progressSynced = 'Progress synced';

  // -- Desktop library (header, toolbar, sections, cards)
  static String summary(String games, int systems, String? size) =>
      '$games games in ${_n(systems, 'system')}${_after(size)}';
  static const sortFolders = 'Sort folders';
  static const scanHealth = 'Scan health';
  static const playlistsNote = 'Playlists';
  static String systemCount(int n) => _n(n, 'system');
  static String systemsNote(int n) =>
      '${_n(n, 'system')}. Each bar counts the games with achievements '
      'out of all games in the folder.';
  static String unsupportedNote(int n) =>
      '${_n(n, 'folder')}, nothing to earn here';
  static const noAchievementsToEarn = 'No achievements to earn';
  static String actionsFor(String name) => 'Actions for $name';

  static String _n(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
  static String syncProgressFailed(Object e) => "Couldn't update your progress: $e";
}

/// Importing other apps' artwork: Settings, setup, and after a scan.
abstract final class ArtworkStrings {
  static const sectionTitle = 'Artwork import';
  static const foundTitle = 'Artwork found';
  static const explainer =
      'Fills in missing covers and details. RetroAchievements data stays '
      'first, except for covers you pick yourself.';
  static const fromDevice = 'From this device';
  static const fromInternet = 'From the internet';
  static const search = 'Search this device';
  static const searchHelp =
      'Looks for covers and details that other apps, like ES-DE, LaunchBox or '
      'RetroArch, already saved on this device. You then choose what to '
      'import. Nothing is downloaded.';
  static const searchAbout = [
    'RARM looks in the usual folders of other apps for covers and game details '
        'they already saved on this device: ES-DE, LaunchBox, Pegasus, '
        'RetroArch, Skraper, Skyscraper, ARRM and Batocera.',
    'Then it lists the apps it found something from, and you choose which to '
        'import.',
    'Searching changes nothing and downloads nothing.',
  ];
  static const searchStart = 'Search';
  static const cancel = 'Cancel';
  static const searchAgain = 'Search again';
  static const chooseFolder = 'Choose folder';
  static const chooseFolderHelp =
      'For artwork that is somewhere else, such as a folder copied from a '
      'Batocera or RetroPie device. Pick the folder, and RARM lists what it '
      'finds in it for your games.';
  static const folderDialog = 'Select the folder the artwork app keeps its data in';
  static const searching = 'Looking for artwork and details…';
  static const importing = 'Importing…';
  static const skip = 'Skip';
  static const needsScan =
      'Scan your library first, so RARM knows which games to look for.';
  static const nothingFound =
      'Found nothing for your games. If an app keeps its data somewhere else, '
      'choose its folder.';
  static String nothingInFolder(String folder) =>
      'Found nothing for your games in $folder.';
  static const searchFailed = 'The search failed. The Logs tab has the details.';
  static const importedAll = 'Imported';
  static const importedWhere =
      'You can see them in your library and on each game\'s page, where '
      'RetroAchievements has none of its own.';
  static String importFrom(List<String> apps) => switch (apps) {
        [] => 'Import',
        [final app] => 'Import from $app',
        _ => 'Import from ${apps.length} ticked apps',
      };

  /// What was found, for how many of the library's games.
  static String contents(
      {required int pictures,
      required int details,
      required int games,
      required int systems,
      bool imported = false}) {
    final what = [
      if (pictures > 0) 'pictures for ${_count(pictures, 'game')}',
      if (details > 0) 'details for ${_count(details, 'game')}',
    ];
    final found = what.isEmpty
        ? 'titles for ${_count(games, 'game')}'
        : what.join(' and ');
    final text = '$found, in ${_count(systems, 'system')}';
    return imported ? 'Imported $text. $importedWhere' : 'Found $text';
  }

  static String imported(int games) =>
      'Imported artwork and details for ${_count(games, 'game')}.';

  // -- Download from ScreenScraper and TheGamesDB
  static const theGamesDb = 'TheGamesDB';
  static const screenScraper = 'ScreenScraper';
  static const optional = 'Optional, for covers';
  static const signIn = 'Sign in';
  static const signOut = 'Sign out';
  static const signedIn = 'Signed in';
  static const signInAgain =
      'ScreenScraper refused your sign-in. Sign in again.';
  static const notConnected = 'Not connected. Sign in under Accounts to use it.';
  static const refusedHere =
      'It refused your sign-in. Sign in again under Accounts.';
  static const noSignIn = 'No sign-in needed.';
  // How a game's missing pictures are referred to: "3 games miss one".
  static const one = 'one';
  static const them = 'them';
  static const it = 'it';
  static const connected = 'Connected.';
  static String connectedToday(int? left) => left == null
      ? connected
      : '$connected ${_count(left, 'lookup')} left today.';

  static const signInAbout =
      'Kept encrypted on this device and sent only to ScreenScraper.';
  static const signInAboutPlain =
      'Kept on this device, not encrypted, and sent only to ScreenScraper.';
  static const username = 'Username';
  static const password = 'Password';
  static const createAccount = 'Create a free account';
  static const createAccountUrl =
      'https://www.screenscraper.fr/membreinscription.php';
  static const createAccountFailed = "Couldn't open the browser.";
  static const wrongSignIn =
      "ScreenScraper doesn't know this username and password.";
  static const signingIn = 'Signing in…';
  static const noKey = 'This build of RARM has no key for the site';
  static const downloading = 'Downloading artwork';
  static const notNow = 'Not now';
  static const done = 'Done';
  static const windowTitle = 'Download artwork';
  static const chooseGames = 'Choose games';
  static const chooseGamesHelp =
      'Pick which systems and games to download for. The rest are skipped.';
  static const gamesRow = 'Games';
  static const covers = 'Covers';
  static const details = 'Details';
  static const screenshots = 'Screenshots';
  static const titleScreens = 'Title screens';
  static const boxes3d = '3D boxes';
  static const media = 'Cartridges and discs';
  static String files(int n) => _count(n, 'file');
  static const needsScreenScraper = 'Needs a ScreenScraper sign-in';
  static const fanArt = 'Fan art';
  static const logos = 'Logos';
  static String siteFirst(String site) => '$site first';
  static String siteOnly(String site) => '$site only';
  /// Under a kind of artwork; [what] is "one", "it" or "them".
  static String miss(int n, String what) => n == 0
      ? 'No game misses $what'
      : '${games(n)} ${n == 1 ? 'misses' : 'miss'} $what';
  static const signInHint =
      'To look in ScreenScraper too, sign in under Accounts in Settings.';
  /// What a game lacks: "No cover, no details".
  static String lacks(List<String> kinds) {
    final text = kinds.map((k) => 'no $k').join(', ');
    return text.isEmpty ? text : 'N${text.substring(1)}';
  }

  static const aCover = 'cover';
  static const someDetails = 'details';
  static const aScreenshot = 'screenshot';
  static const aTitleScreen = 'title screen';
  static const a3dBox = '3D box';
  static const someMedia = 'cartridge or disc';
  static const someFanArt = 'fan art';
  static const aLogo = 'logo';
  static const triedBefore = 'not found last time';
  static const showGames = 'Show games';
  static const hideGames = 'Hide games';
  static String chosen(int n, int all) =>
      n == all ? games(all) : '$n of ${games(all)}';
  static String showMissing(int n) => 'Show ${games(n)}';
  static const allCovered = 'No artwork or details are missing';
  static const stillMissing = 'Still missing';
  static const stillMissingHelp =
      'How many games have none yet';
  static String downloadFrom(String site) => 'Download from $site';
  static const downloadFromHelp =
      'Choose what to download from this site, and for which games';
  static const downloadBoth = 'Download missing artwork';
  static const downloadBothHelp =
      "Choose which site to try first for each type. The other one is asked "
      "for what the first doesn't have.";
  static String leftOut(int n) => n == 1
      ? 'The other one had nothing last time.'
      : 'The other ${_count(n, 'game')} had nothing last time.';
  static String chosenOf(int n, int all) => '$n of ${games(all)}';
  static String games(int n) => _count(n, 'game');
  static String downloadFor(int n) =>
      n == 0 ? 'Download' : 'Download for ${games(n)}';
  static String notEnough(int left) =>
      'TheGamesDB has only ${_count(left, 'lookup')} left this month, so some '
      'games may wait.';
  static String onTheGamesDb(String text) => '$theGamesDb: $text';
  static String lookupsLeft(int n, Duration? renewsIn) {
    if (n > 0) return '${_count(n, 'lookup')} left this month.';
    final days = renewsIn == null ? null : (renewsIn.inHours / 24).ceil();
    return days == null
        // What the site also answers for a key it doesn't know.
        ? "No lookups left, or TheGamesDB doesn't know RARM's key."
        : 'No lookups left. More in ${_count(days, 'day')}.';
  }

  /// "Downloaded 6 covers, details for 2 games and 3 logos."
  static String downloaded(List<String> parts) => parts.length < 2
      ? 'Downloaded ${parts.join()}.'
      : 'Downloaded ${parts.take(parts.length - 1).join(', ')} and ${parts.last}.';
  static String gotCovers(int n) => _count(n, 'cover');
  static String gotDetails(int n) => 'details for ${games(n)}';
  static String gotScreenshots(int n) => _count(n, 'screenshot');
  static String gotTitleScreens(int n) => _count(n, 'title screen');
  static String got3dBoxes(int n) => _count(n, '3D box', '3D boxes');
  static String gotMedia(int n) => 'cartridges or discs for ${games(n)}';
  static String gotFanArt(int n) => 'fan art for ${games(n)}';
  static String gotLogos(int n) => _count(n, 'logo');
  static String foundNothing(int n) => 'Found nothing for ${games(n)}.';
  static String limitReached(int left) =>
      "This month's lookups are used up, so ${games(left)} will wait.";
  static const dayUsedUp = "Today's ScreenScraper lookups are used up.";
  static const signInRefused =
      'ScreenScraper refused your sign-in. Sign in again in Settings.';
  static String willWait(int left) => '${games(left)} will wait.';
  static String keyRefused(String site) => "$site refused RARM's key.";
  static String unreachable(String site) =>
      "Couldn't reach $site. Try again later.";
  static String stopped(int left) => 'Stopped with ${games(left)} to go.';

  /// "1 game", "1,007 games".
  static String number(int n) => '$n'.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  static String _count(int n, String noun, [String? plural]) =>
      '${number(n)} ${n == 1 ? noun : plural ?? '${noun}s'}';
}

/// Picking one game's cover by hand.
abstract final class CoverStrings {
  static const title = 'Change cover';
  static const set = 'Set cover';
  static const online = 'Search online';
  static const both = 'Pick from ScreenScraper and TheGamesDB';
  static String onlyFrom(String site) => 'Pick from $site';
  static const notCovered = "ScreenScraper and TheGamesDB don't have this system";
  static const file = 'Choose a file';
  static const fileAbout = 'A picture on this device';
  static const fileDialog = 'Select a picture for the cover';
  static const original = 'Back to the original';
  static const originalAbout = 'Removes the cover you picked';
  static const noneChosen = "You haven't picked a cover for this game";
  static const searchHint = 'Game title';
  static const search = 'Search';
  static const back = 'Back';
  static const use = 'Use this cover';
  static const searching = 'Searching…';
  static const nothing = 'No covers found. Try a shorter or different title.';
  static const badPicture =
      "RARM can't show that picture. Try a PNG, JPG or WebP file.";
  static const notSaved = "The cover couldn't be saved.";
  static const monthUsedUp = "This month's TheGamesDB lookups are used up.";
  static String changed(String game) => 'Cover changed for $game.';
  static String from(String site, String? region) => switch (region) {
        null => site,
        'us' => '$site, USA',
        'eu' => '$site, Europe',
        'jp' => '$site, Japan',
        'wor' => '$site, World',
        'de' => '$site, Germany',
        'fr' => '$site, France',
        'uk' => '$site, UK',
        'sp' => '$site, Spain',
        'it' => '$site, Italy',
        'au' => '$site, Australia',
        'br' => '$site, Brazil',
        'kr' => '$site, Korea',
        'cn' => '$site, China',
        'asi' => '$site, Asia',
        'ss' => site,
        _ => '$site, ${region.toUpperCase()}',
      };
}

/// The icon on a game's page and the pictures it is picked from.
abstract final class IconStrings {
  static const icon = 'Icon';
  static const others = 'Other pictures';
  static String picture(int n, int of) => 'Picture $n of $of';
  static const help = 'Drag a picture onto the icon to use it, or click it.';
  static const helpTouch =
      'Hold a picture and drag it onto the icon, or tap it.';
  static const shortHelp = 'Drag onto the icon';
  static const shortHelpTouch = 'Tap to use as icon';
  static const usedIn = 'Used in lists, on Home and for new shortcuts.';
  static const drop = 'Drop to use as icon';
  static const add = 'Add picture';
  static const addHelp = 'Use a picture from this device as the icon';
  static const fileDialog = 'Select a picture for the icon';
  static const use = 'Use as icon';
  static const view = 'See it large';
  static const automatic = 'Back to the automatic icon';
  static const remove = 'Remove this picture';
  static const notSaved = "The icon couldn't be saved.";
}

/// Fetch FAB, fetch tasks dialog, Android disc hashing dialog.
abstract final class FetchStrings {
  // -- Fetch FAB
  static const fabTooltip =
      'Look for new games and update your achievement progress';

  // -- Fetch tasks dialog
  static const dialogTitle = 'Update library';
  static const globalDescription =
      'Looks for added and removed files, works out which game each new file '
      'is, and updates your progress from RetroAchievements.';
  static const folderDescription =
      'Looks for added and removed files in this folder, works out which '
      'game each new file is, and updates your progress from '
      'RetroAchievements.';
  static const advanced = 'Advanced';
  static const foldersLabel = 'Folders';
  static const scopeChanged = 'Only changed folders';
  static const scopeUnfetched = "Only folders that weren't looked up yet";
  static const scopeAll = 'All folders';
  static const removeMissingTitle = 'Remove missing systems';
  static const removeMissingSubtitle =
      'Deletes the scan results of folders that are no longer there.';
  static const reHashTitle = 'Read every file again';
  static const reHashSubtitle =
      'Slow, as it includes the files RARM already knows.';
  static const refreshListsTitle =
      'Download the RetroAchievements game lists again';
  static String refreshListsSubtitle(int days) =>
      'RARM already refreshes them every $days days.';
  static const updateButton = 'Update';

  // -- Android disc hashing dialog
  static const androidDiscTitle = 'GameCube & Wii on Android';
  static const androidDiscBody =
      "RARM can't read compressed .rvz and .wia files on Android yet, so it "
      "can't look them up on RetroAchievements.\n\nYou can convert them to "
      '.iso, .ciso, .wbfs or .gcz, or scan them with RARM on a computer.';
  static const okButton = 'OK';
}

/// Scan health screen.
abstract final class ScanHealthStrings {
  static String reportFileName(String ext) => 'library-report.$ext';
  static String systemReportBase(String system) => '$system-library';
  // -- Stats
  static const title = 'Scan health';
  static const totalRoms = 'Total ROMs';
  static const supported = 'Supported';
  static const unsupported = 'Unsupported';
  static const notFetched = 'Not looked up';
  static const withProgress = 'With progress';
  static String headerSummary(String roms, int systems) =>
      '$roms ROMs in $systems ${systems == 1 ? 'system' : 'systems'}';
  static String supportedHeadline(int percent) =>
      'Supported: $percent% of looked-up games';
  static String supportedDetail(String supported, String lookedUp) =>
      '$supported of $lookedUp games that were checked on RetroAchievements';
  static const totalSize = 'Total size';
  static String percent(int p) => '$p%';
  static String filesFoundIn(List<String> folders) => switch (folders) {
        [] => 'Files found',
        [final only] => 'Files found in $only',
        _ => 'Files found in ${folders.length} library folders',
      };
  static const supportedNote = 'Matched, with achievements';
  static const unsupportedNote = 'Looked up, not on RetroAchievements';
  static const notFetchedNote = 'Not looked up yet';
  static const withProgressNote =
      'Games where you earned an achievement';
  static const systemsNote = 'Folders in your library';

  // -- Export report
  static const exportReport = 'Export report';
  static const exportReportHint =
      'Everything above for the whole library, saved as a file.';
  static const csv = 'CSV';
  static const json = 'JSON';
  static const markdown = 'Markdown';
  static const exportDialogTitle = 'Export library report';
  static String savedTo(String path) => 'Saved to $path';
  static const exportFailed = 'Export failed';

  // -- Export one system
  static const exportOneSystem = 'Export one system';
  static const exportOneSystemHint =
      'One system as CSV, Markdown or PDF, with the fields you pick.';
  static const exportSystemButton = 'Export system...';
  static const systemLabel = 'System';
  static const fieldsLabel = 'Fields';
  static const hasAchievements = 'Has achievements';
  static const progress = 'Progress';
  static const size = 'Size';
  static const howMany = 'How many';
  static const all = 'All';
  static const pdf = 'PDF';
}

/// Folder view: toolbar, ROM list/grid/rows, bulk bar, covers.
abstract final class FolderStrings {
  // -- Fetch and sync
  static const unknownConsoleMapping =
      'Unknown console for this folder. Set it in Settings, under Systems.';
  static const thisSystem = 'This system';
  static String notOnRetroAchievements(String name) =>
      "$name isn't on RetroAchievements, so there is nothing to look up.";
  static const noMatchedGamesToSync = 'No matched games to sync.';
  static String syncProgressFailed(Object error) =>
      "Couldn't update your progress: $error";
  static String notSupportedByRetroAchievements(String name) =>
      '$name is not supported by RetroAchievements.';
  static const unknownConsole = 'Unknown console for this folder.';

  // -- Exclude
  static String excludedFiles(int n) =>
      'Excluded $n file${n == 1 ? '' : 's'}. Manage in Settings.';
  static const undo = 'Undo';

  // -- Duplicates
  static String copies(int count) => '$count COPIES';

  // -- Collection gaps
  static const openRaSystemGames = "This system's games on RetroAchievements";
  static String achievementCount(int n) =>
      '$n achievement${n == 1 ? '' : 's'}';

  // -- Header
  static const crumbLibrary = 'Library /';
  static const raGameList = 'Game list on RetroAchievements';
  static String shownSummary(int shown, int total, String? size) =>
      '$shown of $total games shown${_after(size)}';

  // -- Toolbar
  static const searchHint = 'Search name or title';
  static const highFirst = 'High first';
  static const lowFirst = 'Low first';
  static const aToZ = 'A to Z';
  static const zToA = 'Z to A';
  static const sortAndFilter = 'Sort and filter';
  static const sortAndView = 'Sort and view';
  static const tileSize = 'Tile size';
  static const listLayout = 'List';
  static const gridLayout = 'Grid';
  static const duplicatesToggle = 'Duplicates';
  static const duplicatesHelp =
      'Show only games that are in this folder more than once';
  static const hotToggle = 'Hot';
  static const hotHelp =
      'Puts the most played games on RetroAchievements first';
  static const filtersButton = 'Filters';
  static const backTooltip = 'Back';

  // -- ROM tiles and rows
  static const nkitUnsupported = 'NKit format not supported';
  static const compressedDiscNeedsDolphin =
      'Compressed disc. Add Dolphin in Settings, under Systems, so RARM '
      'can look it up';
  static String progressPercent(double frac) => '${(frac * 100).round()}%';

  // -- Bulk action bar
  static String deletingProgress(int done, int total) =>
      'Deleting $done of $total…';
  static String selectedCount(int count) => '$count selected';
  static const favoritesAction = 'Add to favorites';
  static const playlistAction = 'Add to playlist';
  static const deleteAction = 'Move to Recycle Bin';
  static const excludeAction = 'Exclude from scans';
  static const favoritesShort = 'Favorites';
  static const playlistShort = 'Playlist';
  static const excludeShort = 'Exclude';
  static const deleteShort = 'Delete';
  static const deleteKey = 'Delete';
  static const clearSelection = 'Clear selection';
  static const clearSelectionTooltip = 'Clear selection (Esc)';
  static const gameActions = 'Game actions';

  // -- Bulk delete confirmation
  static String recycleFilesTitle(int n) =>
      'Move $n file${n == 1 ? '' : 's'} to the Recycle Bin?';
  static String deleteFilesTitle(int n) =>
      'Delete $n file${n == 1 ? '' : 's'} permanently?';
  static String recycleFilesBody(String size) =>
      'These files go to the Recycle Bin, $size in total. '
      'You can put them back from there.';
  static String deleteFilesBody(String size) =>
      'These files are deleted for good, $size in total.';

  // -- Grouped listing
  static String groupSummary(int games, String? size) =>
      '$games game${games == 1 ? '' : 's'}${_after(size)}';
}

/// Filter panel, active filter chips, progress labels.
abstract final class FilterStrings {
  // -- Filter panel
  static const panelTitle = 'Filters';
  static const clearAll = 'Clear all';
  static const allMustMatch = 'All filters must match';
  static String gamesShown(int shown, int total) =>
      '$shown of $total games shown';
  static const hidePanel = 'Hide filter side bar (Ctrl+Alt+B)';
  static const showPanel = 'Show filter side bar (Ctrl+Alt+B)';
  static String sectionJump(String section, int n) =>
      '$section filters (Alt+$n)';
  static const showAll = 'Show all';
  static const only = 'Only';
  static const exclude = 'Exclude';

  // -- Status choices
  static const statusSection = 'Status';
  static const matched = 'Matched';
  static const notOnRa = 'Not on RetroAchievements';
  static const notFetched = 'Not looked up';
  static const error = 'Error';
  static const matchedNoSet = 'Matched, no achievements yet';
  static const progressSection = 'Progress';
  static const genreSection = 'Genre';
  static const tagsSection = 'Tags';
  static const playlistsSection = 'Playlists';
  static String playlistShowAll(String name) => '$name: show all';
  static String playlistOnly(String name) => '$name: only';
  static String playlistExclude(String name) => '$name: exclude';

  // -- Progress states
  static const notStarted = 'Not started';
  static const started = 'Started';
  static const nearComplete = 'Near complete';
  static const mastered = 'Mastered';
}

/// Playlist view, toolbar, picker.
abstract final class PlaylistStrings {
  // -- Playlist view
  static const unknownSystem = 'Unknown';
  static const noGamesMatch = 'No games match.';

  // -- Toolbar
  static const listLayout = 'List';
  static const bySystemLayout = 'By system';
  static const trashNote =
      'Nothing is deleted until you choose Move to Recycle Bin.';

  // -- New playlist dialog
  static const newPlaylistTitle = 'New playlist';
  static const playlistNameHint = 'Playlist name';
  static const cancel = 'Cancel';
  static const create = 'Create';

  // -- Picker
  static const addToPlaylistTitle = 'Add to playlist';
  static const autoManaged = 'Filled by RARM';
  static const newPlaylistEllipsis = 'New playlist…';
  static const done = 'Done';
  static String addRomsToPlaylist(int count) =>
      'Add $count ROM${count == 1 ? '' : 's'} to playlist';
  static const noPlaylistsYet = 'No playlists yet.';
}

/// Cull screen, deck, card.
abstract final class CullStrings {
  // -- Cull screen
  static const noScannedSystems =
      'No scanned systems yet. Scan your library first.';
  static String decidedCount(int done, int total) => '$done/$total decided';
  static String allDecided(int total) => 'All $total decided';
  static const done = 'Done';
  static String headerSummary(
          String decided, String games, int done, int consoles) =>
      '$decided of $games games decided, $done of $consoles consoles done';
  static const intro =
      'Pick a console, then keep, trash or favorite each game. Trashed games go '
      'to the Trash playlist. RARM deletes nothing until you delete it there.';

  // -- Deck
  static const startOverTitle = 'Start over?';
  static String startOverConfirm(String consoleName) =>
      'Forget all $consoleName decisions and rebuild the deck? '
      'Trashed games stay in the Trash playlist.';
  static const startOver = 'Start over';
  static const browserOpenFailed = "Couldn't open browser";
  static const startOverTooltip =
      'Forget your choices for this console and go through its games again';
  static String allGamesDecided(String consoleName) =>
      'All $consoleName games decided.';
  static const everyConsoleDone = 'Every console is done.';
  static String nextConsole(String next) => 'Next: $next';
  static const undoLastCard = 'Undo last card';
  static const undoAction = 'Undo';
  static const trashAction = 'Trash';
  static const trashHint =
      'Moved to the Trash playlist. The file stays until you delete it from '
      'that list.';
  static const favoriteAction = 'Favorite';
  static const keepAction = 'Keep';
  static const keyLeft = 'Left arrow';
  static const keyRight = 'Right arrow';
  static const swipeLeftToTrash = 'Swipe left\nto trash';
  static const swipeRightToKeep = 'Swipe right\nto keep';
  static const swipeLeftToTrashPhone = 'Swipe left to trash';
  static const swipeRightToKeepPhone = 'Swipe right to keep';
  static const crumbCull = 'Cull /';
  static const decided = 'decided';

  // -- Card
  static const searchGoogle = 'Search Google';
  static const gameDetails = 'Details';
  static const achievementsLabel = 'Achievements';
  static String toGo(int remaining) => '$remaining to go';
  static String players(String count) => '$count players';
}

/// Storage screen.
abstract final class StorageStrings {
  static const allSystems = 'All systems';
  static const noScannedSizes = 'No scanned sizes yet. Scan a folder first.';
  static const offlineSkipped = "Folders that can't be found are not counted.";
  static const largestFirst =
      'Largest first. Open a system to see its folders and files.';
  static const largestFirstShort = 'Largest first';
  static String headerSummary(String size, int systems) =>
      '$size in $systems ${systems == 1 ? 'system' : 'systems'}';
  static String systemsLargestFirst(int systems) =>
      '$systems ${systems == 1 ? 'system' : 'systems'}, largest first';
  static String items(int n) =>
      '$n ${n == 1 ? 'item' : 'items'}, largest first';
  static String _games(int n) => '$n ${n == 1 ? 'game' : 'games'}';

  // -- ROM tools: the page
  static const romTools = 'ROM tools';
  static const toolEmpty = 'Nothing to do here right now.';
  static const combineAbout = 'Game, update and DLC in one file';
  static const chdAbout = 'Smaller disc games';
  static const rvzAbout = 'Smaller GameCube and Wii games';
  static const trimAbout = 'Remove the empty end of a cartridge';
  static const oldUpdatesTool = 'Old updates';
  static const oldUpdatesAbout = 'Updates a newer one replaced';
  static const oldUpdatesIntro =
      'Kept until you delete them. Some cheats and mods only work with an '
      'older version.';
  static const repairTool = 'Repair 3DS files';
  static const repairAbout = 'Wrongly marked as encrypted';
  static const now = 'Now';
  static const after = 'After';
  static const afterAbout = 'After, about';
  static const saves = 'Saves';
  static const size = 'Size';
  static String filesToOne(int n) => '$n to 1';
  static String replacedBy(String version, String newer) =>
      'Version $version, newer one is $newer';
  static String formats(Iterable<String> files) {
    final all = {for (final f in files) f.split('.').last.toUpperCase()};
    return all.join(' and ');
  }

  static const nothingSelected = 'Nothing selected';
  static String gamesSelected(int n, {String? saves}) =>
      '${_games(n)} selected${saves == null ? '' : ', saves $saves'}';
  static String updatesSelected(int n, String size) =>
      '${_updates(n)} selected, $size';
  static String _updates(int n) => '$n ${n == 1 ? 'update' : 'updates'}';
  static String deleteUpdates(int n) => 'Delete ${_updates(n)}';
  static const deletingUpdates = 'Deleting old updates';
  static String updatesDeleted(int n) => '${_updates(n)} deleted';
  static const binAfterCheck =
      'The old files go to the Recycle Bin after each new file is checked. A '
      'drive without one deletes them for good.';
  static const binUpdates =
      'They go to the Recycle Bin. A drive without one deletes them for good.';
  static const noBinCombine =
      'This device has no recycle bin, so the old files are deleted for good '
      'after the new one is checked.';
  static const noBinUpdates =
      'This device has no recycle bin, so they are deleted for good.';
  static const trim = 'Trim';
  static const fix = 'Repair';
  static String convertHeading(String format) => 'Convert to $format';
  static const chd = 'CHD';
  static const rvz = 'RVZ';
  static const waitForSpace = 'Wait until ROM tools is finished.';
  static const openSettings = 'Open Settings';
  static const convertOnComputer =
      'Converting to CHD or RVZ works in RARM on a computer.';
  static const waitForUpdate = 'Wait until the library update is finished.';

  // -- ROM tools: the user's own Switch keys
  static const keysOptional = 'Keys file, optional';
  static const keysUsed = 'Uses your keys file';
  static const keysHelp =
      'A prod.keys file from your own Switch lets RARM read the ID and version '
      'inside each file. RARM only remembers where the file is.';
  static const chooseFile = 'Choose file';
  static const chooseKeys = 'Choose your prod.keys file';
  static const change = 'Change';
  static const forget = 'Forget';
  static const forgetHelp =
      'RARM stops using your keys file. The file itself stays where it is.';
  static const keysReady = 'RARM reads your games with these keys now';
  static const noKeysInside = "RARM can't find usable keys in that file";

  // -- One file per game
  static const combine = 'Combine';
  static const combineIntro =
      'Puts each game, its newest update and its DLC in one file. You can '
      "split it again later.";
  static const combineBefore =
      'Each new file is checked first. Then the files that went in go to the '
      'Recycle Bin, or are deleted for good on a drive without one, such as '
      'most memory cards and network folders. Older updates stay where they '
      'are.';
  static const flashCartridges =
      'Flash cartridges may not start combined cartridge files (.xci). Keep '
      'those games separate if you use one.';
  static String combineGames(int n) => 'Combine ${_games(n)}';
  static String notEnoughRoom(String needs, String free) =>
      'The ticked games need $needs of free space. The drive has $free.';
  static String tooBig(String holds, String needs) =>
      '$holds, needs $needs free';
  static String holds({
    bool update = false,
    String? updateVersion,
    int dlc = 0,
  }) => [
        'Game',
        if (update) updateVersion == null ? 'update' : 'update $updateVersion',
        if (dlc > 0) '$dlc DLC',
      ].join(', ');
  static const twoGames = 'the game is there more than once';
  static const holdsMore = 'the game file already has other content in it';
  static const cartridgeUpdate = 'an update or DLC is a cartridge file';
  static const idUnknown = "the game ID of a file isn't known";
  static String fileLeftOut(int n) =>
      '${_games(n)} ${n == 1 ? 'has' : 'have'} a file without a known game ID. '
      'That file stays as it is.';
  static const whichIsNew = "RARM can't tell which update or DLC is the newest";
  static const combining = 'Combining';
  static String combined(int n) => '${_games(n)} combined';
  static const combinedBin =
      'The old files are in the Recycle Bin, if the drive has one. They use '
      'space until you empty it.';
  static const usingRyujinx = 'Using Ryujinx?';
  static const openRyujinxOnce =
      'Open it once, so it finds the updates and DLC in the new files. Their '
      'folder has to be in its list of game folders.';
  static const split = 'Split';
  static const splitting = 'Splitting';
  static const splitDone = 'The game is in separate files again';
  static String splitInto(int n, int games) =>
      'RARM made $n files. The combined ${games == 1 ? 'file is' : 'files are'} '
      'in the Recycle Bin, if the drive has one.';
  static String wasCombined(String name) => '$name was combined';
  static const whyOldKept =
      "Some of the separate files couldn't be moved to the Recycle Bin. You "
      'can delete them yourself: the new file has everything.';
  static const whyCombineMismatch =
      "The originals couldn't be made from the new file, so RARM kept them.";
  static const whyCannotWrite =
      "The new file couldn't be made. Close any program that uses the game. A "
      'drive formatted as FAT32, like many memory cards, takes no file over 4 '
      'GB.';
  static const whyNoRoom =
      "The drive doesn't have enough free space for the new file.";
  static const waitForOther =
      'Wait until the library update or the other job is finished.';
  static const files = 'Files';
  static const filesGame = 'Game';
  static const filesUpdate = 'Update';
  static const filesDlc = 'DLC';
  static String fileCount(int n) => '$n ${n == 1 ? 'file' : 'files'}';
  static const noneHere = 'None here';
  static const notKnown = 'Not known';
  static const seeFiles = 'See the files';
  static String updateInside(String? version) =>
      version == null ? 'In the game file' : '$version, in the game file';
  static String dlcInside(int n) => '$n in the game file';
  static String alsoHolds(int n) => n == 1
      ? 'The game file also holds an update or DLC.'
      : 'The game file also holds $n updates or DLC.';
  static const keysCanTell =
      'RARM can tell which with a keys file, set in Storage, ROM tools.';
  static const playStartsGame =
      'Play starts the game file. Open a tile to see its files.';
  static const combineOne = 'Combine into one file';
  static const splitOne = 'Split into separate files';
  static const oldLeftOut = 'Older updates stay where they are.';
  static String cantCombine(String why) => "Can't be combined: $why.";

  // -- ROM tools: the programs it needs
  static const chdNeedsTool = 'CHD needs a tool called chdman';
  static const chdToolHelp =
      'It comes with MAME, a free program. Download the official build, open '
      'it to unpack it, then choose the chdman file.';
  static const chdToolHelpPackage =
      'It comes with MAME, a free program. Install it with your package '
      'manager (on Debian and Ubuntu it is called mame-tools). RARM then finds '
      'it, or you can choose the chdman file.';
  static const chdToolHelpMac =
      'It comes with MAME, a free program. Install rom-tools with Homebrew. '
      'RARM then finds it, or you can choose the chdman file.';
  static const goToMame = 'Go to MAME on GitHub ↗';
  static const chooseChdman = 'Choose chdman file';
  static const chdmanReady = 'chdman is ready to use';
  static const notChdman = "That file isn't chdman, or it can't run here";
  static const chdmanTooOld =
      'That chdman is too old. Download a newer MAME and choose its chdman.';
  static const rvzNeedsTool = "RVZ needs Dolphin's converter";
  static const rvzToolHelp =
      "RARM didn't find DolphinTool, which comes with Dolphin. Add Dolphin "
      'under Systems in Settings, or update it if it is there already.';

  // -- ROM tools: choosing the games
  static const trimIntro =
      'Cuts the empty space at the end of each file. You can put it back later '
      'under History, on the Storage page.';
  static String trimGames(int n) => 'Trim ${_games(n)}';
  static const fixIntro =
      'These games are decrypted but still marked as encrypted, so some '
      'emulators refuse to start them. This corrects the mark. The game itself '
      "doesn't change.";
  static String fixGames(int n) => 'Repair ${_games(n)}';
  static const convertIntro =
      'Makes disc games smaller. This can take a few minutes per game, and the '
      'drive needs room for each new file.';
  static const usesDolphin = "Uses your Dolphin's converter";
  static const usesChdman = 'Uses your chdman';
  static String convertGames(int n) => 'Convert ${_games(n)}';
  static const allGames = 'All games';
  static String about(String size) => 'about $size';
  static const convertShortcuts =
      'Shortcuts and other launchers that point to the old file have to be '
      'made again.';
  static String checkEmulator(String format) =>
      'Check that the emulator you use opens $format files.';
  static String leftOut(int n, String why) =>
      '${_games(n)} ${n == 1 ? 'is' : 'are'} left out: $why.';
  static const keepsSave = 'the save is kept in that space';
  static const stillEncrypted = 'the file is encrypted';
  static const inM3u = 'listed in an .m3u file, which would stop working';
  static const trackMissing =
      'a track is missing, or no .cue file names its tracks';
  static const alreadyConverted = 'the converted file is there already';

  // -- ROM tools: while it runs
  static String actionOf(int n, int all) => 'Action $n of $all';
  static String actionsDone(int n) => '$n ${n == 1 ? 'action' : 'actions'} done';
  static const trimming = 'Trimming';
  static const fixing = 'Repairing';
  static const converting = 'Converting';
  static String addedToQueue(int n) => '${_games(n)} added to the queue';
  static const inQueueAlready =
      'Nothing to add: this is in the queue or done already.';
  static String waitingJob(String job, int n) => '$job, ${_games(n)} waiting';
  static const stopJob = 'Stop this job';
  static const removeAll = 'Remove all';
  static String removeFromQueue(String name) => 'Remove $name from the queue';
  static const waitingHere =
      'Waiting for its turn. You can close this page.';
  static const stopped = 'Stopped';
  static String andNotChanged(int n) => ', $n not changed';
  static String runningNow(String what, {int? percent, bool checking = false}) =>
      [what, if (checking) 'checking', if (percent != null) '$percent%']
          .join(', ');
  static String doingTo(String doing, String name) => '$doing: $name';
  static String runningHere(String title, int? percent) =>
      '${percent == null ? title : '$title, $percent%'}. You can close this '
      'page.';
  static const details = 'Details';

  // -- ROM tools: how it went
  static String trimmed(int n) => '${_games(n)} trimmed';
  static String fixed(int n) => '${_games(n)} repaired';
  static String converted(int n) => '${_games(n)} converted';
  static String smallerEmptyBin(String size) =>
      '$size smaller. The space is free once the Recycle Bin is empty.';
  static String freed(String size) => '$size freed.';
  static String fixedNext(int n) =>
      'To look ${n == 1 ? 'it' : 'them'} up on RetroAchievements, press the '
      'round update button on the Library page.';
  static const nothingChanged = 'Nothing was changed.';
  static const nothingFreed = 'No space was freed.';
  static String stoppedBefore(int n) =>
      '${_games(n)} ${n == 1 ? 'was' : 'were'} not changed.';
  static const openRecycleBin = 'Open Recycle Bin';
  static const recycleBinFailed = "Couldn't open the Recycle Bin";
  static const doneButton = 'Done';
  static String wasNotChanged(String name) => '$name was not changed';
  static String wasConverted(String name) => '$name was converted';
  static const whyOriginalKept =
      "The original couldn't be moved to the Recycle Bin, so both files are "
      'there. Delete the original yourself to free the space.';
  static const whyCannotCheck =
      "RARM can't read this file well enough to check the new one against it.";
  static const whyMismatch =
      "The new file didn't match the original, so RARM kept the original.";
  static const whyNotEmpty = 'There is data in that space, so it stays.';
  static const whyNameTaken =
      'A file with the new name is in the folder already.';
  static const whyNoTool =
      "RARM couldn't find the converter. Set it up again on the Storage page.";
  static const whyChangedWaiting =
      "Its files changed, or aren't there any more, since it was added. RARM "
      'left it as it is.';
  static const whyChanged = 'The file is different from when it was listed.';
  static String whyToolFailed(String said) =>
      'The converter stopped with an error, so RARM kept the original. The '
      'drive may have no room for the new file.${said.isEmpty ? '' : ' It said: $said'}';
  static const whyNotSmaller =
      "The new file wasn't smaller, so RARM kept the original.";
  static const whyFileFailed = "The file couldn't be changed.";
  static const whyFileInUse =
      "The file couldn't be changed. Close any program that uses it, and "
      'check that its folder can be changed.';
  static const whyNotInBin =
      "The original isn't in the Recycle Bin any more. Open History again to "
      'see if there is another way.';

  // -- History
  static const sizes = 'Sizes';
  static const history = 'History';
  static const undo = 'Undo';

  /// The day of [d], seen from [now].
  static String dayLabel(DateTime d, DateTime now) {
    bool same(DateTime a) =>
        a.year == d.year && a.month == d.month && a.day == d.day;
    if (same(now)) return today;
    if (same(DateTime(now.year, now.month, now.day - 1))) return yesterday;
    return '${_months[d.month - 1]} ${d.day}, ${d.year}';
  }

  static String monthLabel(DateTime d) => '${_months[d.month - 1]} ${d.year}';
  static const historyEmpty =
      'Nothing here yet. From now on RARM lists the files that are added to '
      'your library and deleted from it, and every change it makes to them.';
  static String historySince(String date) =>
      'RARM has kept this list since $date.';
  static const changes = 'Changes to your files';
  static String addedCount(int n) => '$n added';
  static String deletedCount(int n) => '$n deleted';
  static String editedCount(int n) => '$n edited';
  static const days = '30 days';
  static const months = '12 months';
  static String barTooltip(String when, int added, int deleted, int edited) =>
      '$when: $added added, $deleted deleted, $edited edited';
  static const noChartChanges = 'No files were changed in this time.';
  static const all = 'All';
  static String filterCount(String filter, int n) => '$filter $n';
  static String only(String when) => 'Only $when';
  static const showAll = 'Show all';
  static String showMore(int n) => 'Show $n more';
  static const earlier = 'No date';
  static const earlierHelp =
      'RARM has no record of when these were changed. They can also come from '
      'another program.';
  static const today = 'Today';
  static const yesterday = 'Yesterday';
  static String wereSplit(int n) => '${_games(n)} split into separate files';
  static const kindFirstScan = 'First scan';
  static const kindAdded = 'Added';
  static const kindDeleted = 'Deleted';
  static const kindTrimmed = 'Trimmed';
  static const kindFixed = 'Repaired';
  static const kindCombined = 'Combined';
  static const kindSplit = 'Split';
  static const kindConverted = 'Converted';
  static const notByRarm = 'Not by RARM';
  static String intoOne(int n) => '${fileCount(n)} into one';
  static const withChdman = 'CHD with chdman';
  static const withDolphin = 'RVZ with Dolphin';
  static String convertedFrom(String from, String to) => '$from to $to';
  static String sizeChange(String before, String after) => '$before to $after';
  static const system = 'System';
  static const whatHappened = 'What happened';
  static const date = 'Date';
  static const deletedOn = 'Deleted';
  static const md5 = 'MD5';
  static const md5Help =
      'The MD5 RARM looked the game up with on RetroAchievements. For some '
      'systems it covers only part of the file.';
  static const md5Unknown = 'Not known';
  static const nothingOfKind = 'Nothing of this kind yet.';

  /// "28 Dec", with its year when that isn't clear seen from [now].
  static String shortDay(DateTime d, DateTime now) =>
      '${d.day} ${_months[d.month - 1]}'
      '${now.difference(d).inDays > 330 ? ' ${d.year}' : ''}';
  static const undone = 'Undone';
  static String undoButton(String button, String game) => '$button, $game';
  static const needsChdman = 'Converting back needs chdman.';
  static const needsDolphin = "Converting back needs Dolphin's converter.";
  static const undoTitle = 'Undo this change?';
  static const undoSpaceBack =
      'Fills each file up to the size of its cartridge again.';
  static const tidyNames = 'Use tidy file names';
  static const tidyNamesHelp =
      'The game, its ID and its version, instead of the names the files had.';
  static const undoSplit =
      'Makes a separate file again of the game, its update and each DLC. The '
      'combined file goes to the Recycle Bin, or is deleted for good on a '
      'drive without one.';
  static const undoFromBin =
      'The original is still in the Recycle Bin. RARM puts exactly that file '
      'back, and the converted one goes to the Recycle Bin.';
  static const undoChd =
      "RARM didn't find the original in the Recycle Bin, so your chdman makes it "
      'again from the CHD. The CHD then goes to the Recycle Bin, or is deleted '
      'for good on a drive without one.';
  static const chdmanLimit =
      'This may not be an exact copy of your original file. That is a limit of '
      'chdman, the tool that makes the file, not of RARM.';
  static const undoRvz =
      "RARM didn't find the original in the Recycle Bin, so your Dolphin's "
      'converter makes it again from the RVZ. The RVZ then goes to the Recycle '
      'Bin, or is deleted for good on a drive without one.';
  static String needsSpace(String size) => 'Needs $size of free space.';
  static const undoing = 'Undoing';
  static String undoDone(int n) => 'Undone for ${_games(n)}';
  static String wasUndone(String name) => '$name was undone';
  static const undoneText = 'The change was taken back.';
  static const whySmallKept =
      "The smaller file couldn't be moved to the Recycle Bin, so both are "
      'there. Delete it yourself to free the space.';
}

/// Logs screen.
abstract final class LogsStrings {
  static String sessionTime(String? h, String? m, String? s) => '$h:$m:$s';
  static const title = 'Logs';
  static const clearSessionTooltip = 'Clear current session logs';
  static const copiedToClipboard = 'Copied to clipboard';
  static const copyTooltip = 'Copy log to clipboard';
  static const refreshTooltip = 'Refresh file list';
  static const currentSession = 'Current session';
  static const noSavedLogs = 'No saved logs';
  static const noLogsYet = 'No logs yet.';
  static String entrySource(String source) => '$source: ';
  static const emptyLogFile = 'Empty log file.';
  static const subtitle = 'What RARM did, for troubleshooting';
  static const refresh = 'Refresh';
  static const clearSession = 'Clear current session';
  static const copy = 'Copy';
  static const live = 'Live';
  static const sessions = 'Sessions';
  static const savedSessions = 'Saved sessions';
  // The day without its year: "Dec 29, 2 lines".
  static String dayLines(String date, int lines) =>
      '${date.split(',').first}, ${lineCount(lines)}';
  static const openSavedHint = 'Open a saved session to read or copy it.';
  static String started(String date, String time, int lines) =>
      'Started $date, $time, ${lineCount(lines)}';
  static String lineCount(int lines) => lines == 1 ? '1 line' : '$lines lines';
  static String errors(int n) => n == 1 ? '1 error' : '$n errors';
  static String warnings(int n) => n == 1 ? '1 warning' : '$n warnings';
  static const following = 'Following new lines';
  static const warn = 'WARN';
}

/// Game detail dialog, progress labels and ROM badges.
abstract final class GameStrings {
  // Achievement type marks.
  // -- Achievement types
  static const winCondition = 'Win condition';
  static const progression = 'Progression';
  static const missable = 'Missable';

  // -- Game detail dialog
  static const noCredentials =
      'Sign in to RetroAchievements in Settings to see achievements';
  static const achievementsLoadFailed = "Couldn't load achievements";
  static const favorited = 'Favorited';
  static const favorite = 'Favorite';
  static const achievements = 'Achievements';
  static const points = 'Points';
  static const players = 'Players';
  static const developer = 'Developer';
  static const publisher = 'Publisher';
  static const genre = 'Genre';
  static const released = 'Released';
  static const rating = 'Rating';
  static const setCreated = 'Set created';
  static const setUpdated = 'Set updated';
  static const yourProgress = 'Your progress';
  static String lastPlayed(String date) => 'Last played $date';
  static const noAchievementsInSet = 'No achievements in this set';
  static const effortPrefix = 'Effort to master: about ';
  /// [effort] comes digit-grouped ("48,264").
  static String effortPoints(String effort) => '$effort RetroPoints';
  static const effortSuffix = ' still to earn';
  static const forMastery = ' for mastery';
  static String pointsShort(int points) => '$points pts';
  static String pointsLong(int points) =>
      '$points point${points == 1 ? '' : 's'}';
  static String shortDate(DateTime dt) =>
      '${_months[dt.month - 1]} ${dt.day}, ${dt.year}';
  static String badgeTooltip(String title, int points) =>
      '$title, ${pointsLong(points)}';
  static const pointsEarned = 'Points earned';
  static const playersOnRa = 'Players on RetroAchievements';
  static const playersOnRaShort = 'Players on RA';
  static const gameDetails = 'Game details';
  static const aboutThisGame = 'About this game';
  static String shownTapOne(int shown, int total) =>
      '$shown of $total shown. Tap one for details.';
  static const zoomBoxArt = 'Zoom box art';
  static String fileLocation(String size, String dir) => '$size in $dir';
  static const grid = 'Grid';
  static const list = 'List';
  static String earnedShown(int shown, int earned) =>
      '$shown of $earned earned shown';
  static String earnedOfTotal(int earned, int total) =>
      '$earned of $total earned';
  static String showAll(int total) => 'Show all $total';
  static String moreInFullSet(int earned, int locked) {
    final parts = [
      if (earned > 0) '$earned more earned',
      if (locked > 0) '$locked locked',
    ].join(' and ');
    return '$parts achievement${earned + locked == 1 ? ' is' : 's are'} '
        'in the full set.';
  }
  static String earnedCardDate(String date) => 'Earned $date.';
  static const notEarnedYet = 'Not earned yet.';
  static String earnedByPlayers(String count, int? percent) =>
      ' Earned by $count players${percent == null ? '' : ' ($percent%)'}.';
  static const beatenHardcore = 'Beaten in hardcore';
  static const beatenSoftcore = 'Beaten in softcore';
  static const masteredAward = 'Mastered';
  static const completedAward = 'Completed in softcore';

  // -- Progress
  static const completedSet = "You've completed this set (softcore)";
  static const masteredSet = "You've mastered this set";
  static String closeToMastery(int remaining) =>
      'Close to mastery: $remaining '
      'achievement${remaining == 1 ? '' : 's'} to go';
  static String achievementsToGo(int remaining) =>
      '$remaining achievement${remaining == 1 ? '' : 's'} to go';
  static const mastered = 'Mastered';
  static const completed = 'Completed';
  static const beaten = 'Beaten';
  static const notStarted = 'Not started';
  static String progressCount(int earned, int total) => '$earned / $total';

  // -- Badges
  static const dupBadge = 'DUP';
  static const dupTooltip = 'Another copy of this game is in this folder.';
  static const hotBadge = 'HOT';
  static String hotTooltip(int? players) =>
      'Hot on RetroAchievements: '
      '$players players have earned achievements in this set.';
  static const noAchGameTooltip =
      'No achievements on RetroAchievements for this game.';
  static const noAchConsoleTooltip =
      'This console is not on RetroAchievements.';
  static const noAchBadge = 'NO ACH';
  static String achBadge(int count) => '$count ACH';
  static String moreTags(int count) => '+$count';
  static String switchFilesBadge(int count) => 'files: $count';
  static String switchFilesTooltip(int count) =>
      '$count files: base game, updates and DLC. '
      'Only the base game boots.';
  static String discsBadge(int count) => '$count';
  static String discsTooltip(int count) => '$count-disc game';
}

/// ROM actions menu, play-with, set emulator and delete confirmation.
abstract final class GameActionStrings {
  // -- Actions menu
  static const gameDetails = 'Game details';
  static const playWithMenu = 'Play with…';
  static const desktopShortcut = 'Create desktop shortcut (beta)';
  static const homeScreenShortcut = 'Add to home screen (beta)';
  static const reveal = 'Show in folder';
  static const copyPath = 'Copy path';
  static const searchGoogle = 'Search Google';
  static const openRaPage = 'RetroAchievements page';
  static const whyUnsupported = 'Why no achievements?';
  static const notDuplicate = 'Not a duplicate';
  static const syncProgress = 'Sync progress';
  static const excludeHelp =
      'Hides this file in RARM and skips it from now on. The file is not '
      'deleted, and you can undo this in Settings.';
  static const notDuplicateHelp =
      'RARM stops showing these files as copies of the same game';
  static const fetchHelp =
      'Reads the file to work out which game it is, and looks it up on '
      'RetroAchievements';
  static const syncProgressHelp =
      'Gets the achievements you earned in this game from RetroAchievements';
  static const fetch = 'Look up';
  static const addToPlaylist = 'Add to playlist…';
  static const delete = 'Delete';
  static const exclude = 'Exclude from scans';
  // The redesigned menu and details: Beta moves into a tag at the right.
  static const playLabel = 'Play';
  static String playDisc(int n) => 'Play disc $n';
  static String disc(int n) => 'Disc $n';
  static const chooseDisc = 'Choose the disc Play starts';
  static String discStarts(int n) => '${disc(n)}, Play starts this';
  static const betaTag = 'Beta';
  static const desktopShortcutLabel = 'Create desktop shortcut';
  static const desktopShortcutShort = 'Desktop shortcut';
  static const homeScreenShortcutLabel = 'Add to home screen';
  static const addToPlaylistShort = 'Add to playlist';
  static const moveToRecycleBin = 'Move to Recycle Bin';
  static String menuProgress(String? console, int? earned, int? total) => [
        ?console,
        if (earned != null && total != null && total > 0)
          '$earned of $total earned',
      ].join(', ');

  // -- Action results
  static const revealFailed = "Couldn't open the folder";
  static const pathCopied = 'Path copied';
  static const browserFailed = "Couldn't open browser";
  static String excluded(String fileName) => 'Excluded "$fileName"';
  static const launchFailed = "Couldn't start the game";
  static String openInFailed(String emulator, String error) =>
      "Couldn't open in $emulator: $error";
  static const unknownConsole =
      "RARM doesn't know which console this game is for. Set it in Settings, "
      'under Systems.';
  static const thisSystem = 'this system';
  static String noLaunchCommand(String emulator) =>
      '$emulator has no launch command for this system.';
  static const homeShortcutAdded = 'Shortcut added to your home screen.';
  static String shortcutFailed(String error) =>
      "Couldn't create shortcut: $error";
  static const desktopShortcutsWindowsOnly =
      'Desktop shortcuts are only available on Windows.';
  static const launchCommandFailed =
      "RARM couldn't work out how to start this game.";
  static const desktopShortcutFailed = "Couldn't create the shortcut.";
  static const desktopShortcutCreated = 'Shortcut created on your Desktop.';
  static const deleteFailed = "Couldn't delete file";

  // -- Why unsupported dialog
  static const whyUnsupportedBody =
      "RetroAchievements doesn't know this exact file. The usual reasons:\n\n• "
      'It is another region or revision, such as a European version where '
      'the American one is supported.\n• It is a bad copy, a hack or a '
      'translation.\n• The game has no achievements yet.\n• It needs a patch '
      'first.\n\nThe list of supported games shows which versions work.';
  static const close = 'Close';
  static const openSupportedList = 'Open the supported games';

  // -- Play with dialog
  static const playWithTitle = 'Play with';
  static String emulatorsFor(String console) =>
      'Emulators you added for $console:';
  static const cancel = 'Cancel';

  // -- Set emulator dialog
  static String setEmulatorTitle(String console) => 'Set emulator for $console';
  static const noEmulatorsAndroid =
      'No emulators added yet. Pick an installed app below. '
      'This system will use it for every game in the folder.';
  static const noEmulatorsDesktop =
      'No emulators added yet. Browse for one below. This '
      'system will use it for every game in the folder.';
  static const pickEmulator = 'Pick the emulator that plays this console.';
  static const pickApp = 'Pick app…';
  static const browseExe = 'Browse for exe';

  // -- Delete confirmation
  static const deleted = 'Deleted';
  static const movedToRecycleBin = 'Moved to Recycle Bin';
  static const permanentlyDeleteVerb = 'Permanently delete';
  static const moveVerb = 'Move';
  static const toRecycleBin = ' to the Recycle Bin';
  static String deleteFiles(String verb, int files, String suffix) =>
      '$verb $files file${files == 1 ? '' : 's'}$suffix?';
  static String deleteDiscs(
    String verb,
    int discs,
    String? name,
    String suffix,
  ) => "$verb all $discs discs of '$name'$suffix?";
  static String deleteOne(String verb, String? name, String suffix) =>
      "$verb '$name'$suffix?";
  static const deletePermanentlyTitle = 'Delete permanently?';
  static const moveToRecycleBinTitle = 'Move to Recycle Bin?';
}

/// The folders the library is made of: Settings and the setup wizard.
abstract final class LibraryFolderStrings {
  static const none = 'No folder added yet.';
  static const add = 'Add folder';
  static const addHelp = 'Pick a folder that has one subfolder per system';
  static const find = 'Find folder';
  static const findHelp =
      'Use this when the folder moved or its drive has another letter. '
      'Everything RARM knows about its games comes along.';
  static const removeTooltip = 'Remove folder';
  static const notFound = 'Folder not found.';
  /// Follows [notFound] on its line.
  static String gamesStay(int games) => games == 1
      ? ' Its game stays in the library.'
      : ' Its ${ArtworkStrings._count(games, 'game')} stay in the library.';
  static const notScanned = 'No games found yet';
  static String counts(int systems, int games) =>
      '${ArtworkStrings._count(systems, 'system')}, '
      '${ArtworkStrings._count(games, 'game')}';
  static const added = 'Folder added. Scan it to see its games.';
  static const scan = 'Scan now';

  // -- Remove
  static const removeTitle = 'Remove this folder from the library?';
  static String removeBody(String folder, int games) =>
      '$folder\n\n'
      '${games == 0 ? '' : 'RARM stops showing ${games == 1 ? 'its game' : 'its ${ArtworkStrings._count(games, 'game')}'}. '}'
      'No file is deleted. Add the folder again to get everything back.';

  // -- Find
  static String findTitle(String folder) => 'Where is $folder now?';
  static const found = 'Folder found. Everything about its games came along.';
  static String otherFolder(String folder) =>
      'None of the systems from $folder are in that folder. If it is a '
      'different one, use Add folder.';

  static String clash(FolderClash clash, String other) => switch (clash) {
        FolderClash.same => '$other is already in the list.',
        FolderClash.inside =>
          'That folder is inside $other, which is already in the list.',
        FolderClash.around =>
          'That folder contains $other, which is already in the list. Remove '
              'that one first.',
      };

  // -- A game while its folder can't be found
  static const offlineTitle = 'Not connected';
  static String offlineBody(String folder) =>
      "RARM can't find $folder right now. Connect its drive to play this game. "
      'If the folder is somewhere else now, use Find folder in Settings.';
  static String needsFile(String folder) =>
      "RARM can't find $folder. Connect its drive and try again.";
}

/// Settings tab.
abstract final class SettingsStrings {
  static String backupFileName(DateTime day) =>
      'rarm-backup-${day.toIso8601String().split('T').first}.zip';
  // -- Screen
  static const title = 'Settings';
  static const libraryPage = 'Library';
  static const artworkPage = 'Artwork';
  static const modesPage = 'Modes';
  static const lookPage = 'Look';
  static const accountsAbout = 'RetroAchievements, ScreenScraper';
  static const accountsIntro =
      'RetroAchievements has the achievements, ScreenScraper has artwork.';
  static const libraryAbout = 'Folders and what a scan skips';
  static const libraryIntro =
      'Where your games are, and what to leave out of a scan.';
  static const artworkAbout = 'Get pictures, pick which one shows';
  static const artworkIntro =
      'Get the pictures, then pick which one shows first.';
  static const modesAbout = 'What Cleaning and Kiosk show';
  static const lookAbout = 'Theme and size';
  static const lookIntro = 'Changes the whole app right away.';
  static const systemsAbout = 'Which emulator starts each system';
  static const systemsIntro =
      'Add your emulators, then pick one for each system.';
  static const dataAbout = 'Back up, restore, delete';
  static const dataIntro =
      'Keep a copy of everything RARM saved, or start over.';
  static const systems = 'Systems';
  static const changesSave = 'Changes save as you go';

  // -- Account
  static const accountsTitle = 'Accounts';
  static const retroAchievements = 'RetroAchievements';
  static const notSignedIn = 'Not signed in';
  static const accountHelp =
      'Web API key from retroachievements.org → Settings → Applications → Web API Key.';
  static const accountHelpPhone =
      'From retroachievements.org, Settings, Applications, Web API Key.';
  static const apiKeyLabel = WizardStrings.apiKeyLabel;

  // -- Library folder
  static const libraryFoldersTitle = 'Library folders';
  static const libraryFoldersHelp =
      'Each folder holds one subfolder per system. They can be on different '
      'drives.';

  // -- Scan filters
  static const scanFiltersTitle = 'Scan filters';
  static const scanFiltersHelp =
      'Separate entries with commas. RARM skips other extensions and never '
      'scans ignored folders.';
  static const extensionsLabel = 'Extensions';
  static const extensionsHint = 'chd, nds, gb, gba, ...';
  static const resetExtensionsTooltip =
      'Puts back the extensions the app ships with. Your edits are lost.';
  static const resetExtensionsButton = 'Reset to defaults';
  static const ignoredFoldersLabel = 'Ignored folders';
  static const ignoredFoldersHint = 'BIOS, Saves, Cheats';
  static const ignoredFoldersHelp =
      'Folder names to skip anywhere in the library, separated by commas.';
  static const excludedFilesLabel = 'Excluded files';
  static const excludedFilesHint = r'C:\roms\snes\bad-dump.sfc';
  static const excludedFilesHintPhone =
      '/storage/emulated/0/Roms/snes/bad-dump.sfc';
  static const excludedFilesHelp =
      'One full path per line. RARM hides and skips these files but does not '
      'delete them.';

  // -- Look
  static const fullSystemNamesHelp =
      'Show the full system name, like "Super Nintendo", or the name of its '
      'folder, like "snes".';
  static const fullSystemNamesSwitch = 'Show full system names';
  static const combineSystemsSwitch = 'Combine systems';
  static const combineSystemsHelp =
      'Show folders of the same console as one card in Library.';
  static const uiScaleTitle = 'UI scale';
  static const uiScaleHelp = 'Makes everything in the app larger or smaller.';

  // -- Clicking a game
  static const romTapTitle = 'Clicking a game';
  static const romTapHelp =
      'What a click on a game does. Right-click a game for the other one. '
      'Ctrl or Shift and a click still select several.';
  static const romTapTitlePhone = 'Tapping a game';
  static const romTapDetail = 'Details';
  static const romTapPlay = 'Play';

  // -- Game pictures
  static const gameArtTitle = 'Game pictures';
  static const gameArtHelp =
      'Drag to set which picture each game shows in Library, on Home and in '
      'lists: the first one it has. New shortcuts use the same picture. A '
      'cover you picked always comes first.';
  static const dragToReorder = 'Drag to reorder, or press Alt+Up or Alt+Down';
  static const iconRetroAchievements = 'RetroAchievements icon';
  static const iconMedia = 'Cartridge or disc';
  static const iconCover = 'Cover';
  static const iconScreenshot = 'Screenshot';
  static const iconLogo = 'Logo';
  static const iconFanArt = 'Fan art';

  // -- What each mode shows and does
  static const listsGroup = 'Game lists';
  static const systemsGroup = 'In Library';
  static const tabsGroup = 'Menu tabs';
  static const toolsGroup = 'Tools';
  static const duplicatesSwitch = 'Duplicate games';
  static const duplicatesHelp =
      'Every copy of a game in a folder. Off shows one of each.';
  static const scanSwitch = 'Scan and update';
  static const scanSwitchHelp =
      'The scan button, updating a game or folder, and the scan report.';
  static const selectSwitch = 'Select several games';
  static const selectSwitchHelp =
      'Pick games to change together in one step.';
  static const deleteSwitch = 'Delete and exclude';
  static const deleteSwitchHelp =
      'Deleting game files and leaving games out of scans. Cull and Storage '
      'have their own delete buttons.';
  static const achievementCountSwitch = 'Achievement count';
  static const achievementCountHelp =
      'The ACH badge, earned/total and the progress bar.';
  static const hotBadgeSwitch = 'Hot badge';
  static const hotBadgeHelp =
      'Marks the games most people play on RetroAchievements.';
  static const noAchievementsBadgeSwitch = 'No-achievements badge';
  static const noAchievementsBadgeHelp =
      'Marks games that have no achievements yet.';
  static const fileTagsSwitch = 'File name tags';
  static const fileTagsHelp =
      'Tags such as region, HACK or ENG, read from the file name.';
  static const folderDetailsSwitch = 'Folder names and sizes';
  static const folderDetailsHelp =
      'The folder name on each system, and the size of systems, lists and '
      'games.';
  static const layoutLabel = 'Layout';
  static const layoutHelp =
      'Keep games as a list or a grid. Both lets you switch in the toolbar.';
  static const layoutFollow = 'Both';
  static const layoutList = 'List';
  static const layoutGrid = 'Grid';

  // -- Theme
  static const themeTitle = 'Theme';
  static String themeNote(int count, String fallback) =>
      '$count themes. $fallback is the default.';
  static String themeCount(int count) => '$count themes';

  // -- Data
  static const dataTitle = 'Backup and data';
  static const backupTooltip =
      'Saves your scan results, imported details, artwork, playlists and '
      'settings in one zip file. ROM files, your API key and your '
      'ScreenScraper sign-in are not in it.';
  static const backupTitle = 'Back up';
  static const backupButton = 'Create backup';
  static const restoreTooltip =
      'Replaces what RARM has now with what is in a backup zip. Your API key '
      'and ScreenScraper sign-in stay. Restart the app afterwards.';
  static const restoreTitle = 'Restore';
  static const restoreButton = 'Restore backup';
  static const deleteDataTooltip =
      'You choose what goes: scan results, playlists, imported details or '
      'saved artwork. Your ROM files, settings and sign-ins stay.';
  static const deleteDataTitle = 'Delete';
  static const deleteDataButton = 'Delete data';
  static const backupDialogTitle = 'Back up library';
  static const backupStarted =
      'Backing up, this can take a while on a large library.';
  static String backupSaved(String path) => 'Backup saved to $path';
  static const backupFailed =
      'Backup failed. See the log for details.';
  static String dataDeleted(int deleted, int total) =>
      'Deleted $deleted of '
      '$total kinds of data.';
  static const deleteDataFailed =
      'Couldn\'t delete everything. See the log for details.';

  // -- Setup
  static const setupAbout = 'Account, folders, mode and theme';
  static const setupWizardButton = 'Run setup again';

  // -- About
  static String versionLine(String version) => 'Version $version';
  static String version(String version, String build) => 'v$version+$build';

  // -- Emulators
  static const emulatorsTitle = 'Emulators';
  static const emulatorsHelpAndroid =
      'The emulator apps you have. Each system below uses one of them when '
      'you press Play.';
  static const emulatorsHelpDesktop =
      'The emulators you have. Each system below uses one of them. Add '
      'RetroArch and RARM picks the core for most systems. Dolphin, PCSX2, '
      'DuckStation and PPSSPP connect to their own systems.';
  static const launchFullscreen = 'Launch games in fullscreen';
  static const noEmulators = 'None yet, add one below.';
  static const changeAppTooltip = 'Choose another app';
  static const changeExeTooltip = 'Choose another program file';
  static const removeTooltip = 'Remove';
  static const extraArgsLabel =
      "Extra arguments, for all of this emulator's systems";
  static const addEmulatorApp = 'Add emulator (pick app)';
  static const addEmulatorExe = 'Add emulator';
  static const addEmulatorExeHelp = "Pick the emulator's program file yourself";
  static const scanning = 'Scanning…';
  static const detectEmulators = 'Detect installed emulators';
  static const detectEmulatorsHelp =
      'Looks in the usual places on this computer. You choose which of the '
      'emulators it finds to add.';
  static const scanEmulatorFolder = 'Search a folder';
  static const scanEmulatorFolderHelp =
      'Looks for emulators in a folder you pick, for ones you keep somewhere '
      'else';
  static String emulatorAdded(String name) =>
      'Added $name. Connected its default systems below.';
  static const noNewEmulatorApps = 'No new emulator apps found.';
  static const noNewEmulatorsInFolder =
      'No new emulators found in that folder.';
  static const noNewEmulatorsInstalled =
      'No new emulators found in the usual places. If you keep one somewhere '
      'else, scan its folder or add it by hand.';
  static const foundEmulatorsTitle = 'Found on this PC';
  static const foundInFolderTitle = 'Found in that folder';
  static const foundInShortcut = 'Shortcut';
  static const foundInEmuDeck = 'EmuDeck';
  static const foundInSteam = 'Steam';
  static const foundInFlatpak = 'Flatpak';
  static const foundInAppImage = 'AppImage';
  static String foundAt(String? source, String path) =>
      source == null ? path : '$source: $path';
  static String savedPathGone(String found) =>
      'Saved path is gone. Found $found';
  static const savedDriveMissing =
      'The one you added is on a drive that is not connected. Adding this one '
      'keeps both.';
  static const useThisPath = 'Use this path';
  static const useThisPathHelp =
      'The emulator moved. RARM starts it from here from now on, with the '
      'same settings.';
  static const addFound = 'Add';
  static const dismissFound = 'Dismiss';
  static const dismissFoundHelp =
      'Close this list without adding anything more';
  static String emulatorsAdded(Iterable<String> names) =>
      'Added ${names.join(', ')}. '
      'Connected their default systems below.';
  static String emulatorExeDialogFor(String name) =>
      'Choose the emulator executable for $name';
  static String emulatorUpdated(String name) => 'Updated $name.';

  // -- Emulator pickers
  static const emulatorExeDialog = 'Choose the emulator executable';
  static const filePickerFailed = "Couldn't open file picker";
  static const emulatorFolderDialog =
      'Select the folder your emulators live in';
  static const folderPickerFailed = "Couldn't open folder picker";
  static const appPickerTitle = 'Pick an emulator app';
  static const noApps = 'No apps found.';
  static const cancel = 'Cancel';

  // -- Systems
  static const systemsHelp =
      'Set the console for each folder. RARM uses it to look the games up, '
      'so with a wrong one they have no achievements. After you set a disc '
      'system such as PS1, PSP or Saturn, scan again.';
  static const noSystems =
      'No scanned systems yet. Add a library folder under General, scan it, '
      'then come back to set its consoles.';
  static const noRetroAchievements = 'No RetroAchievements';
  static String systemStats(int games, String size) => '$games games · $size';
  static const consoleLabel = 'Console';
  static String consoleAuto(String detected) => 'Auto ($detected)';
  static String consoleAutoDetect(String detected) => 'Auto-detect ($detected)';
  static const consoleNotRecognised = 'not recognised';
  static String consoleId(int id) => 'id $id';
  static const pickConsoleFirst =
      'Pick a console above before connecting an emulator.';
  static const emulatorLabel = 'Emulator';
  static const noEmulatorsAdded =
      'None yet. Add one under Emulators.';
  static const emulatorNotSet = 'Not set';
  static const coreLabel = 'RetroArch core';
  static const coreNote =
      'Black screen? Pick a core you have installed in RetroArch.';
  static const sharedConsole = 'Shared with the other folders on this console.';
  static const argumentsLabel = 'Arguments ({file.path} is the ROM)';
  static const argumentsRowLabel = 'Arguments';
  static const argumentsHint = '{file.path} is the ROM';
  static String systemsNote(int systems, List<String> folders) =>
      '$systems folder${systems == 1 ? '' : 's'} in '
      '${folders.length == 1 ? folders.single : '${folders.length} library folders'}';
  static String emulatorsNote(int count) => '$count added';

  // -- Clear data
  static const clearDataTitle = 'Delete data';
  static const clearDataHelp =
      'Pick what to delete. Your ROM files, settings and sign-ins stay.';
  static const clearEverything = 'Everything';
  static const clearScans = 'Scan results';
  static const clearScansCost =
      'Every hash, match and achievement count, and the history on the '
      'Storage page. You will need to scan your whole library again.';
  static const clearPlaylists = 'Playlists and favorite systems';
  static const clearPlaylistsCost =
      'Favorites, Played, Trash and your own playlists. Your Cull choices go '
      'too, because these playlists hold them.';
  static const clearCullVerdicts = 'Cull choices';
  static const clearCullVerdictsCost =
      'Which games you already decided on in Cull. They come up there again. '
      'Playlists keep what Cull put in them.';
  static const clearScrapedData = 'Imported and downloaded artwork';
  static const clearScrapedDataCost =
      'Covers and descriptions taken from other apps, like Skraper or ES-DE, '
      'or downloaded. You can get them again, but not covers you chose by hand.';
  static const clearRaData = 'Downloaded RetroAchievements data';
  static const clearRaDataCost =
      'The game lists RARM keeps. It downloads them again at the next '
      'update, so delete them if games are matched wrongly.';
  static const clearArtwork = 'Cached artwork';
  static const clearArtworkCost =
      'Covers and achievement icons. RARM downloads them again when needed.';
  static const clearDataConfirm = 'Delete';

  // -- Credentials prompt
  static const credentialsMissing =
      'Sign in to RetroAchievements in Settings first.';
}

/// Theme picker, mode toggle and UI scale.
abstract final class AppearanceStrings {
  // -- Mode toggle
  static const modeInUse = 'Mode in use';
  static const modeInUseHelp = 'Both modes keep their choices when you switch.';
  static const modeHelp =
      'Each mode keeps its own choices. Kiosk starts with the cleanup tools '
      'off, so you can hand the app to someone else.';
  static const modeCleaning = 'Cleaning';
  static const modeKiosk = 'Kiosk';
}

/// Theme names in the theme picker.
abstract final class ThemeStrings {
  /// [label] with a zero-width space, so a narrow card breaks the long name
  /// between its words.
  static String breakable(String label) =>
      label.replaceFirst('RetroAch', 'Retro\u200BAch');
  static const indigo = 'Indigo';
  static const berry = 'Berry';
  static const dreamcast = 'Dreamcast';
  static const snes = 'SNES';
  static const retroAchievements = 'RetroAchievements';
  static const oled = 'OLED';
  static const github = 'GitHub';
  static const gameboy = 'Game Boy';
  static const lavenderLight = 'Lavender Light';
  static const slate = 'Slate';
  static const monochrome = 'Monochrome';
  static String uiScale(double scale) => '${(scale * 100).round()}%';
}

/// Sort dropdown labels (library grid and folder view).
abstract final class SortStrings {
  static const name = 'Name';
  static const size = 'Size';
  static const files = 'Files';
  static const system = 'System';
  static const achievements = 'Achievements';
  static const progress = 'Progress';
  static const lastPlayed = 'Last played';
  static const leastPlayed = 'Least played';
}

/// ROM status wording and fetch outcomes shown on rows, chips and cells.
abstract final class RomStatusStrings {
  static const notFetched = 'Not looked up';
  static const checking = 'Checking...';
  static const supported = 'Supported';
  static const noAchievements = 'No achievements';
  static const badFormat = 'Bad format';
  static const error = 'Error';
  static const notOnRa = 'Not on RetroAchievements';
  static String gamePlaceholder(int? gameId) => 'Game #$gameId';
  static String hashFailed(int consoleId) =>
      "Couldn't read this file as a game for console $consoleId";
  static const syncFailed =
      "Couldn't update your progress. Nothing was changed.";
  static const syncEmpty =
      'RetroAchievements sent no progress. Nothing was changed.';
  static const noConsoleMapping = 'console not set';
  static String consoleNotOnRa(String? console) =>
      "$console isn't on RetroAchievements";
  static const unknownSystem = 'Unknown';
  // Switch file parts.
  static const partBase = 'Base';
  static String partBaseKind(String extension) => 'Base $extension';
  static const partDlc = 'DLC';
  static String partDlcNumbered(int n) => 'DLC $n';
  static const partUpdate = 'Update';
  static String partUpdateVersion(String version) => 'Update $version';
}

/// 3DS files an emulator can't start as they are.
abstract final class N3dsStrings {
  static const fileOlder = 'Azahar has an older version';
  static const fileNotInstalled = 'Not installed in Azahar';
  static const gameInstalled = 'Installed in Azahar';
  static const gameInstalledBody =
      "Start it from Azahar's own game list. Only a .cci or .3ds file starts "
      'from here.';
  static const encrypted = 'This file is encrypted';
  static const encryptedBody =
      "3DS emulators like Azahar can't open it. It can still work on a 3DS "
      'with custom firmware, where GodMode9 can also decrypt it.';
  static const mislabelled = 'Marked as encrypted';
  static const _mislabelled =
      'The game inside is decrypted, but the file still says it is encrypted, '
      'so Azahar refuses it. ';
  static const mislabelledBody = '$_mislabelled'
      'To correct that, open Storage, ROM tools, and choose Repair 3DS files.';
  static const mislabelledKioskBody = '$_mislabelled'
      'Repair 3DS files on the Storage page corrects that. Storage is hidden in Kiosk mode.';
  // A package has checksums over its contents, so RARM can't correct the mark.
  static const mislabelledPackageBody =
      '${_mislabelled}Decrypt it again with an up to date tool.';
  static const install = 'Needs installing first';
  static const installGameBody =
      "3DS emulators don't start .cia files. Install it with Install CIA in "
      "Azahar, then start the game from Azahar's list. A .cci or .3ds file "
      'starts right away.';
  static const installPartBody =
      'Install it with Install CIA in Azahar. The game then uses it by itself.';
}

/// Files RetroAchievements knows but doesn't accept for achievements.
abstract final class RomVersionStrings {
  static const wrong = 'Wrong ROM version';
  static const untested = 'Untested ROM version';
  // Where a tile has no room for the whole line.
  static const wrongShort = 'Wrong version';
  static const untestedShort = 'Untested version';
  static const needsPatch = 'Needs a patch';
  static String achievements(int n) =>
      n == 1 ? '1 achievement' : '$n achievements';

  // -- Notice in the game details
  static const title = "You can't earn achievements with this ROM";
  static const wrongBody =
      'RetroAchievements has this game, but not this version of it.';
  static const untestedBody =
      'RetroAchievements has this game, but nobody has tested this version '
      'of it yet.';
  static const needsPatchBody =
      'RetroAchievements has this game, but this version needs a patch first.';
  static const seeVersions = 'See supported versions';
  static const seeVersionsHelp =
      'Opens the list of files that work for this game on RetroAchievements';
  static const checkAgain = 'Check again';
  static const checkAgainHelp =
      'Asks RetroAchievements whether it accepts this file now';
  static String withSupported(int n) =>
      '${achievements(n)} with a supported version';
  static const nowSupported = 'This ROM works with achievements now.';
  static const stillUnsupported = 'No change on RetroAchievements yet.';
  static const checkFailed =
      "Couldn't check. Are you connected to the internet?";
}

/// Built-in playlists and the favorites toggle message.
abstract final class BuiltinPlaylistStrings {
  static const favorites = 'Favorites';
  static const played = 'Played';
  static const wantToPlay = 'Want to Play';
  static const trash = 'Trash';
  static String addedToFavorites(int n) => 'added $n to Favorites';
  static String removedFromFavorites(int n) => 'removed $n from Favorites';
  static const noChanges = 'No changes';
}

/// Play Next shelf titles.
abstract final class PlayNextRowStrings {
  static const other = 'Other';
  static const allConsoles = 'All consoles';
}

/// ROM tag chips parsed from file names.
abstract final class RomTagStrings {
  static const good = 'GOOD';
  static const usa = 'USA';
  static const hack = 'HACK';
  static const homebrew = 'HOMEBREW';
  static const subset = 'SUBSET';
  static const bonus = 'BONUS';
  static const proto = 'PROTO';
  static const beta = 'BETA';
  static const demo = 'DEMO';
  static const badDump = 'BAD DUMP';
  static const overdump = 'OVERDUMP';
  static const checksum = 'CHECKSUM';
  static const fixed = 'FIXED';
  static const pirate = 'PIRATE';
  static const trainer = 'TRAINER';
  static const badChecksum = 'BAD SUM';
  static const alternate = 'ALT';
  static const sram = 'SRAM';
  static const unlicensed = 'UNL';
}

/// Exported library reports (Markdown, CSV and PDF).
abstract final class ExportStrings {
  static const name = 'Name';
  static const hasAchievements = 'Has achievements';
  static const progress = 'Progress';
  static const size = 'Size';
  static const yes = 'Yes';
  static const no = 'No';
  static String systemTitle(String system) => '$system library';
  // Library health report.
  static const healthTitle = 'Library report';
  static const metric = 'Metric';
  static const count = 'Count';
  static const totalRoms = 'Total ROMs';
  static const supported = 'Supported';
  static const unsupported = 'Unsupported';
  static const notFetched = 'Not looked up';
  static const withProgress = 'With progress';
  static const systems = 'Systems';
  static const perSystem = 'Per system';
  static const system = 'System';
  static const games = 'Games';
  static const scanned = 'Scanned';
}

/// A size at the end of a summary, or nothing while sizes are hidden.
String _after(String? size) => size == null ? '' : ', $size';
