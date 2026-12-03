import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/glass_navigation_bar.dart';

enum WorkspaceTab {
  overview('/home', 'Обзор', 'Главная', Icons.home_outlined, Icons.home_rounded),
  catalog('/catalog', 'Товары', 'Каталог', Icons.grid_view_rounded, Icons.grid_view_rounded),
  operations(
    '/operations',
    'История операций',
    'Операции',
    Icons.swap_horiz_rounded,
    Icons.swap_horiz_rounded,
  ),
  clients(
    '/clients',
    'Клиенты',
    'Клиенты',
    Icons.person_add_alt_outlined,
    Icons.people_alt_rounded,
  ),
  profile('/profile', 'Профиль', 'Профиль', Icons.person_outline, Icons.person_rounded);

  const WorkspaceTab(this.path, this.title, this.label, this.icon, this.activeIcon);

  final String path;
  final String title;
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

class WorkspaceShell extends StatelessWidget {
  const WorkspaceShell({super.key, required this.navigation});

  final StatefulNavigationShell navigation;

  static final _items = [
    for (final tab in WorkspaceTab.values)
      (icon: tab.icon, activeIcon: tab.activeIcon, label: tab.label),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBody: true,
    body: navigation,
    bottomNavigationBar: GlassNavigationBar(
      items: _items,
      selectedIndex: navigation.currentIndex,
      onSelected: (index) {
        if (index != navigation.currentIndex) {
          FocusManager.instance.primaryFocus?.unfocus();
          navigation.goBranch(index);
        }
      },
    ),
  );
}
