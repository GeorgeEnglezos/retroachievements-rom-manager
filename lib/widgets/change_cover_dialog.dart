import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../services/log_service.dart';
import '../services/scraper/artwork_download.dart';
import '../services/scraper/artwork_site.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'lookup_stop_text.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_focusable.dart';
import 'ui/ui_search_field.dart';

/// Lets the user pick the cover of the game made up of [romPaths]: from the
/// sites, from a file, or back to what it had. True when it changed.
Future<bool> showChangeCover(
  BuildContext context, {
  required String title,
  required int? consoleId,
  required List<String> romPaths,
  ArtworkDownloads? downloads,
  Future<String?> Function() pick = _pickCover,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _ChangeCoverDialog(
      title: title,
      consoleId: consoleId,
      romPaths: romPaths,
      downloads: downloads ?? ArtworkDownloads.instance,
      pick: pick,
    ),
  );
  if (changed != true) return false;
  messenger?.showSnackBar(SnackBar(content: Text(CoverStrings.changed(title))));
  return true;
}

Future<String?> _pickCover() => pickPicture(CoverStrings.fileDialog);

/// Asks for a picture on this device, under [title].
Future<String?> pickPicture(String title) async =>
    (await FilePicker.pickFile(type: FileType.image, dialogTitle: title))?.path;

/// Whether [picture] is one this app can show.
Future<bool> canShowPicture(Uint8List picture) async {
  try {
    (await ui.instantiateImageCodec(picture, targetWidth: 8)).dispose();
    return true;
  } catch (_) {
    return false;
  }
}

class _ChangeCoverDialog extends StatefulWidget {
  final String title;
  final int? consoleId;
  final List<String> romPaths;
  final ArtworkDownloads downloads;
  final Future<String?> Function() pick;

  const _ChangeCoverDialog({
    required this.title,
    required this.consoleId,
    required this.romPaths,
    required this.downloads,
    required this.pick,
  });

  @override
  State<_ChangeCoverDialog> createState() => _ChangeCoverDialogState();
}

/// A cover on offer. Its picture is null until it arrives.
class _Offer {
  final FoundCover cover;
  Uint8List? picture;
  _Offer(this.cover);
}

class _ChangeCoverDialogState extends State<_ChangeCoverDialog> {
  late final _title = TextEditingController(text: widget.title);
  bool _online = false;
  bool _busy = false;
  String? _error;

  /// Null before the first search.
  List<_Offer>? _offers;
  _Offer? _picked;

  /// Counts searches, so an old one's pictures don't land in the new one.
  int _search = 0;

  @override
  void initState() {
    super.initState();
    // Says whether ScreenScraper can be searched.
    widget.downloads.screenScraper.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _search = -1;
    _title.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    if (_busy || _title.text.trim().isEmpty) return;
    final search = ++_search;
    setState(() {
      _online = true;
      _busy = true;
      _error = null;
      _offers = _picked = null;
    });
    final found = await widget.downloads.findCovers(
      _title.text,
      widget.consoleId,
    );
    if (_search != search) return;
    final offers = [for (final c in found.covers) _Offer(c)];
    setState(() {
      _busy = false;
      _offers = offers;
      if (found.stops.isNotEmpty) {
        _error = [
          for (final e in found.stops.entries) lookupStopText(e.key, e.value),
        ].join(' ');
      }
    });
    // One at a time, as ScreenScraper wants it.
    for (final offer in [...offers]) {
      if (_search != search) return;
      final picture = await widget.downloads.picture(offer.cover);
      if (_search != search) return;
      setState(() {
        picture == null
            ? _offers!.remove(offer)
            : offer.picture = Uint8List.fromList(picture);
      });
    }
  }

  void _back() => setState(() {
    _search++;
    _online = _busy = false;
    _error = null;
    _offers = _picked = null;
  });

  Future<void> _chooseFile() async {
    setState(() => _error = null);
    final String path;
    try {
      final picked = await widget.pick();
      if (picked == null || !mounted) return;
      path = picked;
    } catch (_) {
      if (mounted) setState(() => _error = SettingsStrings.filePickerFailed);
      return;
    }
    await _change(() async {
      final picture = await File(path).readAsBytes();
      if (!await canShowPicture(picture)) return false;
      await widget.downloads.setCover(
        widget.romPaths,
        picture,
        p.extension(path),
      );
      return true;
    });
  }

  Future<void> _use(_Offer offer) => _change(() async {
    if (!await canShowPicture(offer.picture!)) return false;
    await widget.downloads.setCover(
      widget.romPaths,
      offer.picture!,
      p.extension(offer.cover.file),
    );
    return true;
  });

  /// Runs [change] and closes, or says why not. It answers false for a file
  /// that is no picture.
  Future<void> _change(Future<bool> Function() change) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      if (!await change()) error = CoverStrings.badPicture;
    } on FileSystemException catch (e) {
      LogService.error('ChangeCover', 'cover not saved', err: e);
      error = CoverStrings.notSaved;
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _online ? _picker() : _menu();

  TextStyle get _muted => context.ui.body.copyWith(
    fontSize: 13,
    height: 18 / 13,
    color: context.ui.muted,
  );

  Widget? get _errorText => _error == null
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _error!,
            style: context.ui.body.copyWith(color: context.ui.danger),
          ),
        );

  Widget _menu() {
    final sites = widget.downloads.sitesFor(widget.consoleId);
    final chosen = widget.downloads.hasChosen(widget.romPaths.first);
    return UiDialog(
      title: CoverStrings.title,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: _muted),
            const SizedBox(height: 12),
            _Choice(
              icon: Icons.travel_explore,
              title: CoverStrings.online,
              subtitle: switch (sites) {
                [] => widget.downloads.hasSite
                    ? CoverStrings.notCovered
                    : ArtworkStrings.noKey,
                [final site] => CoverStrings.onlyFrom(siteName(site.id)),
                _ => CoverStrings.both,
              },
              onTap: _busy || sites.isEmpty ? null : _find,
            ),
            _Choice(
              icon: Icons.folder_outlined,
              title: CoverStrings.file,
              subtitle: CoverStrings.fileAbout,
              onTap: _busy ? null : _chooseFile,
            ),
            _Choice(
              icon: Icons.undo,
              title: CoverStrings.original,
              subtitle: chosen
                  ? CoverStrings.originalAbout
                  : CoverStrings.noneChosen,
              onTap: _busy || !chosen
                  ? null
                  : () => _change(() async {
                      await widget.downloads.resetCover(widget.romPaths);
                      return true;
                    }),
            ),
            ?_errorText,
          ],
        ),
      ),
    );
  }

  Widget _picker() {
    final offers = _offers;
    return UiDialog(
      title: CoverStrings.title,
      width: 620,
      actions: [
        UiButton(
          label: CoverStrings.back,
          variant: UiButtonVariant.secondary,
          onPressed: _back,
        ),
        UiButton(
          label: CoverStrings.use,
          onPressed: _busy || _picked == null ? null : () => _use(_picked!),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: UiSearchField(
                  controller: _title,
                  hintText: CoverStrings.searchHint,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _find(),
                ),
              ),
              const SizedBox(width: 8),
              UiButton(
                label: CoverStrings.search,
                variant: UiButtonVariant.secondary,
                onPressed: _busy || _title.text.trim().isEmpty ? null : _find,
              ),
            ],
          ),
          ?_errorText,
          const SizedBox(height: 16),
          if (offers == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text(CoverStrings.searching, style: _muted),
                ],
              ),
            )
          else if (offers.isEmpty)
            Text(CoverStrings.nothing, style: _muted)
          else
            LayoutBuilder(
              builder: (context, c) {
                final columns = (c.maxWidth / 130).floor().clamp(2, 4);
                const gap = 12.0;
                return Wrap(
                  spacing: gap,
                  runSpacing: 16,
                  children: [
                    for (final offer in offers)
                      SizedBox(
                        width: ((c.maxWidth - gap * (columns - 1)) / columns)
                            .floorToDouble(),
                        child: _OfferTile(
                          offer: offer,
                          picked: offer == _picked,
                          onTap: offer.picture == null
                              ? null
                              : () => setState(() => _picked = offer),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/// One way to get a cover: icon, name and a line about it.
class _Choice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _Choice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: UiFocusZoom(
          child: InkWell(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: ui.hairline)),
              ),
              child: Opacity(
                opacity: onTap == null ? 0.55 : 1,
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: ui.text),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: ui.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: ui.body.copyWith(
                              fontSize: 13,
                              height: 18 / 13,
                              color: ui.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A cover to pick, with the game and site it is from under it.
class _OfferTile extends StatelessWidget {
  final _Offer offer;
  final bool picked;
  final VoidCallback? onTap;

  const _OfferTile({
    required this.offer,
    required this.picked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final cover = offer.cover;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: picked,
        child: UiFocusZoom(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 5 / 7,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: ui.surfaceAlt,
                          borderRadius: ui.roundMd,
                        ),
                        foregroundDecoration: BoxDecoration(
                          borderRadius: ui.roundMd,
                          border: Border.all(
                            color: picked ? ui.accent : ui.hairline,
                            width: picked ? 3 : 1,
                          ),
                        ),
                        child: offer.picture == null
                            ? const Center(
                                child: SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : Image.memory(
                                offer.picture!,
                                fit: BoxFit.contain,
                                cacheWidth: 400,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.broken_image,
                                  size: 32,
                                  color: ui.muted,
                                ),
                              ),
                      ),
                      if (picked)
                        // The outline alone gets lost on a cover of its colour.
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: ui.accent,
                              shape: BoxShape.circle,
                              border: Border.all(color: ui.onPrimary, width: 2),
                            ),
                            child: Icon(
                              Icons.check,
                              size: 14,
                              color: ui.onPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  cover.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ui.body.copyWith(
                    fontSize: 13,
                    height: 17 / 13,
                    fontWeight: picked ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                Text(
                  CoverStrings.from(siteName(cover.site), cover.region),
                  style: ui.body.copyWith(
                    fontSize: 12,
                    height: 17 / 12,
                    color: ui.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
