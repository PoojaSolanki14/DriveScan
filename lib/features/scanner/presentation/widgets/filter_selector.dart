import 'package:drivescan/features/scanner/domain/entities/scan_filter.dart';
import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/widgets/page_thumbnail.dart';
import 'package:flutter/material.dart';

/// Horizontal filter carousel showing each option applied to the actual page.
///
/// Live thumbnails rather than icons or swatches: "Magic Color" means nothing
/// as a label, and its effect varies enormously with the lighting of the shot.
/// Each tile is a real render of *this* page, which is only affordable because
/// they are 260px and cached on disk — the same cache the editor already
/// populated.
class FilterSelector extends StatelessWidget {
  const FilterSelector({
    required this.page,
    required this.onFilterSelected,
    super.key,
    this.onApplyToAll,
  });

  final ScanPage page;
  final ValueChanged<ScanFilter> onFilterSelected;

  /// Offered once a session has more than one page.
  final VoidCallback? onApplyToAll;

  static const double _tileWidth = 76;
  static const double _tileHeight = 96;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
          child: Row(
            children: <Widget>[
              Text('Enhance', style: theme.textTheme.titleSmall),
              const Spacer(),
              if (onApplyToAll != null)
                TextButton.icon(
                  onPressed: onApplyToAll,
                  icon: const Icon(Icons.done_all_rounded, size: 18),
                  label: const Text('Apply to all'),
                ),
            ],
          ),
        ),
        SizedBox(
          height: _tileHeight + 26,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: ScanFilter.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (BuildContext context, int index) {
              final ScanFilter filter = ScanFilter.values[index];
              return _FilterTile(
                // A copy of the page with only the filter swapped, so the tile
                // renders exactly what selecting it would produce.
                page: page.copyWith(filter: filter),
                label: filter.label,
                isSelected: page.filter == filter,
                width: _tileWidth,
                height: _tileHeight,
                onTap: () => onFilterSelected(filter),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FilterTile extends StatelessWidget {
  const _FilterTile({
    required this.page,
    required this.label,
    required this.isSelected,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final ScanPage page;
  final String label;
  final bool isSelected;
  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '$label filter',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: height,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? scheme.primary : scheme.outlineVariant,
                    width: isSelected ? 2.5 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: PageImage(page: page),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
