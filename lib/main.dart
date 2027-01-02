import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/app_mode.dart';
import 'services/play_view.dart';
import 'services/rom_tap.dart';
import 'services/game_art.dart';
import 'services/home_layout.dart';
import 'services/app_theme.dart';
import 'services/display_name.dart';
import 'services/library.dart';
import 'services/library_folders.dart';
import 'services/log_service.dart';
import 'services/pref_keys.dart';
import 'services/ra_service.dart';
import 'services/ui_scale.dart';
import 'services/side_menu.dart';
import 'services/single_instance.dart';
import 'theme/ui_theme.dart';
import 'widgets/app_shell.dart';
import 'widgets/gamepad_navigator.dart';
import 'widgets/phone_header.dart';
import 'widgets/scan_progress_bar.dart';

void main() {
  // Run inside a guarded zone so uncaught async errors are logged as crashes.
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // Only one desktop instance may run; a second launch exits immediately.
    if (!await SingleInstance.acquire()) {
      exit(0);
    }
    await LogService.init();
    setRaUserAgentVersion((await PackageInfo.fromPlatform()).version);
    await nameModeListenable.init();
    await initCombineSystems();
    await appThemeListenable.init();
    await initUiScale();
    await appModeListenable.init();
    await romTapListenable.init();
    await initPlayView();
    await gameArtListenable.init();
    await HomeLayoutStore.instance.init();
    await initLibraryFolders();
    await initSideMenu();
    await Library.instance.init();
    final prefs = await SharedPreferences.getInstance();
    final setupDone = prefs.getBool(PrefKeys.setupDone) ?? false;

    // Flutter framework errors (build/layout/paint) → Logs tab as crashes.
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      // Known Flutter/Windows bug: RawKeyboard asserts when Alt arrives with
      // modifiers:0 (Windows omits the modifier flag on the Alt key itself).
      // Harmless. Keyboard state self-corrects on the next event.
      if (details.exception is AssertionError &&
          details.exceptionAsString().contains('keysPressed')) {
        return;
      }
      LogService.error(
        'FlutterError',
        details.exceptionAsString(),
        err: details.stack,
      );
      previousOnError?.call(details);
    };

    LogService.info('App', 'Retroachievements Rom Manager started');
    // ExcludeSemantics: Flutter's Windows accessibility bridge crashes on
    // route pop while a screen reader is attached. Trade-off: no screen
    // readers. Remove once Flutter ships the engine fix.
    runApp(
      ExcludeSemantics(
        child: MyApp(setupDone: setupDone),
      ),
    );
  }, (error, stack) {
    LogService.error('UncaughtError', error.toString(), err: stack);
  });
}

/// Browser-style zoom for the whole app. Shrinks the logical viewport by
/// [scale] so the UI reflows to the smaller size, then paints it back up to
/// fill the window: zooming in makes everything bigger and rewraps content,
/// rather than just cropping.
class UiZoom extends StatelessWidget {
  final double scale;
  final Widget child;

  const UiZoom({super.key, required this.scale, required this.child});

  @override
  Widget build(BuildContext context) {
    if (scale == 1.0) return child;
    final mq = MediaQuery.of(context);
    final logical = mq.size / scale;
    return MediaQuery(
      // Insets (safe areas, the on-screen keyboard) live in the same scaled
      // space as the size, so divide them too or padded content drifts.
      data: mq.copyWith(
        size: logical,
        padding: mq.padding / scale,
        viewPadding: mq.viewPadding / scale,
        viewInsets: mq.viewInsets / scale,
      ),
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(size: logical, child: child),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  final bool setupDone;

  const MyApp({super.key, required this.setupDone});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppTheme>(
      valueListenable: appThemeListenable,
      builder: (context, theme, _) {
        return MaterialApp(
        title: 'Retroachievements Rom Manager',
        debugShowCheckedModeBanner: false,
        // Mount the scan progress bar above the Navigator so it renders over
        // any route (home, folder view) while a background sweep runs.
        builder: (context, child) => GamepadNavigator(
          child: ValueListenableBuilder<double>(
            valueListenable: uiScaleListenable,
            builder: (context, scale, _) => UiZoom(
              scale: scale,
              child: Stack(
                children: [
                  PhoneFormTheme(
                    child: child!,
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SafeArea(top: false, child: ScanProgressBar()),
                  ),
                ],
              ),
            ),
          ),
        ),
        theme: uiTheme(theme.tokens),
        // Every mode uses the one responsive shell; big picture is that shell in
        // gaming trim, shown full-window and driven by the pad (the separate
        // couch shell was retired). AppShell listens to appModeListenable itself,
        // so a mode flip rebuilds it. First run opens setup over it.
        home: AppShell(showSetup: !setupDone),
        );
      },
    );
  }
}
