import 'package:drivescan/app/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

GoRoute _route(String path, String label) => GoRoute(
  path: path,
  builder: (_, _) => Scaffold(body: Text('$label body')),
);

/// The opacity actually painted for a tab body — not the animation's
/// target, which was right even while the bug froze the fade.
double _paintedOpacity(WidgetTester tester, String label) {
  final RenderAnimatedOpacity render = tester.renderObject(
    find
        .ancestor(
          of: find.text('$label body'),
          matching: find.byType(AnimatedOpacity),
        )
        .first,
  );
  return render.opacity.value;
}

Widget _app(GoRouter router) =>
    ProviderScope(child: MaterialApp.router(routerConfig: router));

GoRouter _router() => GoRouter(
  initialLocation: '/',
  routes: <RouteBase>[
    StatefulShellRoute(
      builder: (_, _, StatefulNavigationShell shell) => shell,
      navigatorContainerBuilder:
          (_, StatefulNavigationShell shell, List<Widget> children) =>
              AppShell(shell: shell, children: children),
      branches: <StatefulShellBranch>[
        StatefulShellBranch(routes: <RouteBase>[_route('/', 'Home')]),
        StatefulShellBranch(
          routes: <RouteBase>[_route('/documents', 'Documents')],
        ),
      ],
    ),
  ],
);

void main() {
  testWidgets('switching tabs shows the chosen tab and hides the other', (
    WidgetTester tester,
  ) async {
    final GoRouter router = _router();
    addTearDown(router.dispose);

    await tester.pumpWidget(_app(router));
    await tester.pumpAndSettle();
    expect(_paintedOpacity(tester, 'Home'), 1);

    // Forward, then back: going back is what broke, because the frozen
    // outgoing tab sat above the incoming one.
    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(_paintedOpacity(tester, 'Documents'), 1);
    expect(_paintedOpacity(tester, 'Home'), 0);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(_paintedOpacity(tester, 'Home'), 1);
    expect(_paintedOpacity(tester, 'Documents'), 0);
  });

  testWidgets('the bar has exactly two tabs and a Scan button', (
    WidgetTester tester,
  ) async {
    // Settings is deliberately not a tab: a first-time user should see two
    // places to look and one thing to do.
    final GoRouter router = _router();
    addTearDown(router.dispose);

    await tester.pumpWidget(_app(router));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Documents'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Settings'), findsNothing);
    expect(find.bySemanticsLabel('Scan a document'), findsOneWidget);
  });
}
