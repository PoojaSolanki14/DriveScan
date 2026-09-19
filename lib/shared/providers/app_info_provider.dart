import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// App name / version / build number, read from the platform bundle.
///
/// Surfaced on the login and settings screens so a bug report can name the
/// exact build without the user digging through system settings.
final FutureProvider<PackageInfo> packageInfoProvider =
    FutureProvider<PackageInfo>((Ref ref) => PackageInfo.fromPlatform());

/// Formatted as `1.0.0 (1)`, or an empty string while loading.
final Provider<String> appVersionProvider = Provider<String>((Ref ref) {
  final PackageInfo? info = ref.watch(packageInfoProvider).value;
  if (info == null) {
    return '';
  }
  return '${info.version} (${info.buildNumber})';
});
