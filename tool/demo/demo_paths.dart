import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

/// Moves every app storage folder under [root], so a launcher in this folder
/// can't write into the real app's.
class DemoPaths extends PathProviderPlatform {
  final String root;
  DemoPaths(this.root);

  // Created on demand: the app assumes these exist, as the real ones do.
  Future<String?> _dir(String name) async =>
      (await Directory(p.join(root, name)).create(recursive: true)).path;

  @override
  Future<String?> getApplicationSupportPath() => _dir('support');
  @override
  Future<String?> getApplicationDocumentsPath() => _dir('documents');
  @override
  Future<String?> getApplicationCachePath() => _dir('cache');
  @override
  Future<String?> getTemporaryPath() => _dir('temp');
  @override
  Future<String?> getDownloadsPath() => _dir('downloads');
}
