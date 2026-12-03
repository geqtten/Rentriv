import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

// The workspace bar keeps its original palette across app themes.
const _shadow = Color(0xff102d3b);
const _selection = Color(0xffe6eef3);
const _selectedIcon = Color(0xff28536a);
const _unselectedIcon = Color(0xff637683);

typedef GlassNavigationItem = ({IconData icon, IconData activeIcon, String label});

/// Floating tab bar for a [Scaffold] with its body extending beneath the glass.
class GlassNavigationBar extends StatelessWidget {
  const GlassNavigationBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<GlassNavigationItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _radius = BorderRadius.all(Radius.circular(34));
  static const _height = 60.0;

  @override
  Widget build(BuildContext context) {
    final animationDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 250);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: _radius,
            boxShadow: [
              BoxShadow(
                color: _shadow.withValues(alpha: 0.12),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: _radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.72),
                  borderRadius: _radius,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.65)),
                ),
                child: SizedBox(
                  height: _height,
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final itemWidth = constraints.maxWidth / items.length;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            AnimatedPositionedDirectional(
                              duration: animationDuration,
                              curve: Curves.easeOutCubic,
                              start: selectedIndex * itemWidth,
                              top: 0,
                              bottom: 0,
                              width: itemWidth,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _selection,
                                  borderRadius: BorderRadius.all(Radius.circular(29)),
                                ),
                              ),
                            ),
                            Material(
                              type: MaterialType.transparency,
                              child: Row(
                                children: [
                                  for (final (index, item) in items.indexed)
                                    Expanded(
                                      child: _TabButton(
                                        item: item,
                                        selected: index == selectedIndex,
                                        onTap: () => onSelected(index),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.item, required this.selected, required this.onTap});

  final GlassNavigationItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? _selectedIcon : _unselectedIcon;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: item.label,
      onTap: onTap,
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(29)),
        excludeFromSemantics: true,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? item.activeIcon : item.icon, size: 22, color: color),
              const SizedBox(height: 3),
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
