import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rentriv/src/core/data/api.dart';
import 'package:rentriv/src/core/logic/composition_root.dart';
import 'package:rentriv/src/feature/inspection/bloc/inspection_bloc.dart';
import 'package:rentriv/src/feature/inspection/data/inspection_repository.dart';
import 'package:rentriv/src/feature/inspection/widget/inspection_form.dart';
import 'package:rentriv/src/feature/inspection/widget/inspection_page.dart';
import 'package:rentriv/src/feature/session/model/session.dart';
import 'package:rentriv/src/feature/workspace/bloc/workspace_bloc.dart';

import 'support/memory_session_data_source.dart';
import 'support/memory_store.dart';

void main() {
  testWidgets('accepting a defect adds a remark while preserving the staff comment', (
    tester,
  ) async {
    final finding = <String, Object?>{
      'id': 'finding',
      'angle': 'Общий вид',
      'status': 'possible_change',
      'description': 'Царапина на корпусе.',
    };
    final comparison = <String, Object?>{
      'state': 'running',
      'pair_count': 2,
      'findings': <Object?>[],
    };
    final record = <String, Object?>{
      'id': 'inspection',
      'item_id': 'rental-item',
      'revision': 1,
      'kind': 'return',
      'status': 'draft',
      'ai': comparison,
    };
    var statusRequests = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'PATCH') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (path == '/api/ai-findings/finding') {
          finding.addAll(body);
          if (body['review_status'] == 'accepted') {
            final entry = '${finding['angle']} — ${finding['description']}';
            finding['notes_entry'] = entry;
            record['notes'] = '${record['notes']}\n\n$entry';
          } else {
            final entry = finding.remove('notes_entry');
            record['notes'] = (record['notes'] as String).replaceFirst('\n\n$entry', '');
          }
          record['revision'] = (record['revision'] as int) + 1;
          return http.Response('{}', 200);
        }
        expectSync(path, '/api/inspections/inspection');
        record.addAll(body);
        record['revision'] = 2;
      } else {
        expectSync(path, '/api/inspections/inspection');
        statusRequests++;
      }
      return http.Response.bytes(utf8.encode(jsonEncode(record)), 200);
    });
    final credentials = MemorySessionDataSource()
      ..value = const Session(
        userId: 'user',
        organizationId: 'company',
        accessToken: 'access',
        refreshToken: 'refresh',
      );
    final app = composeDependencies(
      api: Api('https://rentriv.test', client),
      localStore: MemoryStore(),
      sessionDataSource: credentials,
    );
    await app.session.restore();
    final bloc = InspectionBloc(repository: app.inspection, inspectionId: 'inspection');
    addTearDown(bloc.close);
    bloc.add(const InspectionRequested());

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: bloc,
          child: Scaffold(
            body: SingleChildScrollView(
              child: BlocBuilder<InspectionBloc, InspectionState>(
                builder: (context, state) {
                  final draft = state.draft;
                  if (draft == null) return const SizedBox.shrink();
                  return InspectionSummaryForm(
                    state: state,
                    draft: draft,
                    progress: InspectionProgressView.from(draft),
                    disabled: state.busy,
                    canManage: false,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    const remark = 'Общий вид — Царапина на корпусе.';
    expect(bloc.state, isA<InspectionReady>(), reason: bloc.state.error);
    final staffComment = find.byType(TextField).first;
    expect(find.text(remark), findsNothing);
    await tester.enterText(staffComment, 'Кабель цел.');
    await tester.pumpAndSettle();
    expect(find.text('Сравнено 0 из 2 ракурсов.'), findsOneWidget);
    comparison['findings'] = [finding];
    final beforePoll = statusRequests;
    bloc
      ..requestStatus()
      ..requestStatus();
    await tester.pumpAndSettle();
    expect(statusRequests, beforePoll + 1);
    expect(find.text('Сравнено 1 из 2 ракурсов.'), findsOneWidget);
    expect(find.text('Кабель цел.'), findsOneWidget);
    expect(record['notes'], isNull);
    await tester.ensureVisible(find.text('Принять'));
    await tester.tap(find.text('Принять'));
    await tester.pumpAndSettle();
    expect(find.text('Сохранить'), findsNothing);
    expect(find.text('Принять'), findsNothing);
    expect(finding['review_status'], 'accepted');
    const merged = 'Кабель цел.\n\n$remark';
    expect(record['notes'], merged);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, merged);
    expect(find.text(remark), findsNothing);

    final reviewedRow = find.widgetWithText(ExpansionTile, 'Принято');
    expect(find.text('Отклонить'), findsNothing);
    await tester.ensureVisible(reviewedRow);
    await tester.tap(reviewedRow);
    await tester.pumpAndSettle();
    expect(find.text('Царапина на корпусе.'), findsNothing);
    await tester.ensureVisible(find.text('Отклонить'));
    await tester.tap(find.text('Отклонить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text(remark), findsNothing);
    expect(find.text('Кабель цел.'), findsOneWidget);
  });
  testWidgets('the inspection polls every two seconds until all AI pairs are ready', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final comparison = <String, Object?>{
      'state': 'running',
      'pair_count': 2,
      'findings': <Object?>[],
    };
    var requests = 0;
    final client = MockClient((request) async {
      expectSync(request.url.path, '/api/inspections/inspection');
      requests++;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'id': 'inspection',
            'item_id': 'rental-item',
            'revision': 1,
            'kind': 'return',
            'status': 'draft',
            'ai': comparison,
          }),
        ),
        200,
      );
    });
    final credentials = MemorySessionDataSource()
      ..value = const Session(
        userId: 'user',
        organizationId: 'company',
        accessToken: 'access',
        refreshToken: 'refresh',
      );
    final app = composeDependencies(
      api: Api('https://rentriv.test', client),
      localStore: MemoryStore(),
      sessionDataSource: credentials,
    );
    await app.session.restore();
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryProvider<InspectionRepository>.value(
          value: app.inspection,
          child: BlocProvider(
            create: (_) => WorkspaceBloc(repository: app.workspace),
            child: const InspectionPage('inspection'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, 1);

    comparison['findings'] = [
      {
        'id': 'first',
        'angle': 'Общий вид',
        'status': 'no_obvious_change',
        'description': 'Снимки совпадают.',
      },
    ];
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(requests, 2);

    comparison['state'] = 'ready';
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(requests, 3);

    await tester.pump(const Duration(seconds: 9));
    expect(requests, 3);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
