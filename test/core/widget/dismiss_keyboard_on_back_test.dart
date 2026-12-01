import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/widget/form_parts.dart';

/// 키보드가 올라온 상태를 흉내 낸다. 테스트에는 실제 키보드가 없어서 화면 아래 여백으로 알린다.
void showKeyboard(WidgetTester tester) {
  tester.view.viewInsets = FakeViewPadding(
    bottom: 300 * tester.view.devicePixelRatio,
  );
  addTearDown(tester.view.reset);
}

/// 입력 화면 하나를 띄운다. 뒤로 가면 닫히고 [closed]가 true가 된다.
Future<bool Function()> pumpForm(WidgetTester tester) async {
  var closed = false;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DismissKeyboardOnBack(
                      child: Scaffold(body: TextField(key: Key('field'))),
                    ),
                  ),
                )
                .then((_) => closed = true),
            child: const Text('열기'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('열기'));
  await tester.pumpAndSettle();
  return () => closed;
}

void main() {
  testWidgets('키보드가 올라와 있으면 뒤로가기로 화면이 닫히지 않는다', (tester) async {
    final closed = await pumpForm(tester);
    await tester.enterText(find.byKey(const Key('field')), '적던 내용');
    showKeyboard(tester);
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(closed(), isFalse);
    expect(find.text('적던 내용'), findsOneWidget);
  });

  testWidgets('키보드가 없으면 평소대로 뒤로가기로 화면이 닫힌다', (tester) async {
    final closed = await pumpForm(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(closed(), isTrue);
    expect(find.byKey(const Key('field')), findsNothing);
  });
}
