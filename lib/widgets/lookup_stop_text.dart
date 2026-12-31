import '../services/scraper/artwork_site.dart';
import '../services/scraper/screenscraper.dart';
import '../strings.dart';

/// The name of the site called [id].
String siteName(String id) => id == ScreenScraper.siteId
    ? ArtworkStrings.screenScraper
    : ArtworkStrings.theGamesDb;

/// Why the site called [id] stopped answering. [usedUp] overrides the words for
/// a limit that was reached.
String lookupStopText(String id, LookupStop stop, {String? usedUp}) =>
    switch (stop) {
      LookupStop.limitReached =>
        usedUp ??
            (id == ScreenScraper.siteId
                ? ArtworkStrings.dayUsedUp
                : CoverStrings.monthUsedUp),
      LookupStop.keyRefused => ArtworkStrings.keyRefused(siteName(id)),
      LookupStop.signInRefused => ArtworkStrings.signInRefused,
      LookupStop.unreachable => ArtworkStrings.unreachable(siteName(id)),
    };
