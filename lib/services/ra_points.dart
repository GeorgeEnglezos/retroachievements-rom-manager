import 'credentials.dart';
import 'log_service.dart';
import 'ra_service.dart';

Future<int?>? _points;

/// The user's RetroAchievements points, asked for once while the app runs.
/// Null without an account or an answer, and then asked for again next time.
Future<int?> loadRaPoints() => _points ??= _load().then((points) {
      if (points == null) _points = null;
      return points;
    });

Future<int?> _load() async {
  final creds = await savedCredentials();
  if (creds == null) return null;
  try {
    return await RaService(username: creds.$1, apiKey: creds.$2).getPoints();
  } catch (e) {
    LogService.debug('RaPoints', 'cannot load points: $e');
    return null;
  }
}
