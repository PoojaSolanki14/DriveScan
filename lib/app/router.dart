import 'package:drivescan/app/app_shell.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/auth/presentation/screens/login_screen.dart';
import 'package:drivescan/features/documents/presentation/screens/documents_screen.dart';
import 'package:drivescan/features/home/presentation/screens/home_screen.dart';
import 'package:drivescan/features/settings/presentation/screens/settings_screen.dart';
import 'package:drivescan/features/splash/presentation/screens/splash_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Every route in the app, named so call sites never hard-code path strings.
enum AppRoute {
  splash('/splash'),
  login('/login'),
  home('/'),
  documents('/documents'),
  settings('/settings');

  const AppRoute(this.path);

  final String path;
}

/// Which of the three top-level destinations the app belongs in right now.
///
/// Collapsing startup + session into one value means the redirect below is a
/// pure function of a single input, instead of juggling two async states and
/// the race between them.
enum AppFlowState { starting, signedIn, signedOut }

final Provider<AppFlowState> appFlowStateProvider = Provider<AppFlowState>((
  Ref ref,
) {
  if (ref.watch(appStartupProvider).isLoading) {
    return AppFlowState.starting;
  }
  return ref.watch(authStatusProvider) == AuthStatus.authenticated
      ? AppFlowState.signedIn
      : AppFlowState.signedOut;
});

/// The navigator above the tab shell. Full-screen flows (scanner, PDF
/// viewer, settings) push here so they cover the bottom bar.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  // GoRouter takes a Listenable, not a provider. This bridges the two: the
  // notifier is what wakes the router, while `redirect` still reads the
  // current value from the container. The router itself is built once —
  // watching state here would recreate it on every auth change and lose the
  // navigation stack.
  final _RouterRefreshNotifier refresh = _RouterRefreshNotifier();
  ref.onDispose(refresh.dispose);

  ref.listen<AppFlowState>(
    appFlowStateProvider,
    (AppFlowState? _, AppFlowState _) => refresh.refresh(),
  );

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoute.splash.path,
    refreshListenable: refresh,
    debugLogDiagnostics: kDebugMode,
    routes: <RouteBase>[
      GoRoute(
        path: AppRoute.splash.path,
        name: AppRoute.splash.name,
        builder: (_, _) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoute.login.path,
        name: AppRoute.login.name,
        builder: (_, _) => const LoginScreen(),
      ),
      // Settings is not a tab. Someone who only wants to scan should see two
      // destinations and one big button, not three tabs; account, theme and
      // sign-out live behind the profile picture, which is where every
      // Google app puts them.
      GoRoute(
        path: AppRoute.settings.path,
        name: AppRoute.settings.name,
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, _) => const SettingsScreen(),
      ),
      // The two signed-in tabs. AppShell keeps both alive and supplies the
      // bottom bar with the Scan button between them.
      StatefulShellRoute(
        builder: (_, _, StatefulNavigationShell shell) => shell,
        navigatorContainerBuilder:
            (
              BuildContext _,
              StatefulNavigationShell shell,
              List<Widget> children,
            ) => AppShell(shell: shell, children: children),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoute.home.path,
                name: AppRoute.home.name,
                builder: (_, _) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoute.documents.path,
                name: AppRoute.documents.name,
                builder: (_, _) => const DocumentsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
    // An unknown deep link would otherwise land on go_router's bare default
    // error page with no way out. The redirect below has already sent a
    // signed-out user to login, so reaching this means a session exists and
    // "home" is always a valid escape.
    errorBuilder: (_, _) => const _NotFoundScreen(),
    redirect: (_, GoRouterState state) {
      final AppFlowState flow = ref.read(appFlowStateProvider);
      final String location = state.matchedLocation;

      return switch (flow) {
        // Hold on the splash until we know whether there is a session.
        AppFlowState.starting =>
          location == AppRoute.splash.path ? null : AppRoute.splash.path,

        AppFlowState.signedOut =>
          location == AppRoute.login.path ? null : AppRoute.login.path,

        // Signed in: bounce off the two pre-auth screens, otherwise leave
        // navigation alone so deep links keep working in later phases.
        AppFlowState.signedIn =>
          location == AppRoute.login.path || location == AppRoute.splash.path
              ? AppRoute.home.path
              : null,
      };
    },
  );
});

/// A [Listenable] that simply reports "something changed".
///
/// `ValueNotifier` would suppress a notification when the new value equals the
/// old one; here every signal must reach the router.
class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.link_off_rounded,
                size: 48,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                "This page doesn't exist",
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.go(AppRoute.home.path),
                child: const Text('Go to home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
