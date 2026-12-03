import 'dart:convert';

import 'package:rentriv/src/core/data/api.dart';
import 'package:rentriv/src/core/data/local_store.dart';
import 'package:rentriv/src/core/logic/composition_root.dart';
import 'package:rentriv/src/core/ui/glass_navigation_bar.dart';
import 'package:rentriv/src/core/widget/root_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/memory_session_data_source.dart';
import 'support/memory_store.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  for (final (label, entryRole, serverRole) in [
    ('Владелец', 'owner', 'owner'),
    ('Сотрудник', 'employee', 'operator'),
  ]) {
    testWidgets('$label can enter demo without credentials', (tester) async {
      tester.view.physicalSize = const Size(402, 858);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? requestedRole;
      final client = MockClient((request) async {
        final response = switch ((request.method, request.url.path)) {
          ('GET', '/api/demo') => {'enabled': true},
          ('GET', '/api/auth/recovery') => {'enabled': false},
          ('POST', '/api/demo') => () {
            requestedRole = (jsonDecode(request.body) as Map)['entry_role'] as String?;
            return {
              'user_id': 'user',
              'organization': 'organization',
              'access': 'access',
              'refresh': 'refresh',
            };
          }(),
          ('GET', '/api/auth/me') => {
            'organizations': [
              {'id': 'organization', 'name': 'Тест Прокат'},
            ],
          },
          ('GET', '/api/equipment') => [],
          ('GET', '/api/workspace') => {
            'profile': {
              'user_id': 'user',
              'name': 'Тестовый сотрудник',
              'email': 'sample@demo.invalid',
              'org_id': 'organization',
              'org_name': 'Тест Прокат',
              'role': serverRole,
            },
            'locations': [],
            'equipment': [],
            'rentals': [],
            'templates': [],
            'counts': {'total': 0, 'available': 0, 'rented': 0, 'drafts': 0},
          },
          _ => throw StateError('Unexpected API request: ${request.url}'),
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode(response)),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      });
      final deps = composeDependencies(
        api: Api('https://rentriv.test', client),
        localStore: MemoryStore(),
        sessionDataSource: MemorySessionDataSource(),
      );
      await tester.pumpWidget(RootContext(dependencies: deps));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Продолжить в демо'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Продолжить в демо'));
      await tester.pumpAndSettle();
      expect(requestedRole, entryRole);
      expect(find.text('Обзор'), findsOneWidget);
      expect(
        find.text('Тест Прокат'),
        findsOneWidget,
        reason: tester.widgetList<Text>(find.byType(Text)).map((item) => item.data).join(' | '),
      );
      if (entryRole == 'owner') {
        final bar = find.byType(GlassNavigationBar);
        final originalBar = tester.element(bar);
        final homeList = tester.widget<ListView>(find.byType(ListView));
        expect((homeList.padding! as EdgeInsets).bottom, greaterThan(60));

        await tester.tap(find.text('Каталог').hitTestable());
        await tester.pump();
        expect(find.text('Обзор'), findsOneWidget);
        expect(tester.element(bar), same(originalBar));
        await tester.pumpAndSettle();
        expect(find.text('Товары'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'Makita');
        await tester.tap(find.text('Главная').hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Уведомления'));
        await tester.pumpAndSettle();
        expect(find.text('Уведомления'), findsOneWidget);
        expect(bar, findsNothing);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Каталог').hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Makita'), findsOneWidget);
        expect(tester.element(bar), same(originalBar));
      }
      await tester.tap(find.text('Профиль').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Сотрудники'), entryRole == 'owner' ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('login stays still when it fits and scrolls to the bottom on a short screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = MockClient((_) async => http.Response('{"enabled":true}', 200));
    await tester.pumpWidget(
      RootContext(
        dependencies: composeDependencies(
          api: Api('https://rentriv.test', client),
          localStore: MemoryStore(),
          sessionDataSource: MemorySessionDataSource(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = find
        .descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.maxScrollExtent, 0);
    await tester.drag(scroll, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);

    tester.view.physicalSize = const Size(402, 520);
    await tester.pumpAndSettle();
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(scroll, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    await tester.scrollUntilVisible(
      find.text('Продолжить в демо').hitTestable(),
      100,
      scrollable: scroll,
    );
    expect(position.pixels, greaterThan(0));
    expect(find.text('Продолжить в демо').hitTestable(), findsOneWidget);
  });

  testWidgets('Owner creation and employee invitation use different forms', (tester) async {
    tester.view.physicalSize = const Size(402, 858);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = Api(
      'https://rentriv.test',
      MockClient((_) async => http.Response('{"enabled":true}', 200)),
    );
    await tester.pumpWidget(
      RootContext(
        dependencies: composeDependencies(
          api: api,
          localStore: LocalStore(),
          sessionDataSource: MemorySessionDataSource(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Создать организацию').hitTestable(),
      110,
      scrollable: find.byType(Scrollable).first,
    );
    final owner = find.text('Создать организацию').first;
    await tester.tap(owner);
    await tester.pumpAndSettle();
    expect(find.text('Название организации'), findsOneWidget);
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Присоединиться по приглашению').hitTestable(),
      110,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Присоединиться по приглашению'));
    await tester.pumpAndSettle();
    expect(find.text('Код приглашения'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
