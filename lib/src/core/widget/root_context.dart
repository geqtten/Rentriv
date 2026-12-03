import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_localizations/flutter_localizations.dart';

import '../../feature/session/bloc/session_bloc.dart';
import '../../feature/workspace/bloc/workspace_bloc.dart';
import '../logic/composition_root.dart';
import '../ui/theme.dart';
import 'app_router.dart';

class RootContext extends StatefulWidget {
  const RootContext({super.key, required this.dependencies});
  final AppDependencies dependencies;

  @override
  State<RootContext> createState() => _RootContextState();
}

class _RootContextState extends State<RootContext> {
  late final _dependencies = widget.dependencies;
  late final auth = SessionBloc(repository: _dependencies.session);
  late final workspace = WorkspaceBloc(repository: _dependencies.workspace);
  String? _workspaceUser;
  final routeRefresh = ValueNotifier(0);
  late final StreamSubscription<SessionState> sessionUpdates;
  late final StreamSubscription<WorkspaceState> workspaceUpdates;
  late final GoRouter router;

  @override
  void initState() {
    super.initState();
    router = createAppRouter(session: auth, refresh: routeRefresh);
    sessionUpdates = auth.stream.listen((state) {
      routeRefresh.value++;
      final id = state.session?.userId;
      if (id == _workspaceUser) return;
      _workspaceUser = id;
      if (id != null) {
        workspace.add(const WorkspaceRequested(point: ''));
      } else {
        workspace.add(const WorkspaceCleared());
      }
    });
    workspaceUpdates = workspace.stream.listen((state) {
      if (state.error?.status == 401) auth.add(const SessionExpired());
    });
    auth.add(const SessionRequested());
  }

  @override
  void dispose() {
    sessionUpdates.cancel();
    workspaceUpdates.cancel();
    router.dispose();
    routeRefresh.dispose();
    auth.close();
    workspace.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiRepositoryProvider(
    providers: [
      RepositoryProvider.value(value: _dependencies.session),
      RepositoryProvider.value(value: _dependencies.workspace),
      RepositoryProvider.value(value: _dependencies.inspection),
      RepositoryProvider.value(value: _dependencies.catalog),
      RepositoryProvider.value(value: _dependencies.rental),
      RepositoryProvider.value(value: _dependencies.organization),
    ],
    child: MultiBlocProvider(
      providers: [
        BlocProvider.value(value: auth),
        BlocProvider.value(value: workspace),
      ],
      child: MaterialApp.router(
        title: 'Rentriv',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        routerConfig: router,
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
      ),
    ),
  );
}
