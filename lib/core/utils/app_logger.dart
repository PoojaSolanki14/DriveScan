import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

/// Thin wrapper over `logger`.
///
/// Two reasons this exists rather than calling `Logger()` directly:
///  1. In release builds everything below `warning` is dropped, so debug
///     chatter never reaches a shipped binary. Log lines about auth are
///     especially worth keeping out of production logcat.
///  2. It gives us a single seam to forward errors to Crashlytics later
///     without touching every call site.
abstract final class AppLogger {
  const AppLogger._();

  static final Logger _logger = Logger(
    filter: _ReleaseAwareFilter(),
    printer: PrettyPrinter(
      methodCount: 0,
      lineLength: 100,
      colors: false,
      dateTimeFormat: DateTimeFormat.onlyTimeAndSinceStart,
    ),
  );

  static void d(String message) => _logger.d(message);

  static void i(String message) => _logger.i(message);

  static void w(String message, [Object? error, StackTrace? stackTrace]) =>
      _logger.w(message, error: error, stackTrace: stackTrace);

  static void e(String message, [Object? error, StackTrace? stackTrace]) {
    _logger.e(message, error: error, stackTrace: stackTrace);
    // Phase 9: forward to Crashlytics here.
  }
}

class _ReleaseAwareFilter extends LogFilter {
  @override
  bool shouldLog(LogEvent event) {
    if (kReleaseMode) {
      return event.level.index >= Level.warning.index;
    }
    return true;
  }
}
