import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/features/documents/presentation/document_actions.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The signed-in frame: two tabs with the Scan button between them.
///
/// The bar is built by hand rather than with [NavigationBar] because its
/// centre is not a tab. Scanning is the reason the app exists, so it gets
/// the biggest, brightest control on screen, in the one place a thumb rests.
/// Everything else — Home, Documents — is a place to *look*; Scan is the
/// thing to *do*.
///
/// Each tab keeps its own navigator (scroll position, search text survive a
/// tab switch). Full-screen flows — the scanner, the PDF viewer, settings —
/// are pushed on the *root* navigator so they cover the bar.
class AppShell extends ConsumerWidget {
  const AppShell({required this.shell, required this.children, super.key});

  final StatefulNavigationShell shell;
  final List<Widget> children;

  /// Height of the bar itself, excluding the system inset. Screens that
  /// scroll to the bottom pad by this plus the Scan button's overhang.
  static const double barHeight = 68;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      // The Scan button rises above the bar; the body must not be clipped at
      // the bar's top edge or the button's shadow is cut flat.
      extendBody: true,
      body: _FadeThroughStack(index: shell.currentIndex, children: children),
      bottomNavigationBar: _BottomBar(
        selectedIndex: shell.currentIndex,
        onSelected: (int index) {
          HapticFeedback.selectionClick();
          // Tabs stay alive, so a document saved from a scan started on
          // Home would otherwise not appear until a pull-to-refresh.
          ref.invalidate(documentsProvider);
          // Re-tapping the current tab returns it to its root.
          shell.goBranch(index, initialLocation: index == shell.currentIndex);
        },
        onScan: () => scanInto(context, ref, StorageFolder.root),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.selectedIndex,
    required this.onSelected,
    required this.onScan,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: AppShell.barHeight,
          child: Row(
            children: <Widget>[
              Expanded(
                child: _BarItem(
                  icon: Icons.home_outlined,
                  selectedIcon: Icons.home_rounded,
                  label: 'Home',
                  selected: selectedIndex == 0,
                  onTap: () => onSelected(0),
                ),
              ),
              _ScanButton(onTap: onScan),
              Expanded(
                child: _BarItem(
                  icon: Icons.folder_outlined,
                  selectedIcon: Icons.folder_rounded,
                  label: 'Documents',
                  selected: selectedIndex == 1,
                  onTap: () => onSelected(1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarItem extends StatelessWidget {
  const _BarItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color foreground = selected
        ? scheme.onSurface
        : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 48,
        highlightShape: BoxShape.rectangle,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            AnimatedContainer(
              duration: Motion.medium,
              curve: Motion.emphasized,
              width: 60,
              height: 32,
              decoration: BoxDecoration(
                color: selected ? scheme.primaryContainer : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: AnimatedSwitcher(
                duration: Motion.short,
                child: Icon(
                  selected ? selectedIcon : icon,
                  key: ValueKey<bool>(selected),
                  size: 24,
                  color: selected ? scheme.onPrimaryContainer : foreground,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: foreground,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The raised, gradient Scan button in the middle of the bar.
class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.onTap});

  final VoidCallback onTap;

  static const double diameter = 64;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette = AppPalette.of(context);

    return Semantics(
      button: true,
      label: 'Scan a document',
      excludeSemantics: true,
      child: SizedBox(
        width: 104,
        child: PressScale(
          scale: 0.92,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.lightImpact();
              onTap();
            },
            // A Stack with clipping off, not a Column: the disc is taller
            // than the bar on purpose (it rises above it, which is what
            // makes it read as the primary control rather than a third
            // tab), and a Column would overflow by exactly that amount.
            child: SizedBox(
              height: AppShell.barHeight,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: <Widget>[
                  Positioned(
                    top: -18,
                    child: Container(
                      width: diameter,
                      height: diameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: palette.brandGradient,
                        border: Border.all(
                          color: theme.colorScheme.surfaceContainerLow,
                          width: 4,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: palette.brandGradient.colors.first
                                .withValues(alpha: 0.4),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.document_scanner_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 6,
                    child: Text(
                      'Scan',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cross-fades between tab bodies with a subtle scale, instead of the hard cut
/// of a bare IndexedStack. Inactive tabs stay mounted (state preserved) but
/// stop ticking, ignore input and drop out of the semantics tree.
class _FadeThroughStack extends StatelessWidget {
  const _FadeThroughStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final bool reduced = Motion.reduced(context);
    final Duration duration = reduced ? Duration.zero : Motion.medium;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        for (int i = 0; i < children.length; i++)
          _Tab(
            key: ValueKey<int>(i),
            active: i == index,
            duration: duration,
            child: children[i],
          ),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.active,
    required this.duration,
    required this.child,
    super.key,
  });

  final bool active;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !active,
      child: ExcludeFocus(
        excluding: !active,
        child: ExcludeSemantics(
          excluding: !active,
          // The fade must sit *outside* TickerMode: a muted ticker freezes
          // the outgoing tab's fade at full opacity, and when that tab is
          // higher in the stack it covers the one just selected.
          child: AnimatedOpacity(
            opacity: active ? 1 : 0,
            duration: duration,
            curve: Motion.emphasized,
            child: AnimatedScale(
              scale: active ? 1 : 0.985,
              duration: duration,
              curve: Motion.emphasized,
              child: TickerMode(enabled: active, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
