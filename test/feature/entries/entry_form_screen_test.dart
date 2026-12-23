import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/feature/entries/entry_form_screen.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const me = AuthUser(uid: 'me');
const october = YearMonth(2026, 10);

Finder inForm(Finder finder) =>
    find.descendant(of: find.byType(EntryFormScreen), matching: finder);

/// [ledger]로 내역 탭을 열고 + 버튼으로 새 항목 입력 화면을 연다.
Future<void> openNewEntry(
  WidgetTester tester,
  Ledger ledger, {
  bool scrollToMember = true,
}) async {
  await pumpApp(
    tester,
    auth: FakeAuthRepository(signedIn: me),
    ledgers: FakeLedgerRepository([ledger]),
    settings: FakeSettingsRepository(
      paymentMethods: const [
        PaymentMethod(id: 'p-shared', name: '공용 신용카드', kind: PaymentKind.card),
      ],
    ),
  );
  await openTab(tester, HomeTab.entries);
  await tester.tap(find.byKey(const Key('add-entry')));
  await settleRoute(tester);
  if (!scrollToMember) return;
  // '누가' 칸이 화면 밖이면 아직 만들어지지 않았을 수 있어서 보일 때까지 내린다.
  final member = inForm(find.byKey(const Key('entry-member-owner')));
  if (member.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      member,
      200,
      scrollable: inForm(find.byType(Scrollable)).first,
    );
  }
  await tester.ensureVisible(member);
  await settle(tester);
}

/// '누가' 칸에서 [slot] 단추의 가로 위치.
double memberX(WidgetTester tester, MemberSlot slot) =>
    tester.getCenter(inForm(find.byKey(Key('entry-member-${slot.name}')))).dx;

void main() {
  group('지출 입력', () {
    final ledger = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      months: {october},
    );

    testWidgets('금액은 기기 숫자 키보드로 적고 뒤로 가면 키보드만 닫힌다', (tester) async {
      await openNewEntry(tester, ledger, scrollToMember: false);
      await tester.tap(find.byKey(const Key('entry-kind-extra')));
      await settle(tester);
      final amount = find.byKey(const Key('entry-amount'));
      await tester.tap(amount);
      await settle(tester);
      expect(
        tester.widget<TextField>(amount).keyboardType,
        TextInputType.number,
      );
      await tester.enterText(amount, '24600');
      showKeyboard(tester);
      await settle(tester);
      expect(tester.widget<TextField>(amount).controller?.text, '24,600');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(EntryFormScreen), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      tester.view.resetViewInsets();
      await settle(tester);
      expect(tester.widget<TextField>(amount).controller?.text, '24,600');
      expect(find.byKey(const Key('entry-memo')), findsNothing);
      await tapVisible(tester, const Key('entry-add-memo'));
      await settle(tester);
      expect(find.byKey(const Key('entry-memo')), findsOneWidget);
    });

    testWidgets('키보드가 올라와도 저장 버튼은 제자리에 있고, 작은 화면의 큰 글자에서도 적는 칸은 키보드 위에 보인다', (
      tester,
    ) async {
      await openNewEntry(tester, ledger, scrollToMember: false);
      await tester.tap(find.byKey(const Key('entry-kind-extra')));
      await settle(tester);
      tester.view.physicalSize =
          const Size(320, 568) * tester.view.devicePixelRatio;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await settle(tester);
      // 아이폰처럼 화면 아래 안전 영역이 있으면 키보드가 그 자리까지 덮는다.
      tester.view.viewPadding = FakeViewPadding(
        bottom: 34 * tester.view.devicePixelRatio,
      );
      tester.view.padding = tester.view.viewPadding;
      await settle(tester);
      final save = find.byKey(const Key('entry-save'));
      final before = tester.getRect(save);
      final title = find.byKey(const Key('entry-title'));
      await tapVisible(tester, const Key('entry-title'));
      showKeyboard(tester);
      tester.view.padding = FakeViewPadding.zero;
      await settle(tester);
      expect(tester.getRect(save), before);
      const keyboardTop = 568 - 300;
      expect(before.top, greaterThan(keyboardTop));
      expect(tester.getRect(title).bottom, lessThanOrEqualTo(keyboardTop));
      expect(title.hitTestable(), findsOneWidget);

      tester.view.resetViewInsets();
      tester.view.padding = tester.view.viewPadding;
      await settle(tester);
      expect(tester.getRect(save), before);
      expect(save.hitTestable(), findsOneWidget);
    });

    testWidgets('신용카드로 고정 지출을 지급해도 현금 유출로 안내하지 않는다', (tester) async {
      await openNewEntry(tester, ledger, scrollToMember: false);
      await tapVisible(tester, const Key('entry-method-p-shared'));
      await tapVisible(tester, const Key('entry-paid'));
      await settle(tester);
      expect(findSentence('현금 유출에 들어가요.'), findsNothing);
      expect(
        findSentence('신용카드 사용분에 포함돼요.\n대금 출금은 따로 기록해 주세요.'),
        findsOneWidget,
      );
    });
  });

  group("'누가' 칸", () {
    testWidgets('관리자로 보면 내 자리(관리자)가 앞이고 처음부터 골라져 있다', (tester) async {
      await openNewEntry(
        tester,
        Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          roles: const {'partner': MemberRole.editor},
          months: {october},
        ),
      );

      expect(
        memberX(tester, MemberSlot.owner),
        lessThan(memberX(tester, MemberSlot.partner)),
      );
      expect(
        tester.getSemantics(
          inForm(find.byKey(const Key('entry-member-owner'))),
        ),
        isSemantics(label: '하늘', isSelected: true, isButton: true),
      );
    });

    testWidgets('초대로 들어온 사람이면 내 자리(partner)가 앞이고 처음부터 골라져 있다', (tester) async {
      await openNewEntry(
        tester,
        Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'partner',
          roles: const {'me': MemberRole.editor},
          months: {october},
        ),
      );

      expect(
        memberX(tester, MemberSlot.partner),
        lessThan(memberX(tester, MemberSlot.owner)),
      );
      expect(
        tester.getSemantics(
          inForm(find.byKey(const Key('entry-member-partner'))),
        ),
        isSemantics(label: '바다', isSelected: true, isButton: true),
      );
    });

    testWidgets('관리자를 넘겨받아 partner 자리에 앉은 관리자도 내 자리가 앞이다', (tester) async {
      await openNewEntry(
        tester,
        Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          ownerSlot: MemberSlot.partner,
          months: {october},
        ),
      );

      expect(
        memberX(tester, MemberSlot.partner),
        lessThan(memberX(tester, MemberSlot.owner)),
      );
    });
  });
}
