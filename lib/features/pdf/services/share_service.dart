import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:drivescan/core/exceptions/app_exception.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

/// Getting a finished document out of the app: share, print, open elsewhere.
///
/// All three hand the file to the OS rather than reimplementing a target.
/// The spec lists WhatsApp, Email, Telegram, Bluetooth and Nearby Share as
/// separate destinations — they are all entries in the system share sheet, and
/// integrating them individually would mean per-app SDKs, per-app maintenance,
/// and a sheet that goes stale the moment the user installs something new.
class ShareService {
  const ShareService();

  /// Opens the system share sheet.
  ///
  /// [origin] is required for iPad, where a popover must be anchored to the
  /// control that opened it or UIKit throws.
  Future<void> shareFile({
    required String filePath,
    String? subject,
    String? text,
    Rect? origin,
  }) async {
    final File file = File(filePath);
    if (!file.existsSync()) {
      throw const ImageProcessingException(
        'That document is no longer on this device',
        code: 'missing_file',
      );
    }

    try {
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(filePath, mimeType: 'application/pdf')],
          subject: subject,
          text: text,
          sharePositionOrigin: origin,
        ),
      );
    } on Object catch (error, stackTrace) {
      throw ImageProcessingException(
        'Could not share the document',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Hands the document to the system print dialog.
  ///
  /// Covers wireless and cloud printers too: on Android this is the platform
  /// print framework, which is what AirPrint, Mopria and vendor plugins all
  /// register into. There is nothing app-specific to add.
  Future<bool> printDocument({
    required Uint8List bytes,
    required String documentName,
  }) async {
    try {
      return await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: documentName,
      );
    } on Object catch (error, stackTrace) {
      AppLogger.e('Printing failed', error, stackTrace);
      throw ImageProcessingException(
        'Could not reach the printing service',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Whether this device can print at all — false on most emulators and on
  /// devices without a print service, where the button should be hidden
  /// rather than failing on tap.
  Future<bool> canPrint() async {
    try {
      final PrintingInfo info = await Printing.info();
      return info.canPrint;
    } on Object {
      return false;
    }
  }

  /// Opens the document in whichever app the user has for PDFs.
  Future<void> openWith(String filePath) async {
    final OpenResult result = await OpenFilex.open(
      filePath,
      type: 'application/pdf',
    );

    switch (result.type) {
      case ResultType.done:
        return;
      case ResultType.noAppToOpen:
        throw const ImageProcessingException(
          'No app on this device can open PDFs',
          code: 'no_handler',
        );
      case ResultType.permissionDenied:
        throw const PermissionDeniedException(
          'Permission denied when opening the document',
        );
      case ResultType.fileNotFound:
        throw const ImageProcessingException(
          'That document is no longer on this device',
          code: 'missing_file',
        );
      case ResultType.error:
        throw ImageProcessingException(
          result.message,
          code: 'open_failed',
        );
    }
  }
}

final Provider<ShareService> shareServiceProvider = Provider<ShareService>(
  (Ref ref) => const ShareService(),
);
