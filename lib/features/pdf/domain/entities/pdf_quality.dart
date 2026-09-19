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
