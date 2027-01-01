/// One game's details and artwork imported from another app, matched to a local
/// ROM by absolute file path. Separate from RA's [GameInfo]:
/// this only fills RA's gaps and supplies extra local images (reference-in-place:
/// [images] values are absolute paths on disk, rendered with Image.file).
class ScrapedGame {
  final String romPath; // absolute path of the matched ROM; the store key
  final String title; // empty when the app only had pictures
  final String? desc;
  final String? developer;
  final String? publisher;
  final String? genre;
  final String? releaseDate; // display string: 'YYYY' or 'YYYY-MM-DD'
  final String? players;
  final String? rating; // 0 to 1, as EmulationStation writes it

  /// image type -> absolute local file path. Keys: boxart, screenshot,
  /// marquee, title, fanart, miximage, box3d, media, support, video, [chosen]
  /// (the cover the user picked by hand, shown before any other), [icon],
  /// [added] ones, or the
  /// name of a Skraper media folder. Only files that exist.
  final Map<String, String> images;

  /// The tool that wrote this down, where many share one kind of file and the
  /// file says which. Only for showing what was found: it isn't saved.
  final String? tool;

  static const chosen = 'chosen';

  /// What the user made the game's icon: one of its other pictures, or with
  /// [raPrefix] one of RetroAchievements' own.
  static const icon = 'icon';
  static const raPrefix = 'ra:';

  /// A picture the user added by hand is called this and a number.
  static const added = 'added_';

  /// The cover the user picked, which beats even RetroAchievements' own.
  String? get chosenCover => images[chosen];

  /// The front of the box to show large.
  String? get cover => chosenCover ?? images['boxart'];

  /// The pictures besides the cover, by name.
  List<String> get otherImages => [
        for (final k in images.keys)
          if (k != chosen && k != icon && k != 'boxart' && k != 'video') k,
      ]..sort();

  /// Whether it says anything about the game, not only shows it.
  bool get hasDetails =>
      [desc, developer, publisher, genre, releaseDate].any((d) => d != null);

  /// Best image for a list/grid thumbnail: the user's pick, then the physical-media shot first
  /// (Skraper's `support` reads most cover-like), then box art, then whatever
  /// other image exists. Video is not an image.
  String? get thumbPath {
    final other = images.entries
        .where((e) => e.key != 'video' && e.key != icon)
        .map((e) => e.value)
        .toList();
    return chosenCover ??
        images['support'] ??
        images['boxart'] ??
        (other.isEmpty ? null : other.first);
  }

  const ScrapedGame({
    required this.romPath,
    required this.title,
    this.desc,
    this.developer,
    this.publisher,
    this.genre,
    this.releaseDate,
    this.players,
    this.rating,
    this.images = const {},
    this.tool,
  });

  /// A game an app has pictures of and no details.
  const ScrapedGame.untitled(String romPath, {Map<String, String> images = const {}})
      : this(romPath: romPath, title: '', images: images);

  ScrapedGame copyWith(
          {String? romPath, Map<String, String>? images, String? tool}) =>
      ScrapedGame(
        romPath: romPath ?? this.romPath,
        title: title,
        desc: desc,
        developer: developer,
        publisher: publisher,
        genre: genre,
        releaseDate: releaseDate,
        players: players,
        rating: rating,
        images: images ?? this.images,
        tool: tool ?? this.tool,
      );

  /// This game with whatever it is missing taken from [other]: each detail and
  /// each type of picture on its own.
  ScrapedGame filledFrom(ScrapedGame other) => ScrapedGame(
        romPath: romPath,
        title: title.isEmpty ? other.title : title,
        desc: desc ?? other.desc,
        developer: developer ?? other.developer,
        publisher: publisher ?? other.publisher,
        genre: genre ?? other.genre,
        releaseDate: releaseDate ?? other.releaseDate,
        players: players ?? other.players,
        rating: rating ?? other.rating,
        images: {...other.images, ...images},
        tool: tool ?? other.tool,
      );

  factory ScrapedGame.fromJson(Map<String, dynamic> j) => ScrapedGame(
        romPath: j['romPath'] as String,
        title: j['title'] as String? ?? '',
        desc: j['desc'] as String?,
        developer: j['developer'] as String?,
        publisher: j['publisher'] as String?,
        genre: j['genre'] as String?,
        releaseDate: j['releaseDate'] as String?,
        players: j['players'] as String?,
        rating: j['rating'] as String?,
        images: (j['images'] as Map?)?.map(
                (k, v) => MapEntry(k as String, v as String)) ??
            const {},
      );

  Map<String, dynamic> toJson() => {
        'romPath': romPath,
        'title': title,
        if (desc != null) 'desc': desc,
        if (developer != null) 'developer': developer,
        if (publisher != null) 'publisher': publisher,
        if (genre != null) 'genre': genre,
        if (releaseDate != null) 'releaseDate': releaseDate,
        if (players != null) 'players': players,
        if (rating != null) 'rating': rating,
        if (images.isNotEmpty) 'images': images,
      };
}

/// RA value wins, but only when non-empty; an empty RA field falls through to
/// the imported (Skraper) value. Every surface that blends the two uses this,
/// so they agree on what counts as missing.
String? raOrScraped(String? ra, String? scraped) =>
    (ra != null && ra.isNotEmpty) ? ra : scraped;
