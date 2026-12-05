import 'package:drivescan/app/app_shell.dart';
import 'package:drivescan/app/constants.dart';
import 'package:drivescan/app/router.dart';
import 'package:drivescan/app/theme.dart';
import 'package:drivescan/core/errors/failure.dart';
import 'package:drivescan/core/storage/storage_provider.dart';
import 'package:drivescan/core/widgets/action_sheet.dart';
import 'package:drivescan/core/widgets/empty_state.dart';
import 'package:drivescan/core/widgets/motion.dart';
import 'package:drivescan/core/widgets/section_header.dart';
import 'package:drivescan/core/widgets/user_avatar.dart';
import 'package:drivescan/features/auth/domain/entities/app_user.dart';
import 'package:drivescan/features/auth/presentation/providers/auth_providers.dart';
import 'package:drivescan/features/documents/presentation/document_actions.dart';
import 'package:drivescan/features/documents/presentation/providers/documents_providers.dart';
import 'package:drivescan/features/documents/presentation/widgets/document_card.dart';
import 'package:drivescan/features/scanner/presentation/providers/scanner_providers.dart';
import 'package:drivescan/features/scanner/services/scanner_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Start of the signed-in app: a greeting, the Scan card, and recent files.
///
/// Three things, in the order a person wants them. Statistics tiles and a
/// security blurb used to sit between the card and the list; they were
/// decoration that pushed the documents below the fold.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppUser? user = ref.watch(currentUserProvider);

    // The router guarantees a session before this screen mounts. This guard
    // covers the single frame between sign-out and the redirect landing.
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final List<Widget> sections = <Widget>[
      _Header(user: user),
      const SizedBox(height: 24),
      const _ScanHero(),
      const SizedBox(height: 16),
      const _DriveNudge(),
      const SizedBox(height: 24),
      const _RecentDocuments(),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(documentsProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(
              AppConstants.screenPadding - 4,
              16,
              AppConstants.screenPadding - 4,
              AppShell.barHeight + 36,
            ),
            children: <Widget>[
              // Sections arrive one after another rather than all at once.
              for (int i = 0; i < sections.length; i++)
                sections[i] is SizedBox
                    ? sections[i]
                    : FadeSlideIn.staggered(index: i ~/ 2, child: sections[i]),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.user});

  final AppUser user;

  static String _greeting(DateTime now) => switch (now.hour) {
    < 12 => 'Good morning',
    < 17 => 'Good afternoon',
    _ => 'Good evening',
  };

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _greeting(DateTime.now()),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                user.greetingName,
                style: theme.textTheme.headlineMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          label: 'Your account and settings',
          excludeSemantics: true,
          child: Tooltip(
            message: 'Account & settings',
            child: InkResponse(
              radius: 32,
              onTap: () => context.pushNamed(AppRoute.settings.name),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: theme.colorScheme.primaryContainer,
                    width: 3,
                  ),
                ),
                child: UserAvatar(
                  initials: user.initials,
                  photoUrl: user.photoUrl,
                  radius: 26,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The primary action. The only gradient on the screen — scanning is what the
/// app is for, and everything else here is secondary to it.
class _ScanHero extends ConsumerWidget {
  const _ScanHero();

  Future<void> _scan(BuildContext context, WidgetRef ref) =>
      scanInto(context, ref, StorageFolder.root);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ScannerCapabilities? capabilities = ref.watch(
      scannerCapabilitiesProvider,
    );
    final BorderRadius radius = BorderRadius.circular(28);

    return Semantics(
      button: true,
      label: 'Scan a document',
      excludeSemantics: true,
      child: PressScale(
        scale: 0.98,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: palette.brandGradient,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: palette.brandGradient.colors.first.withValues(
                  alpha: 0.35,
                ),
                blurRadius: 28,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: () => _scan(context, ref),
              child: ClipRRect(
                borderRadius: radius,
                child: Stack(
                  children: <Widget>[
                    const Positioned(
                      right: -40,
                      top: -50,
                      child: _Glow(size: 180, opacity: 0.16),
                    ),
                    const Positioned(
                      right: 40,
                      bottom: -70,
                      child: _Glow(size: 140, opacity: 0.10),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.25),
                              ),
                            ),
                            child: const Icon(
                              Icons.document_scanner_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Scan a document',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            capabilities?.autoCapture ?? false
                                ? 'Point your camera at any paper. It is '
                                      'captured and straightened for you.'
                                : 'Point your camera at any paper, then '
                                      'drag the corners to straighten it.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.add_a_photo_rounded,
                                  size: 18,
                                  color: palette.brandGradient.colors.first,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Start scanning',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: palette.brandGradient.colors.first,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: opacity),
      ),
    );
  }
}

/// One line asking to connect Google Drive, shown only until it is connected.
///
/// Once connected it disappears rather than turning into a "Connected" tile:
/// a status that never changes is noise on the one screen people see most.
class _DriveNudge extends ConsumerWidget {
  const _DriveNudge();

  Future<void> _connect(BuildContext context, WidgetRef ref) async {
    final Failure? failure = await ref
        .read(driveConnectionProvider.notifier)
        .connect();
    if (!context.mounted) {
      return;
    }
    if (failure != null) {
      showToast(context, failure.message);
    } else if (ref.read(driveConnectionProvider).value ?? false) {
      showToast(context, 'Google Drive connected');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<bool> drive = ref.watch(driveConnectionProvider);
    final bool show = drive.hasValue && drive.value == false;

    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.emphasized,
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.add_to_drive_rounded,
                        color: theme.colorScheme.secondary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Keep copies in Google Drive',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'So your PDFs are safe even if you lose this '
                            'phone.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: drive.isLoading
                          ? null
                          : () => _connect(context, ref),
                      child: const Text('Connect'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _RecentDocuments extends ConsumerWidget {
  const _RecentDocuments();

  static const int _limit = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<StoredFile>> documents = ref.watch(documentsProvider);
    final List<StoredFile> recent =
        documents.value?.take(_limit).toList() ?? const <StoredFile>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(
          title: 'Recent documents',
          actionLabel: recent.isEmpty ? null : 'See all',
          onAction: () => context.goNamed(AppRoute.documents.name),
        ),
        AnimatedSwitcher(
          duration: Motion.medium,
          child: switch (documents) {
            AsyncData<List<StoredFile>>() when recent.isEmpty => Card(
              key: const ValueKey<String>('empty'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                child: EmptyState(
                  icon: Icons.inbox_rounded,
                  title: 'Your PDFs will show up here',
                  message: 'Here is how it works:',
                  showHowItWorks: true,
                ),
              ),
            ),
            AsyncData<List<StoredFile>>() => Column(
              key: const ValueKey<String>('list'),
              children: <Widget>[
                for (int i = 0; i < recent.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FadeSlideIn.staggered(
                      key: ValueKey<String>(recent[i].id),
                      index: i,
                      child: DocumentCard(file: recent[i], showFolder: true),
                    ),
                  ),
              ],
            ),
            _ => const Column(
              key: ValueKey<String>('loading'),
              children: <Widget>[
                DocumentCardSkeleton(),
                SizedBox(height: 10),
                DocumentCardSkeleton(),
              ],
            ),
          },
        ),
      ],
    );
  }
}
