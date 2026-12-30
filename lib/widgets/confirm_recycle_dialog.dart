import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart' show formatBytes;
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_button.dart';
import 'ui/ui_dialog.dart';

/// True where a delete is permanent (Android has no user-facing trash).
bool get _hardDelete => Platform.isAndroid;

/// The red delete button's label: "Move to Recycle Bin", or "Delete" where
/// there is no Recycle Bin.
String get deleteActionLabel =>
    _hardDelete ? GameActionStrings.delete : FolderStrings.deleteAction;

/// Past-tense confirmation for the snackbar after a successful delete.
String get deletedConfirmation => _hardDelete
    ? GameActionStrings.deleted
    : GameActionStrings.movedToRecycleBin;

/// Platform-correct delete-confirmation body. Desktop moves to the Recycle Bin;
/// Android deletes permanently, so the wording must not promise recovery.
/// Pass [files] for a bulk count, or [name] (with [discs] for a multi-disc set).
String deleteConfirmMessage({String? name, int discs = 1, int? files}) {
  final verb = _hardDelete
      ? GameActionStrings.permanentlyDeleteVerb
      : GameActionStrings.moveVerb;
  final suffix = _hardDelete ? '' : GameActionStrings.toRecycleBin;
  if (files != null) {
    return GameActionStrings.deleteFiles(verb, files, suffix);
  }
  if (discs > 1) {
    return GameActionStrings.deleteDiscs(verb, discs, name, suffix);
  }
  return GameActionStrings.deleteOne(verb, name, suffix);
}

/// Shared delete confirmation in the one dialog frame: [title] (the platform's
/// "Move to Recycle Bin?" by default), [message], then [files] listed with
/// their sizes in a bordered box when given. True only when the red button is
/// tapped.
Future<bool> confirmRecycleDialog(
  BuildContext context,
  String message, {
  String? title,
  List<({String name, int? size})> files = const [],
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final ui = ctx.ui;
      return UiDialog(
        title:
            title ??
            (_hardDelete
                ? GameActionStrings.deletePermanentlyTitle
                : GameActionStrings.moveToRecycleBinTitle),
        width: 520,
        actions: [
          UiButton(
            label: GameActionStrings.cancel,
            variant: UiButtonVariant.secondary,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          UiButton(
            label: deleteActionLabel,
            icon: Icons.delete_outline,
            variant: UiButtonVariant.danger,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message, style: ui.body.copyWith(color: ui.muted)),
            if (files.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: ui.background,
                  borderRadius: ui.roundMd,
                  border: Border.all(color: ui.hairline),
                ),
                child: Column(
                  children: [
                    for (final f in files)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              f.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.body.copyWith(
                                fontSize: 13,
                                height: 20 / 13,
                              ),
                            ),
                          ),
                          if (f.size != null) ...[
                            const SizedBox(width: 12),
                            Text(
                              formatBytes(f.size!),
                              style: ui.body.copyWith(
                                fontSize: 13,
                                height: 20 / 13,
                                color: ui.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
  return ok == true;
}

/// The bulk confirmation: "Move 5 files to the Recycle Bin?", the total size
/// and every file with its size.
Future<bool> confirmRecycleFiles(
  BuildContext context,
  List<({String name, int? size})> files,
) {
  final n = files.length;
  final total = formatBytes(files.fold(0, (sum, f) => sum + (f.size ?? 0)));
  return confirmRecycleDialog(
    context,
    _hardDelete
        ? FolderStrings.deleteFilesBody(total)
        : FolderStrings.recycleFilesBody(total),
    title: _hardDelete
        ? FolderStrings.deleteFilesTitle(n)
        : FolderStrings.recycleFilesTitle(n),
    files: files,
  );
}
