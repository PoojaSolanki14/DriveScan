import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/utils/friendly_date.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/features/documents/presentation/document_actions.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One saved document: a PDF badge, its name, when it was made, and whether
/// it is in Google Drive.
///
/// Tap opens it. The "⋯" button and a long press both open the same action
/// sheet, so there is no gesture to discover — the button is always there.
class DocumentCard extends ConsumerWidget {
  const DocumentCard({required this.file, super.key, this.showFolder = false});

  final StoredFile file;

  /// Adds the folder to the subtitle — for search results and Home, which
  /// mix documents from every folder.
  final bool showFolder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final DriveUploadStatus? status = ref.watch(
      driveUploadProvider.select(
        (Map<String, DriveUploadStatus> s) => s[file.id],
      ),
    );

    final String subtitle = <String>[
      friendlyDate(file.modifiedAt),
      formatBytes(file.sizeBytes),
      if (showFolder && !file.folder.isRoot) file.folder.segments.join(' / '),
    ].join('  ·  ');

    return Semantics(
      button: true,
      label: '${file.baseName}. $subtitle. Opens the document.',
      hint: 'Long press for more options',
      excludeSemantics: true,
      child: PressScale(
        child: Card(
          child: InkWell(
            onTap: () => openDocument(context, ref, file),
            onLongPress: () {
              HapticFeedback.mediumImpact();
              showDocumentActions(context, ref, file);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
              child: Row(
                children: <Widget>[
                  const PdfBadge(),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          file.baseName,
                          style: theme.textTheme.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: Motion.medium,
                    transitionBuilder: (Widget child, Animation<double> a) =>
                        ScaleTransition(
                          scale: a,
                          child: FadeTransition(opacity: a, child: child),
                        ),
                    child: _DriveStatus(key: ValueKey<Object?>(status), status),
                  ),
                  IconButton(
                    tooltip: 'More options',
                    icon: const Icon(Icons.more_horiz_rounded),
                    onPressed: () => showDocumentActions(context, ref, file),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The small "PDF" tile used as a document thumbnail.
class PdfBadge extends StatelessWidget {
  const PdfBadge({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Container(
      width: size,
      height: size * 1.12,
      decoration: BoxDecoration(
        color: palette.pdfContainer,
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.description_rounded,
            color: palette.pdf,
            size: size * 0.46,
          ),
          Text(
            'PDF',
            style: TextStyle(
              color: palette.pdf,
              fontSize: size * 0.2,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _DriveStatus extends StatelessWidget {
  const _DriveStatus(this.status, {super.key});

  final DriveUploadStatus? status;

  @override
  Widget build(BuildContext context) {
    return switch (status) {
      DriveUploadStatus.uploading => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8),
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      ),
      DriveUploadStatus.done => Tooltip(
        message: 'Saved to Google Drive',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Icon(
            Icons.cloud_done_rounded,
            size: 22,
            color: AppPalette.of(context).success,
          ),
        ),
      ),
      null => const SizedBox.shrink(),
    };
  }
}

/// Loading placeholder shaped like a [DocumentCard].
class DocumentCardSkeleton extends StatelessWidget {
  const DocumentCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: <Widget>[
            const SkeletonBox(width: 48, height: 54, radius: 12),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SkeletonBox(width: 160, height: 14),
                  SizedBox(height: 10),
                  SkeletonBox(width: 96, height: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
