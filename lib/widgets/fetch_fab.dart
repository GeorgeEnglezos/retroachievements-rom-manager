import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/pref_keys.dart';
import '../services/scan_progress.dart';
import '../services/scan_run.dart';
import '../services/space_worker.dart';
import 'ra_image.dart';
import 'ui/ui_focusable.dart';
import '../strings.dart';

/// The one entry point for a fetch run, shared by the home screen and the
/// folder view so both look and behave the same. Shows the user's RA avatar
/// once it resolves, a refresh icon until then, and disables itself while any
/// run holds the progress bar (two runs would write the same index).
class FetchFab extends StatefulWidget {
  final VoidCallback onPressed;

  const FetchFab({super.key, required this.onPressed});

  @override
  State<FetchFab> createState() => _FetchFabState();
}

class _FetchFabState extends State<FetchFab> {
  String? _avatarPath;
  int? _avatarVersion;

  @override
  void initState() {
    super.initState();
    raAvatarListenable.addListener(_loadAvatar);
    _loadAvatar();
  }

  @override
  void dispose() {
    raAvatarListenable.removeListener(_loadAvatar);
    super.dispose();
  }

  Future<void> _loadAvatar() async {
    // Home refreshes these from RA in the background; read whatever it cached.
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(PrefKeys.raAvatarPath);
    final version = prefs.getInt(PrefKeys.raAvatarVersion);
    if (mounted) {
      setState(() {
        _avatarPath = path;
        _avatarVersion = version;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation:
          Listenable.merge([ScanProgress.instance, SpaceWorker.instance]),
      builder: (context, _) {
        final busy = ScanRun.busy;
        final path = _avatarPath;
        return UiFocusZoom(
          child: FloatingActionButton(
            heroTag: 'updateLibrary',
            tooltip: SpaceWorker.instance.running
                ? StorageStrings.waitForSpace
                : FetchStrings.fabTooltip,
            onPressed: busy ? null : widget.onPressed,
            // Fill the whole FAB with the avatar, clipped to the FAB's shape.
            // ponytail: 56/16 are the M3 default regular-FAB size and corner
            // radius; revisit if the FAB is ever themed or resized.
            child: path == null
                ? const Icon(Icons.refresh)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: RaImage(
                      url: raAvatarUrl(path, version: _avatarVersion),
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      error: Image.asset('assets/ra-icon.webp',
                          width: 56, height: 56),
                    ),
                  ),
          ),
        );
      },
    );
  }
}
