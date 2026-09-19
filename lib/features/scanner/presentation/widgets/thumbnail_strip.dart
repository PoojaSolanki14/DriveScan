import 'package:drivescan/features/scanner/domain/entities/scan_page.dart';
import 'package:drivescan/features/scanner/presentation/widgets/page_thumbnail.dart';
import 'package:flutter/material.dart';

/// The page carousel along the bottom of the editor.
///
/// Doubles as the reorder surface: a long press lifts a page and it can be
/// dragged into a new position. `ReorderableListView` is used rather than a
/// hand-rolled drag because it brings the auto-scroll-at-edges behaviour that
/// makes reordering a twenty-page document possible at all.
class ThumbnailStrip extends StatelessWidget {
  const ThumbnailStrip({
    required this.pages,
    required this.selectedIndex,
    required this.onSelected,
    required this.onReorder,
    required this.onAddPage,
    super.key,
  });

  final List<ScanPage> pages;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onAddPage;

  static const double height = 108;
  static const double _tileWidth = 62;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              itemCount: pages.length,
              // onReorderItem, not the deprecated onReorder: it hands back the
              // final index rather than a raw one that needs decrementing on a
              // downward drag.
              onReorderItem: onReorder,
              buildDefaultDragHandles: false,
              proxyDecorator:
                  (Widget child, int index, Animation<double> animation) {
                    return AnimatedBuilder(
                      animation: animation,
                      builder: (BuildContext context, Widget? c) {
                        final double lift = Curves.easeOut.transform(
                          animation.value,
                        );
                        return Transform.scale(
                          scale: 1 + lift * 0.08,
                          child: Material(
                            color: Colors.transparent,
                            elevation: lift * 8,
                            borderRadius: BorderRadius.circular(8),
                            child: c,
                          ),
                        );
                      },
                      child: child,
                    );
                  },
              itemBuilder: (BuildContext context, int index) {
                final ScanPage page = pages[index];
                return ReorderableDelayedDragStartListener(
                  key: ValueKey<String>(page.id),
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _ThumbnailTile(
                      page: page,
                      pageNumber: index + 1,
                      isSelected: index == selectedIndex,
                      width: _tileWidth,
                      onTap: () => onSelected(index),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12, left: 4),
            child: _AddPageButton(onTap: onAddPage),
          ),
        ],
      ),
    );
  }
}

class _ThumbnailTile extends StatelessWidget {
  const _ThumbnailTile({
    required this.page,
    required this.pageNumber,
    required this.isSelected,
    required this.width,
    required this.onTap,
  });

  final ScanPage page;
  final int pageNumber;
  final bool isSelected;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Page $pageNumber',
      hint: 'Long press to reorder',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSelected
                          ? scheme.primary
                          : scheme.outlineVariant,
                      width: isSelected ? 2.5 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: PageImage(page: page),
                ),
              ),
              Positioned(
                left: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? scheme.primary : Colors.black87,
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(6),
                      bottomLeft: Radius.circular(6),
                    ),
                  ),
                  child: Text(
                    '$pageNumber',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: isSelected ? scheme.onPrimary : Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddPageButton extends StatelessWidget {
  const _AddPageButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: 'Add page',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 56,
          height: 74,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: scheme.primaryContainer,
          ),
          child: Icon(
            Icons.add_a_photo_outlined,
            color: scheme.onPrimaryContainer,
            semanticLabel: 'Add page',
          ),
        ),
      ),
    );
  }
}
