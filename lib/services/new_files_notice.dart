import 'package:flutter/foundation.dart';

/// Files found on disk since the last scan, with the action that fetches them.
typedef NewFilesNotice = ({int count, VoidCallback onFetch});

/// The boot re-walk's "N new files found" offer, shown in the desktop side
/// menu. Null when there is nothing to offer. The Library screen publishes it;
/// starting a library fetch clears it.
final ValueNotifier<NewFilesNotice?> newFilesNoticeListenable =
    ValueNotifier(null);
