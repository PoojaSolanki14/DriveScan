import 'dart:convert';

import 'package:drivescan/features/pdf/domain/entities/pdf_overlay.dart';
import 'package:drivescan/features/pdf/presentation/providers/pdf_providers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Uint8ListConverter', () {
    const Uint8ListConverter converter = Uint8ListConverter();

    test('writes base64, not a decimal list', () {
      final String? json = converter.toJson(<int>[137, 80, 78, 71, 0, 255]);
      expect(json, base64Encode(<int>[137, 80, 78, 71, 0, 255]));
      expect(json, isNot(contains(',')));
    });

    test('round-trips arbitrary bytes', () {
      final List<int> bytes = List<int>.generate(1000, (int i) => i % 256);
      expect(converter.fromJson(converter.toJson(bytes)), bytes);
    });

    test('round-trips null and empty', () {
      expect(converter.fromJson(converter.toJson(null)), isNull);
      expect(converter.fromJson(converter.toJson(<int>[])), isEmpty);
    });

    test('still reads the legacy comma-separated format', () {
      // Drafts written by earlier builds must keep their signature.
      expect(converter.fromJson('137,80,78,71'), <int>[137, 80, 78, 71]);
    });

    test('reads a legacy single byte, which has no comma', () {
      expect(converter.fromJson('7'), <int>[7]);
      expect(converter.fromJson('255'), <int>[255]);
    });

    test('survives a full PdfExportOptions JSON round-trip', () {
      const PdfExportOptions options = PdfExportOptions(
        signaturePng: <int>[1, 2, 3, 250],
        signaturePlacement: SignaturePlacement.defaultPlacement,
      );
      final PdfExportOptions restored = PdfExportOptions.fromJson(
        jsonDecode(jsonEncode(options.toJson())) as Map<String, dynamic>,
      );
      expect(restored.signaturePng, <int>[1, 2, 3, 250]);
    });
  });

  group('watermark validation', () {
    test('hasWatermark is false when nothing drawable remains', () {
      // Devanagari only: the writer would filter every character out.
      const PdfExportOptions options = PdfExportOptions(
        watermark: WatermarkSettings(text: 'गोपनीय'),
      );
      expect(options.hasWatermark, isFalse);
    });

    test('hasWatermark is true for Latin text', () {
      const PdfExportOptions options = PdfExportOptions(
        watermark: WatermarkSettings(text: 'CONFIDENTIAL'),
      );
      expect(options.hasWatermark, isTrue);
    });

    test('watermarkError flags non-Latin text and passes Latin', () {
      expect(watermarkError(null), isNull);
      expect(watermarkError(const WatermarkSettings(text: 'DRAFT')), isNull);
      expect(
        watermarkError(const WatermarkSettings(text: 'DRAFT 草稿')),
        isNotNull,
      );
    });
  });
}
