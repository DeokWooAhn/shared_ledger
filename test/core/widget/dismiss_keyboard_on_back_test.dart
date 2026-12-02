import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/widget/form_parts.dart';

import '../../../testing/app.dart';

/// 열어 둔 입력 화면: 입력란의 초점과, 화면이 닫혔는지 읽는 함수.
typedef OpenForm = ({FocusNode field, bool Function() closed});

/// 입력 화면 하나를 띄운다. 입력란에 초점이 있고 키보드는 아직 흉내 내지 않은 상태다.
Future<OpenForm> pumpForm(WidgetTester tester) async {
  var closed = false;
  final field = FocusNode();
  addTearDown(field.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => DismissKeyboardOnBack(
                      child: Scaffold(
                        body: TextField(
                          key: const Key('field'),
                          focusNode: field,
                        ),
                      ),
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
  field.requestFocus();
  await tester.pump();
  return (field: field, closed: () => closed);
}

/// Android 뒤로가기를 한 번 한다(버튼이나 스와이프 동작).
Future<void> pressBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('키보드가 올라와 있으면 뒤로가기로 초점만 풀고 화면과 적던 내용은 남는다', (tester) async {
    final form = await pumpForm(tester);
    await tester.enterText(find.byKey(const Key('field')), '적던 내용');
    showKeyboard(tester);
    await tester.pump();

    await pressBack(tester);

    expect(form.closed(), isFalse);
    expect(form.field.hasFocus, isFalse);
    expect(find.text('적던 내용'), findsOneWidget);
  });

  testWidgets('키보드가 내려간 뒤 한 번 더 뒤로 가면 화면이 닫힌다', (tester) async {
    final form = await pumpForm(tester);
    showKeyboard(tester);
    await tester.pump();
    await pressBack(tester);
    expect(form.closed(), isFalse);

    // 초점이 풀렸으니 실제 기기에서도 키보드가 내려간 상태다.
    tester.view.resetViewInsets();
    await tester.pump();
    await pressBack(tester);

    expect(form.closed(), isTrue);
  });

  testWidgets('키보드가 없으면 평소대로 뒤로가기로 화면이 닫힌다', (tester) async {
    final form = await pumpForm(tester);

    await pressBack(tester);

    expect(form.closed(), isTrue);
    expect(find.byKey(const Key('field')), findsNothing);
  });

  testWidgets('화면이 스스로 닫는 길은 키보드가 올라와 있어도 막지 않는다', (tester) async {
    final form = await pumpForm(tester);
    showKeyboard(tester);
    await tester.pump();

    // 가계부가 바뀌었을 때처럼 앱이 직접 닫는 경우다.
    Navigator.of(tester.element(find.byKey(const Key('field')))).pop();
    await tester.pumpAndSettle();

    expect(form.closed(), isTrue);
  });
}
