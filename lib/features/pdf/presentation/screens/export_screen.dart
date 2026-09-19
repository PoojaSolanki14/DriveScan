import 'dart:async';

import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/widgets/inline_error_banner.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_document_model.dart';
import 'package:drivescan/features/pdf/domain/entities/pdf_overlay.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:drivescan/features/pdf/presentation/screens/pdf_preview_screen.dart';
import 'package:drivescan/features/pdf/presentation/widgets/quality_selector.dart';
import 'package:drivescan/features/pdf/presentation/widgets/signature_pad.dart';
import 'package:drivescan/features/pdf/services/pdf_service.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Name the document, choose quality, add a watermark or signature, save.
///
/// One screen rather than a wizard: every field has a working default, so the
/// fast path is "tap Save" and the rest only exists for the user who wants it.
class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key});

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  late final TextEditingController _nameController;
  final SignaturePadController _signatureController = SignaturePadController();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: ref.read(pdfExportProvider).title,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _signatureController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final PdfDocumentModel? document = await ref
        .read(pdfExportRunnerProvider.notifier)
        .export();

    if (document == null || !mounted) {
      return;
    }

    // Clear the scan only after the PDF is safely written — losing the pages
    // because a save failed would be unrecoverable.
    await ref.read(scannerSessionProvider.notifier).discard();
    if (!mounted) {
      return;
    }

    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PdfPreviewScreen(document: document),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<ScanPage> pages = ref.watch(scanPagesProvider);
    final PdfExportSettings settings = ref.watch(pdfExportProvider);
    final ExportState exportState = ref.watch(pdfExportRunnerProvider);
    final bool isExporting = exportState is ExportInProgress;
    // Said up front rather than discovered on tap; the runner enforces the
    // same limit.
    final bool tooManyPages = pages.length > PdfService.maxPdfPages;

    // Leaving mid-export used to strand the result: the export kept running,
    // then _save found the screen unmounted and returned before discarding
    // the scan or opening the preview, so the user had a saved PDF they were
    // never shown and a scan session that still looked unsaved. Holding the
    // route for the few seconds an export takes is the simpler contract.
    return PopScope(
      canPop: !isExporting,
      child: Scaffold(
        appBar: AppBar(title: const Text('Save as PDF')),
        body: AbsorbPointer(
          absorbing: isExporting,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
            children: <Widget>[
              if (exportState is ExportFailed) ...<Widget>[
                InlineErrorBanner(
                  failure: exportState.failure,
                  onRetry: _save,
                  onDismiss: () =>
                      ref.read(pdfExportRunnerProvider.notifier).reset(),
                ),
                const SizedBox(height: 20),
              ],

              _DocumentSummary(
                pageCount: pages.length,
                folder: StorageFolder.forDate(DateTime.now()),
              ),
              if (tooManyPages) ...<Widget>[
                const SizedBox(height: 12),
                const InlineErrorBanner(failure: tooManyPagesFailure),
              ],
              const SizedBox(height: 24),

              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Document name',
                  border: OutlineInputBorder(),
                  suffixText: '.pdf',
                ),
                // Characters no filesystem accepts. Blocking them at the keyboard
                // is clearer than silently rewriting the name on save.
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.deny(RegExp(r'[<>:"/\\|?*]')),
                  LengthLimitingTextInputFormatter(120),
                ],
                onChanged: (String value) =>
                    ref.read(pdfExportProvider.notifier).setTitle(value),
              ),
              const SizedBox(height: 24),

              const QualitySelector(),
              const SizedBox(height: 24),

              _WatermarkSection(
                watermark: settings.watermark,
                onChanged: (WatermarkSettings? value) =>
                    ref.read(pdfExportProvider.notifier).setWatermark(value),
              ),
              const SizedBox(height: 12),

              _SignatureSection(
                controller: _signatureController,
                hasSignature: settings.signaturePng != null,
                onCleared: () => ref
                    .read(pdfExportProvider.notifier)
                    .setSignature(png: null, placement: null),
                onCaptured: (Uint8List png, double aspectRatio) {
                  // Match the placement box to the ink's own aspect so the
                  // signature is not stretched when it lands on the page.
                  const double width = 0.34;
                  ref
                      .read(pdfExportProvider.notifier)
                      .setSignature(
                        png: png,
                        placement: SignaturePlacement(
                          pageIndex: 0,
                          x: 0.58,
                          y: 0.78,
                          width: width,
                          height: (width / aspectRatio).clamp(0.04, 0.3),
                        ).clampedToPage(),
                      );
                },
              ),
            ],
          ),
        ),
        bottomNavigationBar: _SaveBar(
          isExporting: isExporting,
          pageCount: pages.length,
          onSave: pages.isEmpty || tooManyPages ? null : _save,
        ),
      ),
    );
  }
}

class _DocumentSummary extends StatelessWidget {
  const _DocumentSummary({required this.pageCount, required this.folder});

  final int pageCount;
  final StorageFolder folder;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: <Widget>[
            _SummaryRow(
              icon: Icons.description_outlined,
              label: 'Pages',
              value: '$pageCount',
            ),
            const SizedBox(height: 10),
            _SummaryRow(
              icon: Icons.event_outlined,
              label: 'Date',
              value: DateFormat.yMMMd().format(DateTime.now()),
            ),
            const SizedBox(height: 10),
            _SummaryRow(
              icon: Icons.folder_outlined,
              label: 'Folder',
              value: 'DriveScan / ${folder.displayPath}',
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Row(
      children: <Widget>[
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 12),
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _WatermarkSection extends StatefulWidget {
  const _WatermarkSection({required this.watermark, required this.onChanged});

  final WatermarkSettings? watermark;
  final ValueChanged<WatermarkSettings?> onChanged;

  @override
  State<_WatermarkSection> createState() => _WatermarkSectionState();
}

class _WatermarkSectionState extends State<_WatermarkSection> {
  /// Owned here rather than using `TextFormField.initialValue`, which is read
  /// once: tapping a preset chip changed the watermark but left the field
  /// showing the old text, and the next keystroke then overwrote the preset
  /// with the stale text plus that character.
  late final TextEditingController _textController = TextEditingController(
    text: widget.watermark?.text ?? '',
  );

  @override
  void didUpdateWidget(_WatermarkSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync only on a genuine external change (a chip, the switch). When the
    // change came from typing, the texts already match and touching the
    // controller would reset the cursor mid-word.
    final String text = widget.watermark?.text ?? '';
    if (text != _textController.text) {
      _textController.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WatermarkSettings? watermark = widget.watermark;
    final ValueChanged<WatermarkSettings?> onChanged = widget.onChanged;
    final bool enabled = watermark != null;

    return Card(
      child: Column(
        children: <Widget>[
          SwitchListTile(
            value: enabled,
            title: const Text('Watermark'),
            subtitle: const Text('Stamped onto every page'),
            onChanged: (bool value) => onChanged(
              value ? const WatermarkSettings(text: 'CONFIDENTIAL') : null,
            ),
          ),
          if (enabled) ...<Widget>[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    children: WatermarkSettings.presets
                        .map(
                          (String preset) => ChoiceChip(
                            label: Text(preset),
                            selected: watermark.text == preset,
                            onSelected: (_) =>
                                onChanged(watermark.copyWith(text: preset)),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _textController,
                    decoration: InputDecoration(
                      labelText: 'Watermark text',
                      border: const OutlineInputBorder(),
                      // The built-in PDF fonts are Latin-1 only. Saying so
                      // beats rendering a row of boxes into a saved document.
                      errorText: watermarkError(watermark),
                      errorMaxLines: 3,
                    ),
                    onChanged: (String value) =>
                        onChanged(watermark.copyWith(text: value)),
                  ),
                  const SizedBox(height: 16),
                  Text('Opacity', style: theme.textTheme.labelMedium),
                  Slider(
                    value: watermark.opacity,
                    min: 0.05,
                    max: 0.6,
                    divisions: 11,
                    label: '${(watermark.opacity * 100).round()}%',
                    onChanged: (double value) =>
                        onChanged(watermark.copyWith(opacity: value)),
                  ),
                  Text('Position', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: WatermarkPosition.values
                        .map(
                          (WatermarkPosition position) => ChoiceChip(
                            label: Text(_positionLabel(position)),
                            selected: watermark.position == position,
                            onSelected: (_) => onChanged(
                              watermark.copyWith(position: position),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _positionLabel(WatermarkPosition position) => switch (position) {
    WatermarkPosition.diagonal => 'Diagonal',
    WatermarkPosition.centre => 'Centre',
    WatermarkPosition.topLeft => 'Top left',
    WatermarkPosition.bottomRight => 'Bottom right',
    WatermarkPosition.footer => 'Footer',
  };
}

class _SignatureSection extends StatefulWidget {
  const _SignatureSection({
    required this.controller,
    required this.hasSignature,
    required this.onCaptured,
    required this.onCleared,
  });

  final SignaturePadController controller;
  final bool hasSignature;
  final void Function(Uint8List png, double aspectRatio) onCaptured;
  final VoidCallback onCleared;

  @override
  State<_SignatureSection> createState() => _SignatureSectionState();
}

class _SignatureSectionState extends State<_SignatureSection> {
  bool _expanded = false;

  Future<void> _apply() async {
    final Uint8List? png = await widget.controller.toPngBytes();
    // Rendering the PNG is async; if the screen went away meanwhile, the
    // callback would write into a provider the user has already left.
    if (png == null || !mounted) {
      return;
    }
    widget.onCaptured(png, widget.controller.inkAspectRatio);
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: <Widget>[
          SwitchListTile(
            value: _expanded || widget.hasSignature,
            title: const Text('Signature'),
            subtitle: Text(
              widget.hasSignature
                  ? 'Added to page 1'
                  : 'Draw a signature to place on the first page',
            ),
            onChanged: (bool value) {
              setState(() => _expanded = value);
              if (!value) {
                widget.controller.clear();
                widget.onCleared();
              }
            },
          ),
          if (_expanded || widget.hasSignature) ...<Widget>[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: <Widget>[
                  SizedBox(
                    height: 160,
                    child: SignaturePad(controller: widget.controller),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      TextButton.icon(
                        onPressed: () {
                          widget.controller.undo();
                          setState(() {});
                        },
                        icon: const Icon(Icons.undo_rounded, size: 18),
                        label: const Text('Undo'),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          widget.controller.clear();
                          widget.onCleared();
                          setState(() {});
                        },
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        label: const Text('Clear'),
                      ),
                      const Spacer(),
                      FilledButton.tonal(
                        onPressed: widget.controller.isNotEmpty ? _apply : null,
                        child: Text(
                          widget.hasSignature ? 'Update' : 'Add to document',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.isExporting,
    required this.pageCount,
    required this.onSave,
  });

  final bool isExporting;
  final int pageCount;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton.icon(
          onPressed: isExporting ? null : onSave,
          icon: isExporting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_alt_rounded),
          label: Text(
            isExporting
                ? 'Creating PDF…'
                : 'Save PDF  ·  $pageCount page${pageCount == 1 ? '' : 's'}',
          ),
        ),
      ),
    );
  }
}
