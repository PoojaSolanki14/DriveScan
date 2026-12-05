/// Export quality, expressed as the two knobs that actually determine PDF size.
///
/// Resolution matters far more than JPEG quality for scanned pages: halving the
/// long edge quarters the pixel count, while dropping JPEG quality from 92 to
/// 80 saves perhaps a third. Both tiers below move resolution first and quality
/// second, which is why "Low" is roughly a tenth of "High" rather than half.
///
/// The floor is deliberate. A document that cannot be read is not a smaller
/// document, it is a wasted scan — so even [ScanQuality.low] stays above the
/// point where 10pt body text becomes ambiguous.
enum ScanQuality {
  /// Archival. ~300 DPI across A4 — the resolution OCR and print both want.
  high(longestEdge: 2400, jpegQuality: 92, label: 'High'),

  /// The default. ~200 DPI: visually indistinguishable on screen, roughly
  /// half the bytes.
  medium(longestEdge: 1700, jpegQuality: 82, label: 'Medium'),

  /// For email and messaging size limits. ~125 DPI — body text is still
  /// comfortably legible, fine print is not.
  low(longestEdge: 1100, jpegQuality: 68, label: 'Low');

  const ScanQuality({
    required this.longestEdge,
    required this.jpegQuality,
    required this.label,
  });

  /// Longest edge in pixels that a page is downscaled to.
  final int longestEdge;

  /// JPEG quality for the embedded image, 0–100.
  final int jpegQuality;

  final String label;

  String get description => switch (this) {
    ScanQuality.high => 'Best for printing and archiving',
    ScanQuality.medium => 'Recommended for most documents',
    ScanQuality.low => 'Smallest file, good for email',
  };

  /// Approximate DPI when the page is rendered onto A4's long edge (297mm).
  int get approximateDpi => (longestEdge / 11.69).round();
}

/// Compression preset, kept separate from [ScanQuality] because they answer
/// different questions.
///
/// Quality is "how much detail do I keep"; compression is "how hard do I work
/// to shrink what is left". A user emailing a contract wants high quality *and*
/// maximum compression; a user archiving wants high quality and no extra
/// processing time.
enum CompressionLevel {
  /// Embed the page exactly as rendered. Fastest export.
  none(qualityScale: 1.0, label: 'None'),

  /// The default. A modest quality reduction that is invisible on a document
  /// but meaningfully smaller.
  balanced(qualityScale: 0.85, label: 'Balanced'),

  /// Push quality down hard while keeping resolution, since resolution is what
  /// legibility depends on. Text stays sharp; JPEG artefacts appear in
  /// photographs.
  maximum(qualityScale: 0.62, label: 'Maximum');

  const CompressionLevel({required this.qualityScale, required this.label});

  /// Multiplier applied to [ScanQuality.jpegQuality].
  final double qualityScale;

  final String label;

  String get description => switch (this) {
    CompressionLevel.none => 'Keep the original quality',
    CompressionLevel.balanced => 'Smaller, with no visible loss',
    CompressionLevel.maximum => 'Smallest file that stays readable',
  };

  /// Effective JPEG quality for [quality] under this compression level.
  ///
  /// Clamped at 40 because below roughly that point JPEG ringing starts to
  /// blur the edges of glyphs, which is precisely the information a scan
  /// exists to preserve.
  int effectiveJpegQuality(ScanQuality quality) =>
      (quality.jpegQuality * qualityScale).round().clamp(40, 100);
}

/// The three choices the save screen actually offers.
///
/// [ScanQuality] × [CompressionLevel] is nine combinations, and asking a
/// person to pick "Medium quality with Balanced compression" is asking them
/// to understand JPEG. Each preset answers the only question they have —
/// "do I want it to look best or be small?" — and maps to the one pair of
/// knobs that serves that answer. The underlying knobs stay in the model so
/// a saved document still records exactly what it was made with.
enum SavePreset {
  best(
    quality: ScanQuality.high,
    compression: CompressionLevel.none,
    label: 'Best quality',
    description: 'Sharpest. Good for printing and official documents.',
  ),
  balanced(
    quality: ScanQuality.medium,
    compression: CompressionLevel.balanced,
    label: 'Balanced',
    description: 'Looks the same on a screen at about half the size.',
  ),
  smallest(
    quality: ScanQuality.low,
    compression: CompressionLevel.maximum,
    label: 'Smallest file',
    description: 'Quick to send by WhatsApp or email. Fine print may blur.',
  );

  const SavePreset({
    required this.quality,
    required this.compression,
    required this.label,
    required this.description,
  });

  final ScanQuality quality;
  final CompressionLevel compression;
  final String label;
  final String description;

  /// The default, and the one marked "Recommended" in the UI.
  static const SavePreset recommended = SavePreset.balanced;

  /// The preset that produces this pair, or null for a combination no preset
  /// offers (a document saved by an older version, say).
  static SavePreset? matching(
    ScanQuality quality,
    CompressionLevel compression,
  ) {
    for (final SavePreset preset in values) {
      if (preset.quality == quality && preset.compression == compression) {
        return preset;
      }
    }
    return null;
  }
}
