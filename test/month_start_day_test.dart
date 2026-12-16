import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/widget/form_parts.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/category.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/entries/entry_form_screen.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';

import '../testing/app.dart';
import '../testing/fakes.dart';

// 가계부 시작일(2026-12-15) 화면 흐름. testNow는 2026-10-15(목)이고 공휴일은 받지 못한 해다(토·일만 쉬는 날).
// 월급날 25일이면 10월 가계부는 9/25(금)~10/22(목)다. 10/25가 일요일이라 11월 가계부가 10/23(금)부터라서다.

const me = AuthUser(uid: 'me');
const october = YearMonth(2026, 10);

const calendarLedger = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  roles: {'partner-uid': MemberRole.editor},
);
const paydayLedger = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  monthStartDay: 25,
);
const asEditor = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'partner-uid',
  roles: {'me': MemberRole.editor},
);

// 테스트마다 새로 만든다(앞 테스트가 바꾼 설정이 남지 않게).
FakeSettingsRepository newSettings() => FakeSettingsRepository(
  categories: const [Category(id: 'c-living', name: '소비')],
  paymentMethods: const [
    PaymentMethod(id: 'p-account', name: '공동 통장', kind: PaymentKind.account),
  ],
);

Future<FakeLedgerRepository> pumpWith(
  WidgetTester tester,
  Ledger ledger, {
  FakeEntriesRepository? entries,
  FakeTemplatesRepository? templates,
}) async {
  final ledgers = FakeLedgerRepository([ledger]);
  await pumpApp(
    tester,
    auth: FakeAuthRepository(signedIn: me),
    ledgers: ledgers,
    settings: newSettings(),
    entries: entries ?? FakeEntriesRepository(),
    templates: templates,
  );
  return ledgers;
}

Finder inForm(Finder finder) =>
    find.descendant(of: find.byType(EntryFormScreen), matching: finder);

// 날짜 고르기 시트에서 그 날을 누를 수 있는지.
bool canPick(WidgetTester tester, String key) =>
    tester
        .widget<InkWell>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(InkWell),
          ),
        )
        .onTap !=
    null;

void main() {
  group('가계부 만들기의 가계부 시작일', () {
    testWidgets('고르지 않으면 달력대로 만들고 머리말에 기간을 적지 않는다', (tester) async {
      final ledgers = FakeLedgerRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);
      await openStartPath(tester, const Key('start-create'));
      // 처음에는 월급날 칸이 없다.
      expect(find.byKey(const Key('month-start-day')), findsNothing);

      await tapVisible(tester, const Key('create-ledger'));

      expect(ledgers.createdStartDays, [1]);
      expect(ledgers.created.single.firstMonth, october);
      expect(monthTitle(tester), '10월');
      expect(find.byKey(const Key('month-period')), findsNothing);
    });

    testWidgets('월급날 10일을 고르면 오늘(10/15)이 든 11월을 첫 달로 만들고 머리말에 기간을 적는다', (
      tester,
    ) async {
      final ledgers = FakeLedgerRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await saveNickname(tester);
      await openStartPath(tester, const Key('start-create'));

      await tapVisible(tester, const Key('month-start-payday'));
      // 고른 칩도 켜진 채라 흐리게 보이지 않는다. 다시 눌러도 월급날은 그대로다.
      expect(
        tester
            .widget<ChoicePill>(find.byKey(const Key('month-start-payday')))
            .onSelected,
        isNotNull,
      );
      await tapVisible(tester, const Key('month-start-payday'));
      // 처음 월급날은 25일이다. 25일이면 오늘은 아직 10월 가계부다.
      expect(find.text('매달 25일'), findsOneWidget);
      expect(find.text('2026년 10월'), findsOneWidget);
      await tapVisible(tester, const Key('month-start-day'));
      // 펼친 목록은 고른 값(25일) 근처만 그려서 10일이 나올 때까지 위로 올린다.
      await tester.scrollUntilVisible(
        find.text('매달 10일'),
        -100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('매달 10일'));
      await settle(tester);
      // 10/10이 토요일이라 11월 가계부는 10/9(금)부터고, 오늘은 11월 가계부다.
      expect(find.text('2026년 11월'), findsOneWidget);

      await tapVisible(tester, const Key('create-ledger'));

      expect(ledgers.createdStartDays, [10]);
      expect(ledgers.created.single.firstMonth, const YearMonth(2026, 11));
      expect(monthTitle(tester), '11월');
      // 12월 가계부의 첫날 11/10(화)의 전날까지다.
      expect(textOf(tester, const Key('month-period')), '10/9~11/9');
    });
  });

  group('설정의 가계부 시작일', () {
    testWidgets('관리자는 월급날부터로 바꾸고, 바꾼 값이 줄에 보인다', (tester) async {
      final ledgers = await pumpWith(tester, calendarLedger);
      await openTab(tester, HomeTab.settings);
      expect(findSentence('달력대로'), findsOneWidget);

      await tapVisible(tester, const Key('open-month-start'));
      expect(
        findSentence('이미 적은 날짜는 그대로예요. 이번 달·다음 달 고정 항목의 예정일은 새 기준으로 다시 정해요.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('month-start-payday')));
      await settle(tester);
      expect(
        tester
            .widget<ChoicePill>(find.byKey(const Key('month-start-payday')))
            .onSelected,
        isNotNull,
      );
      await tester.tap(find.byKey(const Key('month-start-save')));
      await settle(tester);

      expect(ledgers.monthStartDays.single.startDay, 25);
      expect(find.byKey(const Key('month-start-save')), findsNothing);
      expect(findSentence('월급날 25일부터'), findsOneWidget);
    });

    testWidgets('연결이 없으면 시트 안에 알리고 닫지 않는다', (tester) async {
      final ledgers = await pumpWith(tester, calendarLedger);
      ledgers.offline = true;
      await openTab(tester, HomeTab.settings);

      await tapVisible(tester, const Key('open-month-start'));
      await tester.tap(find.byKey(const Key('month-start-payday')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('month-start-save')));
      await settle(tester);

      expect(ledgers.monthStartDays, isEmpty);
      expect(find.byKey(const Key('month-start-failure')), findsOneWidget);
      expect(find.byKey(const Key('month-start-save')), findsOneWidget);
    });

    testWidgets('예정일 다시 정하기가 실패하면 시작일은 그대로라고 알리고, 다시 저장하면 예정일을 정한 뒤 시작일을 바꾼다', (
      tester,
    ) async {
      const november = YearMonth(2026, 11);
      const rent = ExpenseTemplate(
        id: 'rent',
        title: '관리비',
        amount: 150000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        memberId: 'owner',
        dueDay: 25,
      );
      final entries = FakeEntriesRepository({
        november: MonthLedger(
          plannedExpenses: [
            PlannedExpense(
              id: rent.id,
              categoryId: rent.categoryId!,
              memberId: rent.memberId,
              title: rent.title,
              paymentMethodId: rent.paymentMethodId!,
              dueOn: DateTime(2026, 11, 25),
            ),
          ],
        ),
      })..offlineRedateMonths.add(november);
      final ledgers = await pumpWith(
        tester,
        calendarLedger,
        entries: entries,
        templates: FakeTemplatesRepository(const [rent]),
      );
      await openTab(tester, HomeTab.settings);

      await tapVisible(tester, const Key('open-month-start'));
      await tester.tap(find.byKey(const Key('month-start-payday')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('month-start-save')));
      await settle(tester);

      expect(ledgers.monthStartDays, isEmpty);
      expect(
        findSentence(
          '고정 항목의 예정일을 다시 정하지 못해 가계부 시작일을 바꾸지 않았어요.\n'
          '연결된 뒤에 다시 저장해 주세요.',
        ),
        findsOneWidget,
      );
      expect(
        entries.monthOf(november).plannedExpenses.single.dueOn,
        DateTime(2026, 11, 25),
      );

      // 연결이 돌아온 뒤 고른 값 그대로 다시 저장한다.
      entries.offlineRedateMonths.clear();
      await tester.tap(find.byKey(const Key('month-start-save')));
      await settle(tester);

      expect(find.byKey(const Key('month-start-save')), findsNothing);
      expect(ledgers.monthStartDays.single.startDay, 25);
      // 11월 가계부(10/23~11/24)의 매달 25일은 기간 첫날 10/23이다.
      expect(
        entries.monthOf(november).plannedExpenses.single.dueOn,
        DateTime(2026, 10, 23),
      );
    });

    testWidgets('관리자가 아니면 지금 값만 보이고 누를 수 없다', (tester) async {
      await pumpWith(tester, asEditor);
      await openTab(tester, HomeTab.settings);

      expect(find.byKey(const Key('open-month-start')), findsNothing);
      await scrollTo(tester, const Key('month-start-view'));
      expect(findSentence('달력대로 · 관리자만 바꿀 수 있어요'), findsOneWidget);
    });
  });

  group('월급날 기준 가계부의 화면', () {
    testWidgets('머리말에 그달 기간을 적는다', (tester) async {
      await pumpWith(tester, paydayLedger);

      expect(monthTitle(tester), '10월');
      expect(textOf(tester, const Key('month-period')), '9/25~10/22');
    });

    testWidgets('기간은 달 이름 글자와 왼쪽을 맞추고, 오른쪽 단추는 달 이름 줄의 가운데에 둔다', (
      tester,
    ) async {
      await pumpWith(tester, paydayLedger);
      await openTab(tester, HomeTab.entries);

      final title = find.byKey(const Key('month-title')).hitTestable();
      final period = find.byKey(const Key('month-period')).hitTestable();
      expect(
        tester.getTopLeft(period).dx,
        moreOrLessEquals(tester.getTopLeft(title).dx, epsilon: 0.5),
      );
      expect(
        tester.getCenter(find.byKey(const Key('open-calendar'))).dy,
        moreOrLessEquals(
          tester
              .getCenter(find.byKey(const Key('open-months')).hitTestable())
              .dy,
          epsilon: 0.5,
        ),
      );
    });

    testWidgets('날짜는 그달 기간 안에서만 고르고, 기간이 전달에 걸치면 전달로 넘어간다', (tester) async {
      await pumpWith(tester, paydayLedger);
      await openTab(tester, HomeTab.entries);
      await tester.tap(find.byKey(const Key('add-entry')));
      await settleRoute(tester);
      await chooseEntryKind(tester, EntryKind.extra);
      final date = inForm(find.byKey(const Key('entry-date')));
      await tester.scrollUntilVisible(
        date,
        200,
        scrollable: inForm(find.byType(Scrollable)).first,
      );
      await tester.ensureVisible(date);
      await settle(tester);
      await tester.tap(date);
      await settle(tester);
      // 10월 화면에서 10/23(금)부터는 11월 가계부라 고를 수 없다.
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('date-pick-next')))
            .onPressed,
        isNull,
      );
      expect(canPick(tester, 'date-pick-2026-10-22'), isTrue);
      expect(canPick(tester, 'date-pick-2026-10-23'), isFalse);
      await tester.tap(find.byKey(const Key('date-pick-prev')));
      await settle(tester);
      expect(canPick(tester, 'date-pick-2026-09-24'), isFalse);
      await tester.tap(find.byKey(const Key('date-pick-2026-09-25')));
      await settle(tester);

      expect(inForm(find.text('2026년 9월 25일')), findsOneWidget);
    });

    testWidgets('날짜 시트를 연 동안 가계부 시작일이 바뀌면 고를 수 있는 날도 새 기간으로 바뀐다', (
      tester,
    ) async {
      final ledgers = await pumpWith(tester, paydayLedger);
      await openTab(tester, HomeTab.entries);
      await tester.tap(find.byKey(const Key('add-entry')));
      await settleRoute(tester);
      await chooseEntryKind(tester, EntryKind.extra);
      final date = inForm(find.byKey(const Key('entry-date')));
      await tester.scrollUntilVisible(
        date,
        200,
        scrollable: inForm(find.byType(Scrollable)).first,
      );
      await tester.ensureVisible(date);
      await settle(tester);
      await tester.tap(date);
      await settle(tester);
      expect(canPick(tester, 'date-pick-2026-10-22'), isTrue);

      // 다른 기기에서 시작일을 20일로 바꿨다. 10월 가계부는 10/19(월)에 끝난다.
      await ledgers.setMonthStartDay(ledgerId: 'l1', startDay: 20, uid: 'me');
      await settle(tester);

      expect(canPick(tester, 'date-pick-2026-10-19'), isTrue);
      expect(canPick(tester, 'date-pick-2026-10-20'), isFalse);
      expect(canPick(tester, 'date-pick-2026-10-22'), isFalse);
    });

    testWidgets('달력은 그달 기간의 날을 그리고, 첫날과 달이 바뀌는 날에 달을 적는다', (tester) async {
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          extraExpenses: [
            ExtraExpense(
              id: 'lunch',
              memberId: 'owner',
              title: '점심',
              paymentMethodId: 'p-account',
              amount: 9800,
              spentOn: DateTime(2026, 9, 28),
            ),
          ],
        ),
      });
      await pumpWith(tester, paydayLedger, entries: entries);
      await openTab(tester, HomeTab.entries);
      await tester.tap(find.byKey(const Key('open-calendar')));
      await settleRoute(tester);

      // 전달에 걸친 날은 'calendar-day-9-25'처럼 달을 넣은 키다.
      expect(find.byKey(const ValueKey('calendar-day-9-25')), findsOneWidget);
      // 첫날도 달을 적어 '25'를 10/25로 읽지 않게 한다.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('calendar-day-9-25')),
          matching: find.text('9/25'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('calendar-day-9-24')), findsNothing);
      expect(find.byKey(const ValueKey('calendar-day-22')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-day-23')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('calendar-day-1')),
          matching: find.text('10/1'),
        ),
        findsOneWidget,
      );
      // 전달 날짜의 항목도 그날 칸에 놓인다.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('calendar-day-9-28')),
          matching: find.text('-9,800'),
        ),
        findsOneWidget,
      );
    });
  });
}
