import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/theme/app_theme.dart';
import 'package:shared_ledger/core/widget/keep_all.dart';
import 'package:shared_ledger/domain/model/invite.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/installment.dart';
import 'package:shared_ledger/feature/entries/entry_form_screen.dart';
import 'package:shared_ledger/feature/ledger/ledger_start_screen.dart';

void main() {
  final messages = [
    for (final p in InviteCodeProblem.values) inviteCodeProblemMessage(p),
    for (final p in EntryProblem.values) entryProblemMessage(p),
    for (final p in InstallmentProblem.values) installmentProblemMessage(p),
  ];

  for (final message in messages) {
    testWidgets('입력란 오류는 좁은 화면·큰 글자에서도 잘리지 않는다: $message', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 900),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  decoration: InputDecoration(errorText: keepAll(message)),
                ),
              ),
            ),
          ),
        ),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(keepAll(message)),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
    });
  }
}
