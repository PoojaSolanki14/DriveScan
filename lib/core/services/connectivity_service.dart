import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drivescan/core/utils/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reports whether the device has a usable network interface.
///
/// Caveat worth remembering: `connectivity_plus` reports *interface* state,
/// not reachability. A device on captive-portal Wi-Fi reads as connected. We
/// use it only to produce a better error message, never as a substitute for
/// handling a request that fails anyway.
class ConnectivityService {
  ConnectivityService({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  Stream<bool> onConnectivityChanged() => _connectivity.onConnectivityChanged
      .map(_isConnected)
      .distinct();

  Future<bool> hasConnection() async {
    try {
      return _isConnected(await _connectivity.checkConnectivity());
    } on Object catch (error, stackTrace) {
      // If the platform channel itself fails, assume connected and let the
      // real request produce the real error. Blocking sign-in because a
      // connectivity probe crashed would be worse than a slightly worse
      // message.
      AppLogger.w('Connectivity check failed', error, stackTrace);
      return true;
    }
  }

  bool _isConnected(List<ConnectivityResult> results) =>
      results.isNotEmpty &&
      results.any((ConnectivityResult r) => r != ConnectivityResult.none);
}

final Provider<ConnectivityService> connectivityServiceProvider =
    Provider<ConnectivityService>((Ref ref) => ConnectivityService());

/// `true` while the device has a network interface up.
///
/// Starts from the synchronous check so the first frame is not `loading`.
final StreamProvider<bool> connectivityProvider = StreamProvider<bool>((
  Ref ref,
) async* {
  final ConnectivityService service = ref.watch(connectivityServiceProvider);
  yield await service.hasConnection();
  yield* service.onConnectivityChanged();
});
