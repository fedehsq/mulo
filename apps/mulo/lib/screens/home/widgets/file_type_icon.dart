import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../theme/app_metrics.dart';

/// The tile with a file's type icon: the same in a search result, on a
/// download row and at the head of a group of finished files, so a film has
/// the same face where it is searched for and where it is found again.
class FileTypeIcon extends StatelessWidget {
  const FileTypeIcon({required this.fileType, super.key});

  final SearchResultFileType fileType;

  @override
  Widget build(BuildContext context) {
    final (iconData, background, foreground) = switch (fileType) {
      SearchResultFileType.discImage => (
        Icons.album_outlined,
        AppTokens.primarySoft,
        AppTokens.primary,
      ),
      SearchResultFileType.document => (
        Icons.description_outlined,
        AppTokens.successSoft,
        AppTokens.success,
      ),
      SearchResultFileType.audio => (
        Icons.music_note_outlined,
        AppTokens.accentSoft,
        AppTokens.accent,
      ),
      SearchResultFileType.video => (
        Icons.movie_outlined,
        AppTokens.primarySoft,
        AppTokens.primaryDeep,
      ),
      SearchResultFileType.picture => (
        Icons.image_outlined,
        AppTokens.accentSoft,
        AppTokens.accent,
      ),
      SearchResultFileType.program => (
        Icons.terminal,
        AppTokens.primarySoft,
        AppTokens.primary,
      ),
      SearchResultFileType.archive => (
        Icons.folder_zip_outlined,
        AppTokens.primarySoft,
        AppTokens.primary,
      ),
      // A type the app does not know: the generic sheet, not the zipper of
      // an archive it may not be.
      SearchResultFileType.other => (
        Icons.insert_drive_file_outlined,
        AppTokens.primarySoft,
        AppTokens.textSecondary,
      ),
    };
    return Container(
      width: AppMetrics.iconBoxSize,
      height: AppMetrics.iconBoxSize,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppMetrics.radiusChip),
      ),
      child: Icon(iconData, size: AppMetrics.iconLg, color: foreground),
    );
  }
}
