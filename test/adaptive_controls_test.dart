import 'package:rentriv/src/core/ui/adaptive_date_picker.dart';
import 'package:rentriv/src/core/ui/adaptive_dialog.dart';
import 'package:rentriv/src/core/ui/theme.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('filter labels keep contrasting colors when selection changes', (tester) async {
    var showDrafts = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Row(
              children: [
                ChoiceChip(
                  label: const Text('Все'),
                  selected: !showDrafts,
                  onSelected: (_) => setState(() => showDrafts = false),
                ),
                ChoiceChip(
                  label: const Text('Черновики'),
                  selected: showDrafts,
                  onSelected: (_) => setState(() => showDrafts = true),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Color? labelColor(String label) {
      final text = tester.element(find.text(label));
      return DefaultTextStyle.of(text).style.color;
    }

    expect(labelColor('Все'), ink);
    expect(labelColor('Черновики'), Colors.white);
    await tester.tap(find.text('Все'));
    await tester.pumpAndSettle();
    expect(labelColor('Все'), Colors.white);
    expect(labelColor('Черновики'), ink);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('date picker opens in $platform style and returns a date within bounds', (
      tester,
    ) async {
      final first = DateTime(2026, 12, 3, 17);
      DateTime? selection;
      await _mount(tester, platform, (context) async {
        selection = await showAdaptiveDatePicker(
          context,
          title: 'Плановая дата возврата',
          initialDate: DateTime(2026, 12, 2),
          firstDate: first,
          lastDate: DateTime(2031, 12, 3),
        );
      });
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();

      if (platform == TargetPlatform.iOS) {
        expect(find.byType(CupertinoDatePicker), findsOneWidget);
        expect(
          tester.widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker)).minimumDate,
          DateTime(2026, 12, 3),
        );
      } else {
        expect(find.byType(DatePickerDialog), findsOneWidget);
      }
      expect(find.text('Плановая дата возврата'), findsOneWidget);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(selection, DateTime(2026, 12, 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancel and confirm use $platform alert actions', (tester) async {
      bool? confirmed;
      await _mount(tester, platform, (context) async {
        confirmed = await confirmAction(
          context,
          'Подтвердить выдачу?',
          'Осмотр будет зафиксирован.',
        );
      });

      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      expect(
        find.byType(platform == TargetPlatform.iOS ? CupertinoAlertDialog : AlertDialog),
        findsOneWidget,
      );
      final title = tester.widget<Text>(find.text('Подтвердить выдачу?'));
      expect(title.textAlign, TextAlign.center);

      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(confirmed, isFalse);
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Подтвердить'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
    });
  }
}

Future<void> _mount(
  WidgetTester tester,
  TargetPlatform platform,
  Future<void> Function(BuildContext) open,
) async {
  tester.view.physicalSize = const Size(320, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme().copyWith(platform: platform),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('Открыть'),
          ),
        ),
      ),
    ),
  );
}
