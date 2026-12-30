import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/rom_result.dart';
import '../services/couch_rows.dart';
import '../services/home_dashboard.dart' show loadMatchedGames;
import '../services/library.dart';
import '../services/playlist_store.dart';
import '../services/scraper/scraped_store.dart';
import '../services/settings_bus.dart';
import '../widgets/bigpicture/couch_shelves.dart';
import '../widgets/game_detail_dialog.dart';
import '../widgets/page_header.dart';
import '../widgets/phone_header.dart';
import '../theme/ui_tokens.dart';
import '../strings.dart';

/// "What should I play next?": a grid of consoles (plus "All consoles"), each
/// listing its top games, most-played first. Tapping a cover opens its detail
/// dialog.
class RecommendationsScreen extends StatefulWidget {
  const RecommendationsScreen({super.key});

  @override
  State<RecommendationsScreen> createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends State<RecommendationsScreen> {
  final PlaylistStore _store = PlaylistStore();
  List<RomResult>? _games;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    ScrapedStore.instance.load();
    settingsChanged.addListener(_load);
    Library.instance.addListener(_scheduleLoad);
    _load();
  }

  @override
  void dispose() {
    settingsChanged.removeListener(_load);
    Library.instance.removeListener(_scheduleLoad);
    _debounce?.cancel();
    super.dispose();
  }

  // A scan saves once per system in a burst; coalesce like the other tabs.
  void _scheduleLoad() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load() async {
    final (games, _) = await loadMatchedGames();
    if (!mounted) return;
    setState(() => _games = games);
  }

  void _open(RomResult rom) {
    openRomOnTap(context, rom,
        store: _store, onDeleted: _load, onPlaylistChanged: _load);
  }

  @override
  Widget build(BuildContext context) {
    final games = _games;
    final body = games == null
        ? const Center(child: CircularProgressIndicator())
        : Builder(builder: (context) {
            final rows = playNextRows(games);
            return ConsoleBrowser(
              rows: rows.consoles,
              overall: rows.overall,
              onOpen: _open,
              emptyMessage: PlayNextStrings.emptyMessage,
            );
          });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (context.hasSideMenuLayout)
          const PageHeader(
            title: ShellStrings.navPlayNext,
            subtitle: PlayNextStrings.subtitle,
          )
        else
          const PhoneHeader(title: ShellStrings.navPlayNext),
        Expanded(child: body),
      ],
    );
  }
}
