import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/entries/entry_form_screen.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const me = AuthUser(uid: 'me');
const october = YearMonth(2026, 10);

Finder inForm(Finder finder) =>
    find.descendant(of: find.byType(EntryFormScreen), matching: finder);

/// [ledger]로 내역 탭을 열고 + 버튼으로 새 항목 입력 화면을 연다.
Future<void> openNewEntry(WidgetTester tester, Ledger ledger) async {
  await pumpApp(
    tester,
    auth: FakeAuthRepository(signedIn: me),
    ledgers: FakeLedgerRepository([ledger]),
  );
  await openTab(tester, HomeTab.entries);
  await tester.tap(find.byKey(const Key('add-entry')));
  await settleRoute(tester);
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
