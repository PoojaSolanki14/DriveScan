/// The enhancement applied to a scanned page.
///
/// Filters are stored as an enum on [ScanPage] and applied lazily, never baked
/// into the captured file. Two reasons: switching filters stays instant
/// because nothing is rewritten, and the original pixels survive so a user can
/// always get back to what the camera actually saw.
enum ScanFilter {
  /// Untouched capture.
  original,

  /// The default for documents: white balance pulled toward paper-white,
  /// contrast lifted, saturation held. Shadows and page tint disappear while
  /// coloured ink and logos survive.
  magicColor,

  /// Two-tone via adaptive thresholding. Smallest files, best for text-only
  /// pages destined for OCR in Phase 5.
  blackWhite,

  /// Luminance only. Keeps tonal detail that [blackWhite] discards.
  grayscale,

  /// Gentle contrast and saturation. For pages that are mostly imagery.
  photo,

  /// Aggressive background removal for thermal-printed receipts, which are
  /// low-contrast and often yellowed.
  receipt,

  /// Maximum legibility for faded or pencil-written originals.
  highContrast;

  /// Label shown in the filter carousel.
  String get label => switch (this) {
    ScanFilter.original => 'Original',
    ScanFilter.magicColor => 'Magic Color',
    ScanFilter.blackWhite => 'B & W',
    ScanFilter.grayscale => 'Grayscale',
    ScanFilter.photo => 'Photo',
    ScanFilter.receipt => 'Receipt',
    ScanFilter.highContrast => 'High Contrast',
  };

  /// Whether the result is single-channel.
  ///
  /// Used by the PDF writer in Phase 3 to pick a smaller colour space, and by
  /// the render cache to skip chroma work.
  bool get isMonochrome => switch (this) {
    ScanFilter.blackWhite || ScanFilter.grayscale || ScanFilter.receipt => true,
    _ => false,
  };
}
