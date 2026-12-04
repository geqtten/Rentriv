import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../feature/inspection/widget/inspection_page.dart';
import '../../feature/inspection/widget/local_drafts_page.dart';
import '../../feature/session/bloc/session_bloc.dart';
import '../../feature/session/widget/sign_in.dart';
import '../../feature/workspace/bloc/workspace_bloc.dart';
import '../../feature/catalog/widget/equipment_page.dart';
import '../../feature/catalog/widget/categories_page.dart';
import '../../feature/catalog/widget/scanner_page.dart';
import '../../feature/workspace/widget/home.dart';
import '../../feature/workspace/widget/workspace_shell.dart';
import '../ui/fade_indexed_stack.dart';
import '../../feature/workspace/widget/notifications.dart';
import '../../feature/workspace/widget/rental_analytics_page.dart';
import '../../feature/rental/widget/new_rental.dart';
import '../../feature/rental/widget/order_return_page.dart';
import '../../feature/rental/widget/rental_page.dart';
import '../../feature/rental/widget/rentals.dart';
import '../../feature/organization/widget/audit_page.dart';
import '../../feature/organization/widget/points_page.dart';
import '../../feature/organization/widget/team_page.dart';
import '../../feature/organization/widget/templates_page.dart';

GoRouter createAppRouter({required SessionBloc session, required Listenable refresh}) {
  return GoRouter(
    initialLocation: '/login',
    refreshListenable: refresh,
    redirect: (context, state) {
      final signIn = session.state;
      final login = state.matchedLocation == '/login';
      if (!signIn.signedIn && !login) {
        return state.uri.scheme == 'rentriv' && state.uri.host == 'invite'
            ? '/login?${state.uri.query}'
            : '/login';
      }
      if (signIn.signedIn && login) return WorkspaceTab.overview.path;
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => SignIn(invitation: state.uri.queryParameters['token']),
      ),
      StatefulShellRoute(
        builder: (context, state, navigation) => WorkspaceShell(navigation: navigation),
        navigatorContainerBuilder: (context, navigation, children) =>
            FadeIndexedStack(index: navigation.currentIndex, children: children),
        branches: [
          for (final tab in WorkspaceTab.values)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: tab.path,
                  pageBuilder: (context, state) => NoTransitionPage(
                    key: state.pageKey,
                    child: WorkspacePage(tab: tab),
                  ),
                ),
              ],
            ),
        ],
      ),
      GoRoute(
        path: '/new',
        builder: (context, state) => NewRental(preselected: state.uri.queryParameters['equipment']),
      ),
      GoRoute(
        path: '/order-return',
        builder: (context, state) =>
            OrderReturnPage(preselectedId: state.uri.queryParameters['equipment']),
      ),
      GoRoute(
        path: '/scan',
        builder: (context, state) => const ScannerPage(),
      ),
      GoRoute(
        path: '/equipment/:id',
        builder: (context, state) => EquipmentPage(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/rentals',
        builder: (context, state) => _RentalIndex(
          filter: state.uri.queryParameters['filter'] ?? 'all',
          query: state.uri.queryParameters['query'] ?? '',
        ),
      ),
      GoRoute(
        path: '/rentals/:id',
        builder: (context, state) => RentalPage(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/inspections/:id',
        builder: (context, state) => InspectionPage(state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/drafts',
        builder: (context, state) => const LocalDraftsPage(),
      ),
      GoRoute(
        path: '/points',
        builder: (context, state) => const PointsPage(),
      ),
      GoRoute(path: '/categories', builder: (context, state) => const CategoriesPage()),
      GoRoute(path: '/team', builder: (context, state) => const TeamPage()),
      GoRoute(path: '/analytics', builder: (context, state) => const RentalAnalyticsPage()),
      GoRoute(
        path: '/templates',
        builder: (context, state) => const TemplatesPage(),
      ),
      GoRoute(path: '/audit', builder: (context, state) => const AuditPage()),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => NotificationsPage(filter: state.uri.queryParameters['filter']),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('Rentriv')),
      body: Center(
        child: FilledButton(
          onPressed: () => context.go(WorkspaceTab.overview.path),
          child: const Text('На главную'),
        ),
      ),
    ),
  );
}

class _RentalIndex extends StatelessWidget {
  const _RentalIndex({required this.filter, required this.query});
  final String filter, query;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(switch (filter) {
        'orders' => 'Возвраты заказов',
        'draft' => 'Черновики осмотров',
        _ => 'Аренды и возвраты',
      }),
    ),
    body: RentalsList(
      rentals: context.watch<WorkspaceBloc>().state.snapshot?.rentals ?? [],
      initial: filter,
      query: query,
    ),
  );
}
