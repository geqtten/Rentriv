import 'package:rentriv/src/core/ui/fade_indexed_stack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a quick second tap shows the latest tab after fading out', (tester) async {
    final activeTab = ValueNotifier(0);
    addTearDown(activeTab.dispose);
    await tester.pumpWidget(_Tabs(activeTab));

    activeTab.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Two'), findsNothing);

    activeTab.value = 2;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(find.text('Three'), findsOneWidget);
    expect(find.text('Two'), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('tabs switch immediately with reduce motion enabled', (tester) async {
    final activeTab = ValueNotifier(0);
    addTearDown(activeTab.dispose);
    await tester.pumpWidget(_Tabs(activeTab, reduceMotion: true));

    activeTab.value = 1;
    await tester.pump();
    expect(find.text('One'), findsNothing);
    expect(find.text('Two'), findsOneWidget);
  });
}

class _Tabs extends StatelessWidget {
  const _Tabs(this.index, {this.reduceMotion = false});

  final ValueNotifier<int> index;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: index,
          builder: (context, index, child) => FadeIndexedStack(
            index: index,
            children: const [Text('One'), Text('Two'), Text('Three')],
          ),
        ),
      ),
    ),
  );
}
