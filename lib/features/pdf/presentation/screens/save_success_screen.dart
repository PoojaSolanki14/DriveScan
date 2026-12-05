import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/widgets/animated_check.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/features/documents/presentation/document_actions.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/documents/presentation/widgets/document_card.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/presentation/screens/pdf_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "Your PDF is ready" — shown once, right after a save.
///
/// Dropping the user straight into the PDF viewer told them nothing: the
/// screen looked like the editor they had just left, and the actions they
/// wanted next (send it, back it up) were behind a menu. This screen says
/// what happened and offers exactly those next steps as big buttons.
class SaveSuccessScreen extends ConsumerWidget {
  const SaveSuccessScreen({required this.document, super.key});

  final PdfDocumentModel document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppPalette palette = AppPalette.of(context);
    final DriveUploadStatus? drive = ref.watch(
      driveUploadProvider.select(
        (Map<String, DriveUploadStatus> s) => s[document.file.id],
      ),
    );
    final int pages = document.metadata.pageCount;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppConstants.maxContentWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
              child: Column(
                children: <Widget>[
                  const Spacer(),
                  AnimatedCheck(size: 132, color: palette.success),
                  const SizedBox(height: 28),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 350),
                    child: Text(
                      'Your PDF is ready',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 450),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: <Widget>[
                            const PdfBadge(),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    document.name,
                                    style: theme.textTheme.titleSmall,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '$pages ${pages == 1 ? 'page' : 'pages'}'
                                    '  ·  ${document.displaySize}'
                                    '${document.file.folder.isRoot ? '' : '  ·  ${document.file.folder.segments.join(' / ')}'}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 550),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        FilledButton.icon(
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  PdfPreviewScreen(document: document),
                            ),
                          ),
                          icon: const Icon(Icons.visibility_rounded),
                          label: const Text('View PDF'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () =>
                                    shareDocument(context, ref, document.file),
                                icon: const Icon(Icons.ios_share_rounded),
                                label: const Text('Share'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _DriveButton(
                                status: drive,
                                onPressed: () =>
                                    uploadDocument(context, ref, document.file),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Done'),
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
    );
  }
}

class _DriveButton extends StatelessWidget {
  const _DriveButton({required this.status, required this.onPressed});

  final DriveUploadStatus? status;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);

    return switch (status) {
      DriveUploadStatus.uploading => FilledButton.tonalIcon(
        onPressed: null,
        icon: const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        label: const Text('Saving…'),
      ),
      DriveUploadStatus.done => FilledButton.tonalIcon(
        onPressed: null,
        style: FilledButton.styleFrom(
          disabledBackgroundColor: palette.successContainer,
          disabledForegroundColor: palette.onSuccessContainer,
        ),
        icon: const Icon(Icons.cloud_done_rounded),
        label: const Text('In Drive'),
      ),
      null => FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: const Icon(Icons.add_to_drive_rounded),
        label: const Text('Google Drive'),
      ),
    };
  }
}
