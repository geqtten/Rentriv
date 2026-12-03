import 'dart:convert';

import 'package:rentriv/src/core/data/api.dart';
import 'package:rentriv/src/core/logic/composition_root.dart';
import 'package:rentriv/src/core/widget/root_context.dart';
import 'package:rentriv/src/feature/catalog/data/catalog_data_source.dart';
import 'package:rentriv/src/feature/catalog/data/catalog_repository.dart';
import 'package:rentriv/src/feature/inspection/bloc/inspection_bloc.dart';
import 'package:rentriv/src/feature/inspection/model/inspection.dart';
import 'package:rentriv/src/feature/session/model/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/memory_session_data_source.dart';
import 'support/memory_store.dart';

const _category = {
  'id': 'clothes',
  'name': 'Одежда',
  'fields': [
    {'id': 'size', 'label': 'Размер', 'kind': 'text', 'required': true},
  ],
};

const _product = {
  'id': 'jacket',
  'name': 'Синяя куртка',
  'model': '',
  'category': 'Одежда',
  'category_id': 'clothes',
  'status': 'available',
  'condition': 'available',
  'inventory_no': 'EQ-003',
  'serial_no': '',
  'sku': 'JACKET-M',
  'qr_token': 'qr-jacket',
  'location_name': 'Склад',
  'location_id': 'warehouse',
};

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('manual scanner search finds the exact inventory number after a QR miss', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      final uri = request.url;
      requests.add(uri);
      if (uri.pathSegments[1] == 'qr') return http.Response('{}', 404);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {..._product, 'id': 'other-item', 'sku': 'ИНВ-005'},
            {..._product, 'inventory_no': 'ИНВ-005'},
          ]),
        ),
        200,
      );
    });
    final catalog = CatalogRepositoryImpl(
      CatalogDataSourceImpl(Api('https://rentriv.test', client)),
    );

    final item = await catalog.resolveManualCode(' инв-005 ');

    expect(item.id, 'jacket');
    expect(requests.map((uri) => uri.pathSegments[1]), ['qr', 'equipment']);
    expect(requests.last.queryParameters['q'], 'инв-005');
  });

  test('manual scanner search still opens a pasted QR link directly', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/qr/qr-jacket');
      return http.Response.bytes(utf8.encode(jsonEncode(_product)), 200);
    });
    final catalog = CatalogRepositoryImpl(
      CatalogDataSourceImpl(Api('https://rentriv.test', client)),
    );

    final item = await catalog.resolveManualCode('https://rentriv.test/qr/qr-jacket');

    expect(item.id, 'jacket');
  });

  testWidgets('a product uses the selected category fields without a template', (tester) async {
    Map<String, dynamic>? submitted;
    await _mount(tester, (request) {
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/equipment'):
          return [_product];
        case ('POST', '/api/equipment'):
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return _product;
        default:
          throw StateError('Unexpected request: ${request.url}');
      }
    });
    await tester.tap(find.text('Каталог'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Добавить товар'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Название товара'), 'Куртка');
    await tester.tap(find.text('Категория').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Одежда').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить товар'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Заполните поле'), findsOneWidget);
    expect(submitted, isNull);

    await tester.enterText(find.widgetWithText(TextField, 'Размер *'), 'M');
    await tester.tap(find.text('Сохранить товар'));
    await tester.pumpAndSettle();
    expect(submitted?['category_id'], 'clothes');
    expect(submitted?['attributes'], {'size': 'M'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('order return finds a product by SKU and opens its inspection', (tester) async {
    Map<String, dynamic>? submitted;
    final searches = <String?>[];
    await _mount(tester, (request) {
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/equipment'):
          searches.add(request.url.queryParameters['q']);
          return [_product];
        case ('POST', '/api/order-returns'):
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return {'id': 'order-inspection'};
        case ('GET', '/api/inspections/order-inspection'):
          return {
            'id': 'order-inspection',
            'item_id': 'order-rental-item',
            'revision': 1,
            'kind': 'order_return',
            'status': 'draft',
            'equipment_name': 'Синяя куртка',
            'inventory_no': 'EQ-003',
            'location_name': 'Склад',
            'external_ref': 'ORDER-570',
            'sku': 'JACKET-M',
            'quantity': 2,
            'angles': ['Товар'],
            'checklist_schema': ['Товар соответствует заказу'],
            'kit': {'Упаковка': null},
          };
        default:
          throw StateError('Unexpected request: ${request.url}');
      }
    });
    await tester.tap(find.text('Возврат по заказу'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать осмотр'));
    await tester.pumpAndSettle();
    expect(find.text('Введите номер заказа'), findsOneWidget);
    expect(submitted, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Номер заказа'), 'ORDER-570');
    await tester.tap(find.text('Выбрать товар'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Название, артикул или номер'),
      'JACKET-M',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(searches.last, 'JACKET-M');
    await tester.tap(find.text('Синяя куртка').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Количество'), '2');
    await tester.tap(find.text('Начать осмотр'));
    await tester.pumpAndSettle();
    expect(submitted, {'order_ref': 'ORDER-570', 'equipment_id': 'jacket', 'quantity': 2});
    expect(find.text('Заказ ORDER-570 · 2 шт.'), findsOneWidget);

    FilledButton nextButton() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Далее'));
    expect(nextButton().onPressed, isNull);
    await tester.tap(find.text('Фото'), warnIfMissed: false);
    await tester.tap(find.text('Итог'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Товар соответствует заказу'), findsOneWidget);

    await tester.tap(find.text('Да'));
    await tester.pumpAndSettle();
    expect(nextButton().onPressed, isNull);
    expect(find.text('Укажите наличие всех комплектующих.'), findsOneWidget);

    await tester.tap(find.text('В наличии'));
    await tester.pumpAndSettle();
    expect(nextButton().onPressed, isNotNull);
    await tester.tap(find.text('Итог'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Чек-лист'), findsOneWidget);

    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Добавьте фото всех обязательных ракурсов.'), findsOneWidget);
    expect(nextButton().onPressed, isNull);
    await tester.tap(find.text('Итог'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Фотографии'), findsOneWidget);

    const photo =
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGPU8AhjYGBgYgADAAlEAMqlTSasAAAAAElFTkSuQmCC';
    tester
        .element(find.text('Добавить фото'))
        .read<InspectionBloc>()
        .add(
          InspectionPhotoSelected(
            InspectionPhotoSelection(
              angle: 'Товар',
              bytes: base64Decode(photo),
              source: PhotoSource.gallery,
            ),
          ),
        );
    await tester.pumpAndSettle();
    expect(nextButton().onPressed, isNotNull);
    await tester.tap(find.text('Итог'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Подтвердить возврат заказа'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Проверка'));
    await tester.pumpAndSettle();
    expect(find.text('Товар соответствует заказу'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mount(WidgetTester tester, Object Function(http.Request) feature) async {
  tester.view.physicalSize = const Size(402, 858);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final client = MockClient((request) async {
    final Object data = switch (request.url.path) {
      '/api/demo' || '/api/auth/recovery' => {'enabled': false},
      '/api/auth/me' => {
        'organizations': [
          {'id': 'company', 'name': 'Склад'},
        ],
      },
      '/api/workspace' => {
        'profile': {
          'user_id': 'user',
          'name': 'Владелец',
          'email': 'shop@example.test',
          'org_id': 'company',
          'org_name': 'Магазин',
          'role': 'owner',
        },
        'categories': [_category],
        'equipment': [_product],
        'locations': [
          {'id': 'warehouse', 'name': 'Склад', 'timezone': 'Europe/Moscow'},
        ],
      },
      _ => feature(request),
    };
    return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
  });
  await tester.pumpWidget(
    RootContext(
      dependencies: composeDependencies(
        api: Api('https://rentriv.test', client),
        localStore: MemoryStore(),
        sessionDataSource: MemorySessionDataSource()
          ..value = const Session(
            userId: 'user',
            accessToken: 'access',
            refreshToken: 'refresh',
            organizationId: 'company',
          ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
