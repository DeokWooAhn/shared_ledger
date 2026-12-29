import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/category.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/core/widget/keep_all.dart';
import 'package:shared_ledger/feature/entries/entries_screen.dart';
import 'package:shared_ledger/feature/entries/entry_form_screen.dart';
import 'package:shared_ledger/feature/entries/entry_tabs.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';

const me = AuthUser(uid: 'me');
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const october = YearMonth(2026, 10);

final settings = FakeSettingsRepository(
  categories: const [
    Category(id: 'c-principal', name: '대출원금', countsAsSaving: true),
    Category(id: 'c-living', name: '소비'),
  ],
  paymentMethods: const [
    PaymentMethod(id: 'p-account', name: '공동 통장', kind: PaymentKind.account),
    PaymentMethod(id: 'p-auto', name: '자동이체', kind: PaymentKind.autoTransfer),
    PaymentMethod(id: 'p-shared', name: '공용 카드', kind: PaymentKind.card),
  ],
);

// 디자인(design/app/04)의 일부와 같은 가상의 10월 고정 지출.
final plannedMonth = MonthLedger(
  plannedExpenses: [
    PlannedExpense(
      id: 'principal',
      categoryId: 'c-principal',
      memberId: 'owner',
      title: '주택담보대출 원금',
      paymentMethodId: 'p-auto',
      amount: 800000,
      paidOn: DateTime(2026, 10, 25),
    ),
    const PlannedExpense(
      id: 'rent',
      categoryId: 'c-living',
      memberId: 'partner',
      title: '관리비',
      paymentMethodId: 'p-account',
    ),
    PlannedExpense(
      id: 'phone',
      categoryId: 'c-living',
      memberId: 'partner',
      title: '통신비',
      paymentMethodId: 'p-shared',
      amount: 98000,
      paidOn: DateTime(2026, 10, 21),
    ),
  ],
);

Future<void> pumpEntries(
  WidgetTester tester, {
  FakeEntriesRepository? entries,
  FakeTemplatesRepository? templates,
  FakeHolidaysRepository? holidays,
  Ledger ledger = mine,
  Size size = phoneSize,
}) async {
  await pumpApp(
    tester,
    auth: FakeAuthRepository(signedIn: me),
    ledgers: FakeLedgerRepository([ledger]),
    settings: settings,
    entries: entries ?? FakeEntriesRepository(),
    templates: templates,
    holidays: holidays,
    size: size,
  );
  await openTab(tester, HomeTab.entries);
}

// 내역 탭 아래에 입력 화면이 겹쳐 있을 때 입력 화면 안의 것만 찾는다.
Finder inForm(Finder finder) =>
    find.descendant(of: find.byType(EntryFormScreen), matching: finder);

Finder inList(Finder finder) =>
    find.descendant(of: find.byType(EntriesScreen), matching: finder);

// 아직 만들어지지 않았으면 나올 때까지 끌어 내리고, 다 보이게 옮긴다.
// 끌고 난 뒤의 관성 스크롤 중에는 목록이 누름을 받지 않아서 멈출 때까지 그린다.
Future<void> showInForm(WidgetTester tester, Key key) async {
  final finder = inForm(find.byKey(key));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: inForm(find.byType(Scrollable)).first,
    );
  }
  await tester.ensureVisible(finder);
  await settle(tester);
}

Future<void> tapInForm(WidgetTester tester, Key key) async {
  await showInForm(tester, key);
  await tester.tap(inForm(find.byKey(key)));
  await settle(tester);
}

// 글자를 넣으면 그 칸이 커서를 보이게 스크롤한다. 끝날 때까지 그려야 다음 칸으로 옮긴 스크롤이 되돌려지지 않는다.
Future<void> enterInForm(WidgetTester tester, Key key, String text) async {
  await showInForm(tester, key);
  await tester.enterText(inForm(find.byKey(key)), text);
  await settle(tester);
}

// + 버튼으로 입력 화면을 연다. [kind]를 주면 종류 칸에서 그 종류로 바꾼다(+ 버튼은 칸의 첫 번째 종류로 연다).
Future<void> openAddForm(WidgetTester tester, [EntryKind? kind]) async {
  await tester.tap(find.byKey(const Key('add-entry')));
  await settleRoute(tester);
  if (kind != null) await chooseEntryKind(tester, kind);
}

Future<void> closeForm(WidgetTester tester) async {
  final close = find.byKey(const Key('entry-close'));
  await tester.tap(close);
  await settleRoute(tester);
}

String? textIn(WidgetTester tester, Key key) =>
    tester.widget<Text>(inList(find.byKey(key))).data;

/// 목록에서 [id] 항목 줄에 보이는 금액.
String? amountOf(WidgetTester tester, String id) => tester
    .widget<Text>(
      inList(
        find.byWidgetPredicate(
          (w) => w is Text && w.semanticsIdentifier == 'entry-amount-$id',
        ),
      ),
    )
    .data;

void main() {
  group('항목 목록', () {
    testWidgets('고정 지출은 분류마다 묶고 건수·지급 전 건수·합계를 보여주고, 미정은 합계에서만 0원으로 센다', (
      tester,
    ) async {
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository({october: plannedMonth}),
      );

      expect(textIn(tester, const Key('entries-count')), '3건');
      expect(textIn(tester, const Key('entries-total')), '898,000원');
      expect(find.text('지급 전 1건'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('group-planned-c-principal')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('group-planned-c-living')),
        findsOneWidget,
      );
      expect(amountOf(tester, 'rent'), '금액 미정');
      expect(find.text('자동이체 · 10/25 지급'), findsOneWidget);
      // 카드로 낸 고정 지출은 '결제'라고 적는다.
      expect(find.text('공용 카드 · 10/21 결제'), findsOneWidget);
    });

    testWidgets('고정 지출을 접어도 그 구역 합계와 상태 건수, 일상 지출은 남는다', (tester) async {
      final month = MonthLedger(
        plannedExpenses: plannedMonth.plannedExpenses,
        extraExpenses: const [
          ExtraExpense(
            id: 'x1',
            memberId: 'owner',
            paymentMethodId: 'p-account',
            title: '식사',
            amount: 9000,
          ),
        ],
      );
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository({october: month}),
      );

      final toggle = inList(find.byKey(const Key('toggle-planned')));
      await tester.tap(toggle);
      await settle(tester);
      expect(inList(find.text('관리비')), findsNothing);
      expect(inList(find.text('식사')), findsOneWidget);
      expect(textIn(tester, const Key('section-total-planned')), '898,000원');
      expect(inList(find.text('지급 전 1건')), findsOneWidget);
      expect(inList(find.text('금액 미정 1건')), findsOneWidget);
      await tester.tap(toggle);
      await settle(tester);
      expect(inList(find.text('관리비')), findsOneWidget);
    });

    testWidgets('자동 완료 뒤 다시 지급 전으로 바꾼 항목은 이력과 현재 상태를 구분한다', (tester) async {
      final month = MonthLedger(
        plannedExpenses: [
          PlannedExpense(
            id: 'zero',
            memberId: 'owner',
            categoryId: 'c-living',
            paymentMethodId: 'p-account',
            title: '요금 면제',
            amount: 0,
            dueOn: DateTime(2026, 10, 11),
            autoSettled: true,
          ),
        ],
      );
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository({october: month}),
      );

      final row = find.byKey(const ValueKey('entry-zero'));
      expect(amountOf(tester, 'zero'), '0원');
      expect(
        find.descendant(of: row, matching: find.text('지급 전')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('자동 완료 이력')),
        findsOneWidget,
      );
    });

    testWidgets('종류를 바꾸면 그 종류의 목록을 보여주고, 없으면 안내한다', (tester) async {
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository({october: plannedMonth}),
      );

      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);

      expect(find.byKey(const Key('entries-empty')), findsOneWidget);
      expect(findSentence('이 달에 적은 수입이 없어요.'), findsOneWidget);
      // 무엇을 눌러 적으라는 안내는 두지 않는다(2026-12-09).
      expect(findSentence('+ 버튼으로 적을 수 있어요.'), findsNothing);
    });

    testWidgets('항목을 불러오지 못하면 안내한다', (tester) async {
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository()..failNextWatch = true,
      );

      expect(find.byKey(const Key('entries-failed')), findsOneWidget);
    });

    testWidgets('보기 전용은 긴 제목과 메모를 모두 읽고 추가나 수정은 할 수 없다', (tester) async {
      const title = '아파트 관리비와 이전 달 공용 전기료 정산';
      const memo = '공용 전기료는 지난달 안내문을 참고해 주세요. 금액을 확인하면 업데이트할 예정이에요.';
      const month = MonthLedger(
        plannedExpenses: [
          PlannedExpense(
            id: 'rent',
            memberId: 'owner',
            title: title,
            memo: memo,
            categoryId: 'c-living',
            paymentMethodId: 'p-account',
          ),
        ],
      );
      final entries = FakeEntriesRepository({october: month});
      await pumpEntries(
        tester,
        entries: entries,
        ledger: const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'partner-uid',
          roles: {'me': MemberRole.viewer},
        ),
      );

      expect(find.byKey(const Key('add-entry')), findsNothing);
      await tester.tap(inList(find.text(title)));
      await settleRoute(tester);
      expect(find.byType(EntryFormScreen), findsNothing);
      expect(find.byKey(const Key('entry-detail')), findsOneWidget);
      expect(textOf(tester, const Key('entry-detail-title')), title);
      expect(textOf(tester, const Key('entry-detail-memo')), memo);
      expect(find.byKey(const Key('entry-save')), findsNothing);
      expect(find.byKey(const Key('entry-trash')), findsNothing);
      entries.put(october, const MonthLedger());
      await settle(tester);
      expect(find.byKey(const Key('entry-detail-memo')), findsNothing);
    });

    testWidgets('+ 버튼은 내역 탭에서만 보인다', (tester) async {
      await pumpEntries(tester);

      expect(find.byKey(const Key('add-entry')), findsOneWidget);
      for (final tab in [HomeTab.home, HomeTab.stats, HomeTab.settings]) {
        await openTab(tester, tab);
        expect(find.byKey(const Key('add-entry')), findsNothing);
      }
    });
  });

  group('항목 입력', () {
    testWidgets('+ 버튼으로 일상 지출을 적으면 내역 탭과 홈 탭에 보인다', (tester) async {
      final entries = FakeEntriesRepository();
      await pumpEntries(tester, entries: entries);
      await tester.tap(inList(find.byKey(const Key('entry-tab-expense'))));
      await settle(tester);

      await openAddForm(tester, EntryKind.extra);
      expect(find.text('지출 추가'), findsOneWidget);
      expect(find.text('쓴 날'), findsOneWidget);
      await enterInForm(tester, const Key('entry-amount'), '186000');
      expect(find.text('186,000'), findsOneWidget);
      await enterInForm(tester, const Key('entry-title'), '마트 장보기');
      await tapInForm(tester, const Key('entry-member-partner'));
      await tapInForm(tester, const Key('entry-method-p-account'));
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(find.byType(EntryFormScreen), findsNothing);
      expect(entries.added.single.month, october);
      expect(textIn(tester, const Key('entries-count')), '1건');
      expect(find.text('마트 장보기'), findsOneWidget);
      expect(find.text('공동 통장 · 10/15'), findsOneWidget);

      await openTab(tester, HomeTab.home);
      expect(textOf(tester, const Key('spending')), '186,000원');
      expect(textOf(tester, const Key('cash-out')), '186,000원');
    });

    testWidgets('서버가 새 항목을 받지 않으면 목록에서 빠지고 알린다', (tester) async {
      final entries = FakeEntriesRepository()..rejectNextAdd = true;
      await pumpEntries(tester, entries: entries);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);

      await openAddForm(tester, EntryKind.income);
      await enterInForm(tester, const Key('entry-amount'), '3000000');
      await enterInForm(tester, const Key('entry-title'), '월급');
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(find.byType(EntryFormScreen), findsNothing);
      expect(find.byKey(const Key('entries-empty')), findsOneWidget);
      expect(find.byKey(const Key('entry-rejected')), findsOneWidget);
      expect(
        findSentence(
          '서버가 받지 않아 목록에서 빠졌어요.\n월급 · 3,000,000원\n쓰기 권한이 있는지 확인해 주세요.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('연결이 없을 때 더한 항목은 전송 대기로 보이고, 연결되어 서버가 받으면 표시가 사라진다', (
      tester,
    ) async {
      final entries = FakeEntriesRepository()..offline = true;
      await pumpEntries(tester, entries: entries);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);

      await openAddForm(tester, EntryKind.income);
      await enterInForm(tester, const Key('entry-amount'), '50000');
      await enterInForm(tester, const Key('entry-title'), '용돈');
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      // 입력 화면은 기기에 받아 두면 닫히고, 목록이 아직 서버에 올라가지 않았다고 알린다.
      expect(find.byType(EntryFormScreen), findsNothing);
      expect(find.text('용돈'), findsOneWidget);
      expect(find.byKey(const ValueKey('unsent-entry-1')), findsOneWidget);
      expect(find.text('전송 대기'), findsOneWidget);

      entries.reconnect();
      await settle(tester);

      expect(find.text('용돈'), findsOneWidget);
      expect(find.byKey(const ValueKey('unsent-entry-1')), findsNothing);
    });

    test('거부 알림은 제목이 없으면 종류를, 금액이 없으면 이름만 보여준다', () {
      const october = YearMonth(2026, 10);
      expect(
        rejectedEntryMessage((
          id: 'b1',
          month: october,
          kind: EntryKind.cardBill,
          title: '',
          amount: 300000,
        )),
        '서버가 받지 않아 목록에서 빠졌어요.\n신용카드 대금 · 300,000원\n쓰기 권한이 있는지 확인해 주세요.',
      );
      expect(
        rejectedEntryMessage((
          id: 'p1',
          month: october,
          kind: EntryKind.planned,
          title: '관리비',
          amount: null,
        )),
        '서버가 받지 않아 목록에서 빠졌어요.\n관리비\n쓰기 권한이 있는지 확인해 주세요.',
      );
    });

    testWidgets('+ 버튼은 홈에서 옮긴 달에 일상 지출로 넣는다', (tester) async {
      final entries = FakeEntriesRepository();
      // 11월은 항목이 있는 달이라 머리말로 갈 수 있다.
      await pumpEntries(
        tester,
        entries: entries,
        ledger: Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          months: {const YearMonth(2026, 11)},
        ),
      );
      await openTab(tester, HomeTab.home);
      await swipeMonth(tester);
      await openTab(tester, HomeTab.entries);

      await openAddForm(tester, EntryKind.extra);
      expect(find.text('쓴 날'), findsOneWidget);
      // 이번 달이 아니면 날짜는 비워 둔다.
      expect(find.text('날짜를 고를 수 있어요 (선택)'), findsOneWidget);
      await enterInForm(tester, const Key('entry-amount'), '5000');
      await enterInForm(tester, const Key('entry-title'), '간식');
      await tapInForm(tester, const Key('entry-method-p-shared'));
      expect(findSentence('신용카드로 낸 돈은 다음 달 신용카드 대금으로 빠져나가요.'), findsOneWidget);
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(entries.added.single.month, const YearMonth(2026, 11));
      expect(entries.added.single.draft.kind, EntryKind.extra);
      expect(entries.added.single.draft.date, isNull);
    });

    testWidgets('빈 칸으로 저장하면 칸마다 안내하고 화면에 남는다', (tester) async {
      final entries = FakeEntriesRepository();
      await pumpEntries(tester, entries: entries);

      await openAddForm(tester);
      await chooseEntryKind(tester, EntryKind.planned);
      await tapInForm(tester, const Key('entry-save'));
      await showInForm(tester, const Key('entry-title'));

      expect(entries.added, isEmpty);
      expect(find.byType(EntryFormScreen), findsOneWidget);
      expect(findSentence('내용을 입력해 주세요.'), findsOneWidget);
      expect(findSentence('분류를 골라 주세요.'), findsOneWidget);
      expect(findSentence('결제수단을 골라 주세요.'), findsOneWidget);
      expect(findSentence('매달 예정일을 골라 주세요.'), findsOneWidget);
      // 고정 지출의 빈 금액은 오류가 아니라 미정으로 저장된다고 알린다.
      expect(findSentence('금액을 입력해 주세요.'), findsNothing);
      await showInForm(tester, const Key('entry-amount'));
      expect(findSentence('비워 두면 금액 미정으로 저장돼요.'), findsOneWidget);

      await enterInForm(tester, const Key('entry-title'), '관리비');
      await settle(tester);
      expect(findSentence('내용을 입력해 주세요.'), findsNothing);
    });

    testWidgets('종류를 고정 지출로 바꿔 매달 예정일과 함께 더하면 반복 설정과 그달 항목이 생긴다', (
      tester,
    ) async {
      final templates = FakeTemplatesRepository();
      await pumpEntries(tester, templates: templates);

      await openAddForm(tester);
      // + 버튼은 지출 칸에서 첫 번째 종류인 고정 지출로 연다.
      expect(inForm(find.text('고정 지출')), findsOneWidget);
      expect(find.text('지급한 날'), findsNothing);
      await enterInForm(tester, const Key('entry-title'), '관리비');
      await tapInForm(tester, const Key('entry-category-c-living'));
      await tapInForm(tester, const Key('entry-method-p-account'));
      await tapInForm(tester, const Key('entry-due-day'));
      await tester.tap(find.byKey(const Key('due-day-31')));
      await settle(tester);
      expect(inForm(find.text('매월 말일')), findsOneWidget);
      // '쉬는 날이면'이 어떤 날인지 칩 아래에 적는다.
      expect(findSentence('예정일이 토요일·일요일·공휴일일 때 옮길 날이에요.'), findsOneWidget);
      await tapInForm(tester, const Key('entry-paid'));
      expect(find.text('2026년 10월 15일'), findsOneWidget);
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      final added = templates.added.single;
      expect(added.draft.dueDay, lastDueDay);
      expect(added.entry.amount, isNull);
      expect(added.entry.date, DateTime(2026, 10, 15));
      // 10/31은 토요일이라 쉬는 날이면(처음 값 '그 전 영업일') 금요일로 당긴다.
      expect(added.entry.dueOn, DateTime(2026, 10, 30));
      expect(find.text('공동 통장 · 10/15 지급'), findsOneWidget);
    });

    testWidgets('연결이 없어 예정일을 정할 공휴일을 못 읽으면 연결 안내를 띄우고 더하지 않는다', (tester) async {
      final templates = FakeTemplatesRepository();
      await pumpEntries(
        tester,
        templates: templates,
        holidays: FakeHolidaysRepository()..offline = true,
      );

      await openAddForm(tester);
      await enterInForm(tester, const Key('entry-title'), '관리비');
      await tapInForm(tester, const Key('entry-category-c-living'));
      await tapInForm(tester, const Key('entry-method-p-account'));
      await tapInForm(tester, const Key('entry-due-day'));
      await tester.tap(find.byKey(const Key('due-day-25')));
      await settle(tester);
      await tapInForm(tester, const Key('entry-save'));

      expect(
        findSentence(
          '인터넷에 연결된 뒤에 다시 시도해 주세요.\n고정 지출·고정 수입과 고치기·휴지통은 연결돼 있을 때만 돼요.',
        ),
        findsOneWidget,
      );
      expect(find.byType(EntryFormScreen), findsOneWidget);
      expect(templates.added, isEmpty);
    });

    testWidgets('새 지출은 두 종류를 바로 고르고 수입은 시트에서 고른다', (tester) async {
      await pumpEntries(tester);

      await openAddForm(tester);
      expect(find.text('어떤 지출인가요?'), findsNothing);
      expect(find.byKey(const Key('entry-kind-planned')), findsOneWidget);
      expect(find.byKey(const Key('entry-kind-extra')), findsOneWidget);
      expect(find.byKey(const Key('entry-kind-fixedIncome')), findsNothing);
      expect(find.byKey(const Key('entry-kind-income')), findsNothing);
      expect(find.byKey(const Key('entry-kind-cardBill')), findsNothing);
      await tester.tap(find.byKey(const Key('entry-kind-extra')));
      await settle(tester);
      await closeForm(tester);

      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);
      await openAddForm(tester);
      await tester.tap(find.byKey(const Key('entry-kind')));
      await settle(tester);
      expect(find.text('어떤 수입인가요?'), findsOneWidget);
      expect(find.byKey(const Key('entry-kind-fixedIncome')), findsOneWidget);
      expect(find.byKey(const Key('entry-kind-income')), findsOneWidget);
      expect(find.byKey(const Key('entry-kind-planned')), findsNothing);
      expect(find.byKey(const Key('entry-kind-extra')), findsNothing);
      expect(find.byKey(const Key('entry-kind-cardBill')), findsNothing);
    });

    testWidgets('신용카드 대금은 고를 종류가 하나뿐이라 종류 칸을 누를 수 없다', (tester) async {
      await pumpEntries(tester);
      await tester.tap(inList(find.byKey(const Key('entry-tab-cardBill'))));
      await settle(tester);
      await openAddForm(tester);

      expect(
        tester
            .widget<InkWell>(inForm(find.byKey(const Key('entry-kind'))))
            .onTap,
        isNull,
      );
    });

    testWidgets('작은 화면에서도 매달 예정일 시트가 넘치지 않고 말일까지 고를 수 있다', (tester) async {
      await pumpEntries(tester, size: const Size(360, 640));
      await openAddForm(tester);
      await chooseEntryKind(tester, EntryKind.planned);
      await showInForm(tester, const Key('entry-due-day'));
      expect(inForm(find.text('매달 나가는 날을 골라 주세요')), findsOneWidget);

      await tapInForm(tester, const Key('entry-due-day'));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('due-day-31')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('due-day-31')));
      await settle(tester);

      expect(inForm(find.text('매월 말일')), findsOneWidget);
    });

    testWidgets('날짜 칸을 누르면 날짜 고르기 시트가 뜨고, 고른 날이 칸에 들어간다', (tester) async {
      await pumpEntries(tester);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);
      await openAddForm(tester, EntryKind.income);

      await tapInForm(tester, const Key('entry-date'));
      expect(find.text('받은 날'), findsWidgets);
      expect(find.byKey(const Key('date-pick-month')), findsOneWidget);
      await tester.tap(find.byKey(const Key('date-pick-2026-10-03')));
      await settle(tester);

      expect(find.byKey(const Key('date-pick-month')), findsNothing);

      expect(find.text('2026년 10월 3일'), findsOneWidget);
      await tapInForm(tester, const Key('entry-date-clear'));
      expect(find.text('날짜를 고를 수 있어요 (선택)'), findsOneWidget);
    });

    testWidgets('+ 버튼은 칸의 첫 번째 종류로 열고, 제목은 칸 이름 추가다', (tester) async {
      await pumpEntries(tester);
      for (final (tab, title, kind) in [
        (EntryTab.income, '수입 추가', '고정 수입'),
        (EntryTab.expense, '지출 추가', '고정 지출'),
        (EntryTab.cardBill, '신용카드 대금 추가', '신용카드 대금'),
      ]) {
        await tester.tap(inList(find.byKey(EntryTabs.keyOf(tab))));
        await settle(tester);
        await openAddForm(tester);
        expect(inForm(find.text(title)), findsOneWidget);
        expect(inForm(find.text(kind)), findsOneWidget);
        await closeForm(tester);
      }
    });

    testWidgets('수입의 받은 날도 지출의 날짜처럼 그달 안에서만 고른다', (tester) async {
      await pumpEntries(tester);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);
      await openAddForm(tester, EntryKind.income);

      // 달력대로인 가계부라 10월 가계부의 기간은 10/1~10/31이다. 전달로 넘어갈 수 없다(2026-12-15).
      await tapInForm(tester, const Key('entry-date'));
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('date-pick-prev')))
            .onPressed,
        isNull,
      );
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      await closeForm(tester);

      await tester.tap(inList(find.byKey(const Key('entry-tab-expense'))));
      await settle(tester);
      await openAddForm(tester, EntryKind.extra);
      await tapInForm(tester, const Key('entry-date'));
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('date-pick-prev')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('고정 수입의 금액에서 다음 키를 누르면 내용 칸으로 가고, 내용에서 완료하면 키보드를 닫는다', (
      tester,
    ) async {
      await pumpEntries(tester);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);
      await openAddForm(tester);
      FocusNode titleFocus() => tester
          .widget<TextField>(inForm(find.byKey(const Key('entry-title'))))
          .focusNode!;

      await enterInForm(tester, const Key('entry-amount'), '5000');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await settle(tester);
      expect(titleFocus().hasFocus, isTrue);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(titleFocus().hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('고정 수입의 금액 칸은 키보드가 내려가 있어도 줄의 빈 곳을 누르면 키보드가 다시 뜬다', (
      tester,
    ) async {
      await pumpEntries(tester);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);
      await openAddForm(tester);
      final amount = inForm(find.byKey(const Key('entry-amount')));
      await tester.tap(amount);
      await settle(tester);
      expect(tester.testTextInput.isVisible, isTrue);

      // 사용자가 뒤로 키로 키보드만 내린 상태. 금액 칸의 초점은 남아 있다.
      tester.testTextInput.hide();
      final field = tester.getRect(amount);
      await tester.tapAt(Offset(field.right + 150, field.center.dy));
      await settle(tester);

      expect(tester.testTextInput.isVisible, isTrue);
    });

    testWidgets('고정 수입의 금액 줄 위에서 시작해 스크롤해도 키보드를 닫는다', (tester) async {
      await pumpEntries(tester);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);
      await openAddForm(tester);
      final amount = inForm(find.byKey(const Key('entry-amount')));
      await tester.tap(amount);
      await settle(tester);
      expect(tester.testTextInput.isVisible, isTrue);

      final field = tester.getRect(amount);
      await tester.dragFrom(
        Offset(field.right + 150, field.center.dy),
        const Offset(0, -200),
      );
      await settle(tester);

      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('입력 중에 아래 칸을 고르면 키보드를 닫고 화면은 그 자리에 둔다', (tester) async {
      await pumpEntries(tester);
      await openAddForm(tester, EntryKind.extra);
      await enterInForm(tester, const Key('entry-title'), '점심');
      final scrollable = tester.state<ScrollableState>(
        inForm(find.byType(Scrollable)).first,
      );

      await showInForm(tester, const Key('entry-method-p-account'));
      final offset = scrollable.position.pixels;
      await tester.tap(inForm(find.byKey(const Key('entry-method-p-account'))));
      await settle(tester);

      expect(tester.testTextInput.isVisible, isFalse);
      expect(scrollable.position.pixels, offset);
    });

    testWidgets('잘못 저장된 그달 밖의 날짜도 달력은 그달 안에서 연다', (tester) async {
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository({
          october: MonthLedger(
            extraExpenses: [
              ExtraExpense(
                id: 'x1',
                memberId: 'owner',
                title: '간식',
                paymentMethodId: 'p-account',
                amount: 5000,
                spentOn: DateTime(2026, 11, 2),
              ),
            ],
          ),
        }),
      );
      await tester.tap(inList(find.byKey(const Key('entry-tab-expense'))));
      await settle(tester);
      await tester.tap(find.text('간식'));
      await settleRoute(tester);

      final semantics = tester.ensureSemantics();
      await tapInForm(tester, const Key('entry-date'));

      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Text>(find.byKey(const Key('date-pick-month'))).data,
        '2026년 10월',
      );
      // 고를 수 있는 마지막 날(10월 31일)을 고른 날로 연다.
      expect(
        tester.getSemantics(find.byKey(const Key('date-pick-2026-10-31'))),
        isSemantics(isSelected: true),
      );
      semantics.dispose();
    });

    testWidgets('화면 읽기 도구는 금액·내용 칸을 이름표와 함께 읽는다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpEntries(tester);
      await openAddForm(tester);

      for (final (key, label) in [
        (const Key('entry-amount'), '금액'),
        (const Key('entry-title'), '내용'),
      ]) {
        await showInForm(tester, key);
        final node = tester.getSemantics(inForm(find.byKey(key)));
        expect(node.label, contains(label));
        expect(node.flagsCollection.isTextField, isTrue);
      }
      await showInForm(tester, const Key('entry-member-owner'));
      expect(
        tester.getSemantics(
          inForm(find.byKey(const Key('entry-member-owner'))),
        ),
        isSemantics(label: '하늘', isSelected: true, isButton: true),
      );
      semantics.dispose();
    });

    testWidgets('X를 누르면 저장하지 않고 닫힌다', (tester) async {
      final entries = FakeEntriesRepository();
      await pumpEntries(tester, entries: entries);
      await openAddForm(tester);
      await enterInForm(tester, const Key('entry-amount'), '1000');

      await closeForm(tester);

      expect(find.byType(EntryFormScreen), findsNothing);
      expect(entries.added, isEmpty);
    });
  });

  group('항목 고치기', () {
    testWidgets('항목을 눌러 금액을 채우고 저장하면 목록과 통계가 바뀐다', (tester) async {
      final entries = FakeEntriesRepository({october: plannedMonth});
      await pumpEntries(tester, entries: entries);

      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      expect(find.text('항목 고치기'), findsOneWidget);
      await enterInForm(tester, const Key('entry-amount'), '210000');
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(entries.updated.single.id, 'rent');
      expect(amountOf(tester, 'rent'), '210,000원');
      expect(textIn(tester, const Key('entries-total')), '1,108,000원');

      await openTab(tester, HomeTab.stats);
      // 통계의 지출은 저축(대출원금 800,000원)을 뺀다.
      expect(textOf(tester, const Key('stats-spending')), '308,000원');
    });

    testWidgets('고치기 화면을 연 사이 상대가 지급 완료를 저장해도, 메모만 고쳐 저장하면 지급 완료가 남는다', (
      tester,
    ) async {
      final entries = FakeEntriesRepository({october: plannedMonth});
      await pumpEntries(tester, entries: entries);
      await tester.tap(find.text('관리비'));
      await settleRoute(tester);

      // 상대 기기에서 금액을 채우고 지급 완료로 저장했다.
      entries.putFixed(
        october,
        'rent',
        EntryDraft(
          kind: EntryKind.planned,
          memberId: 'partner',
          title: '관리비',
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          amount: 210000,
          date: DateTime(2026, 10, 25),
        ),
      );
      await enterInForm(tester, const Key('entry-memo'), '난방비 포함');
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      final rent = entries
          .monthOf(october)
          .plannedExpenses
          .singleWhere((e) => e.id == 'rent');
      expect(rent.memo, '난방비 포함');
      expect(rent.paidOn, DateTime(2026, 10, 25));
      expect(rent.amount, 210000);
      expect(find.byKey(const Key('edit-conflict')), findsNothing);
    });

    testWidgets('연결이 없으면 고치지 못한다고 알리고 화면에 남는다', (tester) async {
      final entries = FakeEntriesRepository({october: plannedMonth})
        ..offline = true;
      await pumpEntries(tester, entries: entries);

      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      await tapInForm(tester, const Key('entry-save'));

      expect(
        findSentence(
          '인터넷에 연결된 뒤에 다시 시도해 주세요.\n고정 지출·고정 수입과 고치기·휴지통은 연결돼 있을 때만 돼요.',
        ),
        findsOneWidget,
      );
      expect(find.byType(EntryFormScreen), findsOneWidget);
      expect(entries.updated, isEmpty);
    });

    testWidgets('휴지통에 넣으면 목록에서 빠지고, 되돌리기로 다시 꺼낸다', (tester) async {
      final entries = FakeEntriesRepository({october: plannedMonth});
      await pumpEntries(tester, entries: entries);

      await tester.tap(find.text('통신비'));
      await settleRoute(tester);
      await tapInForm(tester, const Key('entry-trash'));
      await settleRoute(tester);

      expect(find.byType(EntryFormScreen), findsNothing);
      expect(find.text('통신비'), findsNothing);
      expect(findSentence('휴지통에 넣었어요.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('restore-entry')));
      await settle(tester);

      expect(entries.restored.single.id, 'phone');
      expect(find.text('통신비'), findsOneWidget);
    });
  });

  group('넓은 화면', () {
    testWidgets('옆 탭 막대 위의 + 버튼으로 열고, 입력 화면은 가운데 좁게 둔다', (tester) async {
      await pumpEntries(tester, size: tabletSize);

      expect(find.byType(NavigationRail), findsOneWidget);
      await openAddForm(tester);

      expect(find.byType(EntryFormScreen), findsOneWidget);
      await showInForm(tester, const Key('entry-save'));
      final save = tester.getRect(inForm(find.byKey(const Key('entry-save'))));
      expect(save.width, lessThanOrEqualTo(560 - 40));
      expect(save.center.dx, closeTo(tabletSize.width / 2, 1));
    });

    testWidgets('+ 버튼이 없는 탭에서도 옆 탭 막대의 탭 위치는 그대로다', (tester) async {
      await pumpEntries(tester, size: tabletSize);
      final before = tester.getRect(find.byKey(HomeTab.settings.key));

      await openTab(tester, HomeTab.settings);

      expect(find.byKey(const Key('add-entry')), findsNothing);
      expect(tester.getRect(find.byKey(HomeTab.settings.key)), before);
    });
  });

  group('반복 설정이 있는 고정 지출', () {
    const october = YearMonth(2026, 10);
    const rentTemplate = ExpenseTemplate(
      id: 'rent',
      title: '관리비',
      amount: 200000,
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      memberId: 'partner',
      dueDay: 25,
    );
    MonthLedger rentMonth() => MonthLedger(
      plannedExpenses:
          [rentTemplate.draftFor(october, holidays: const Holidays())]
              .map(
                (draft) => PlannedExpense(
                  id: rentTemplate.id,
                  categoryId: rentTemplate.categoryId!,
                  memberId: rentTemplate.memberId,
                  title: rentTemplate.title,
                  paymentMethodId: rentTemplate.paymentMethodId!,
                  amount: rentTemplate.amount,
                  dueOn: draft.dueOn,
                ),
              )
              .toList(),
    );

    testWidgets('고치면 금액은 그달만 바뀌고, 체크하면 다음 달부터도 그 금액이다', (tester) async {
      final templates = FakeTemplatesRepository(const [rentTemplate]);
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository({october: rentMonth()}),
        templates: templates,
      );

      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      expect(find.text('고정 지출 고치기'), findsOneWidget);
      expect(inForm(find.text('매월 25일')), findsOneWidget);
      expect(findSentence('체크하지 않으면 10월에만 바뀌어요.'), findsOneWidget);
      await enterInForm(tester, const Key('entry-amount'), '230000');
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(templates.updated.single.draft.amount, 200000);
      expect(templates.updated.single.entry.amount, 230000);
      expect(textIn(tester, const Key('entries-total')), '230,000원');

      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      await tapInForm(tester, const Key('entry-amount-for-later'));
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(templates.updated.last.draft.amount, 230000);
    });

    testWidgets('반복 설정이 그 뒤에 바뀐 달에서 메모만 고치면 반복 설정과 그달 예정일은 그대로다', (
      tester,
    ) async {
      // 다음 달에서 제목을 '관리비(난방)', 예정일을 10일로 바꿨다. 10월 항목은 옛 값이다.
      const retitled = ExpenseTemplate(
        id: 'rent',
        title: '관리비(난방)',
        amount: 200000,
        categoryId: 'c-living',
        paymentMethodId: 'p-account',
        memberId: 'partner',
        dueDay: 10,
      );
      final templates = FakeTemplatesRepository(const [retitled]);
      final entries = FakeEntriesRepository({october: rentMonth()});
      await pumpEntries(tester, entries: entries, templates: templates);

      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      await enterInForm(tester, const Key('entry-memo'), '난방비 포함');
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(templates.templates.single, retitled);
      final rent = entries.monthOf(october).plannedExpenses.single;
      expect(rent.memo, '난방비 포함');
      expect(rent.title, '관리비');
      // 저장돼 있던 예정일 그대로다(10월 25일이 일요일, 24일이 토요일이라 반복 설정으로 만들 때 23일이 됐다).
      expect(rent.dueOn, DateTime(2026, 10, 23));
    });

    // 상대 기기에서 그달 관리비를 [amount]·[paidOn]으로 저장했다.
    void partnerSaves(
      FakeEntriesRepository entries, {
      int amount = 200000,
      DateTime? paidOn,
    }) => entries.putFixed(
      october,
      rentTemplate.id,
      EntryDraft(
        kind: EntryKind.planned,
        memberId: rentTemplate.memberId,
        title: rentTemplate.title,
        categoryId: rentTemplate.categoryId,
        paymentMethodId: rentTemplate.paymentMethodId,
        amount: amount,
        date: paidOn,
        dueOn: DateTime(2026, 10, 25),
      ),
    );

    testWidgets(
      '고치기 화면을 연 사이 상대가 지급 완료를 저장해도, 제목만 고치면 지급 완료가 남고 반복 설정 제목만 바뀐다',
      (tester) async {
        final templates = FakeTemplatesRepository(const [rentTemplate]);
        final entries = FakeEntriesRepository({october: rentMonth()});
        await pumpEntries(tester, entries: entries, templates: templates);
        await tester.tap(find.text('관리비'));
        await settleRoute(tester);

        partnerSaves(entries, paidOn: DateTime(2026, 10, 25));
        await enterInForm(tester, const Key('entry-title'), '관리비(난방)');
        await tapInForm(tester, const Key('entry-save'));
        await settleRoute(tester);

        final rent = entries.monthOf(october).plannedExpenses.single;
        expect(rent.title, '관리비(난방)');
        expect(rent.paidOn, DateTime(2026, 10, 25));
        expect(templates.templates.single.title, '관리비(난방)');
      },
    );

    testWidgets('같은 칸을 상대와 다르게 바꾸면 저장하지 않고 두 값을 보여주며, 고른 값으로 저장한다', (
      tester,
    ) async {
      final templates = FakeTemplatesRepository(const [rentTemplate]);
      final entries = FakeEntriesRepository({october: rentMonth()});
      await pumpEntries(tester, entries: entries, templates: templates);
      await tester.tap(find.text('관리비'));
      await settleRoute(tester);

      partnerSaves(entries, amount: 210000, paidOn: DateTime(2026, 10, 25));
      await enterInForm(tester, const Key('entry-amount'), '230000');
      await enterInForm(tester, const Key('entry-memo'), '난방비 포함');
      await tapInForm(tester, const Key('entry-save'));
      await settle(tester);

      expect(find.byKey(const Key('edit-conflict')), findsOneWidget);
      expect(templates.updated, isEmpty);
      expect(find.byKey(const ValueKey('conflict-date')), findsNothing);
      expect(
        textOf(tester, const ValueKey('conflict-amount-theirs')),
        '상대 · 210,000원',
      );
      expect(
        textOf(tester, const ValueKey('conflict-amount-mine')),
        '나 · 230,000원',
      );

      // 취소하면 저장하지 않고 고치기 화면에 남는다.
      await tester.tap(find.byKey(const Key('conflict-cancel')));
      await settle(tester);
      expect(find.byType(EntryFormScreen), findsOneWidget);
      expect(entries.monthOf(october).plannedExpenses.single.amount, 210000);

      // 상대 값을 남기면 겹친 금액은 상대 값, 내 메모와 상대의 지급 완료는 그대로 합쳐진다.
      await tapInForm(tester, const Key('entry-save'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('conflict-theirs')));
      await settleRoute(tester);

      final rent = entries.monthOf(october).plannedExpenses.single;
      expect(rent.amount, 210000);
      expect(rent.memo, '난방비 포함');
      expect(rent.paidOn, DateTime(2026, 10, 25));
      expect(find.byType(EntryFormScreen), findsNothing);
    });

    testWidgets('함께 쓰는 사람이 있으면 겹침 창에서 상대를 닉네임으로 부른다', (tester) async {
      final entries = FakeEntriesRepository({october: rentMonth()});
      await pumpEntries(
        tester,
        ledger: const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          roles: {'partner': MemberRole.editor},
        ),
        entries: entries,
        templates: FakeTemplatesRepository(const [rentTemplate]),
      );
      await tester.tap(find.text('관리비'));
      await settleRoute(tester);

      partnerSaves(entries, amount: 210000);
      await enterInForm(tester, const Key('entry-amount'), '230000');
      await tapInForm(tester, const Key('entry-save'));
      await settle(tester);

      expect(findSentence('그사이 바다님이 같은 칸을 바꿨어요'), findsOneWidget);
      expect(
        textOf(tester, const ValueKey('conflict-amount-theirs')),
        '바다 · 210,000원',
      );
      expect(findSentence('바다님 값 유지'), findsOneWidget);
    });

    testWidgets('겹친 칸을 내 값으로 저장하면 내 금액이 들어간다', (tester) async {
      final templates = FakeTemplatesRepository(const [rentTemplate]);
      final entries = FakeEntriesRepository({october: rentMonth()});
      await pumpEntries(tester, entries: entries, templates: templates);
      await tester.tap(find.text('관리비'));
      await settleRoute(tester);

      partnerSaves(entries, amount: 210000);
      await enterInForm(tester, const Key('entry-amount'), '230000');
      await tapInForm(tester, const Key('entry-save'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('conflict-mine')));
      await settleRoute(tester);

      expect(entries.monthOf(october).plannedExpenses.single.amount, 230000);
    });

    testWidgets('상대와 다른 매달 예정일이 같은 그달 예정일로 앞당겨져도 겹침으로 묻고 두 매달 날짜를 보여준다', (
      tester,
    ) async {
      ExpenseTemplate rentOn(int dueDay) => ExpenseTemplate(
        id: rentTemplate.id,
        title: rentTemplate.title,
        amount: rentTemplate.amount,
        categoryId: rentTemplate.categoryId,
        paymentMethodId: rentTemplate.paymentMethodId,
        memberId: rentTemplate.memberId,
        dueDay: dueDay,
      );
      // 매달 27일(10월 27일은 화요일)인 관리비를 연다.
      final templates = FakeTemplatesRepository([rentOn(27)]);
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          plannedExpenses: [
            PlannedExpense(
              id: rentTemplate.id,
              categoryId: rentTemplate.categoryId!,
              memberId: rentTemplate.memberId,
              title: rentTemplate.title,
              paymentMethodId: rentTemplate.paymentMethodId!,
              amount: rentTemplate.amount,
              dueOn: DateTime(2026, 10, 27),
            ),
          ],
        ),
      });
      await pumpEntries(tester, entries: entries, templates: templates);
      await tester.tap(find.text('관리비'));
      await settleRoute(tester);

      // 그사이 상대가 매달 24일로 저장했다(그달 예정일 10월 24일).
      templates.put([rentOn(24)]);
      entries.putFixed(
        october,
        rentTemplate.id,
        rentOn(24).draftFor(october, holidays: const Holidays()),
      );
      await settle(tester);
      // 나는 매달 25일을 고른다. 10월 25일은 일요일이라 내 그달 예정일도 24일이다.
      await tapInForm(tester, const Key('entry-due-day'));
      await tester.ensureVisible(find.byKey(const Key('due-day-25')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('due-day-25')));
      await settle(tester);
      await tapInForm(tester, const Key('entry-save'));
      await settle(tester);

      expect(find.byKey(const Key('edit-conflict')), findsOneWidget);
      expect(templates.updated, isEmpty);
      expect(
        textOf(tester, const ValueKey('conflict-dueOn-theirs')),
        '상대 · 매달 24일',
      );
      expect(
        textOf(tester, const ValueKey('conflict-dueOn-mine')),
        '나 · 매달 25일',
      );
    });

    testWidgets('반복 중단을 취소하면 반복 설정과 항목이 그대로 남는다', (tester) async {
      final templates = FakeTemplatesRepository(const [rentTemplate]);
      final entries = FakeEntriesRepository({october: rentMonth()});
      await pumpEntries(tester, entries: entries, templates: templates);

      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      await tapInForm(tester, const Key('entry-stop'));
      expect(
        findSentence(
          '2026년 10월과 그 이후의 미완료 항목을 휴지통에 넣어요.\n이미 지급하거나 받은 내역은 남아요.\n앞으로는 매달 만들지 않아요.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('entry-stop-cancel')));
      await settle(tester);
      expect(templates.stopped, isEmpty);
      expect(templates.templates, [rentTemplate]);
      expect(entries.monthOf(october).plannedExpenses, hasLength(1));
      expect(find.byType(EntryFormScreen), findsOneWidget);
    });

    testWidgets('그만하기 확인 중 가계부가 바뀌면 확인창과 입력 화면을 닫고 반복을 유지한다', (tester) async {
      final ledgers = FakeLedgerRepository([mine]);
      final templates = FakeTemplatesRepository(const [rentTemplate]);
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
        settings: settings,
        entries: FakeEntriesRepository({october: rentMonth()}),
        templates: templates,
      );
      await openTab(tester, HomeTab.entries);
      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      await tapInForm(tester, const Key('entry-stop'));
      expect(find.byKey(const Key('entry-stop-confirm')), findsOneWidget);
      ledgers.replaceAll(const [
        Ledger(id: 'l2', name: '다른 가계부', ownerUid: 'me'),
      ]);
      await settleRoute(tester);
      expect(find.byKey(const Key('entry-stop-confirm')), findsNothing);
      expect(find.byType(EntryFormScreen), findsNothing);
      expect(templates.stopped, isEmpty);
      expect(templates.templates, [rentTemplate]);
    });

    testWidgets('그만한 뒤 가계부가 바뀌면 새 가계부에 반복 설정을 되살리지 않는다', (tester) async {
      final ledgers = FakeLedgerRepository([mine]);
      final templates = FakeTemplatesRepository(const [rentTemplate]);
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
        settings: settings,
        entries: FakeEntriesRepository({october: rentMonth()}),
        templates: templates,
      );
      await openTab(tester, HomeTab.entries);
      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      await tapInForm(tester, const Key('entry-stop'));
      await tester.tap(find.byKey(const Key('entry-stop-confirm')));
      await settleRoute(tester);
      expect(templates.templates, isEmpty);

      ledgers.replaceAll(const [
        Ledger(id: 'l2', name: '다른 가계부', ownerUid: 'me'),
      ]);
      await settleRoute(tester);
      await tester.tap(find.byKey(const Key('restore-entry')));
      await settle(tester);
      expect(templates.resumed, isEmpty);
      expect(templates.templates, isEmpty);
    });

    testWidgets('그만하면 목록에서 빠지고, 되돌리기로 반복 설정과 항목이 돌아온다', (tester) async {
      final templates = FakeTemplatesRepository(const [rentTemplate]);
      final entries = FakeEntriesRepository({october: rentMonth()});
      await pumpEntries(tester, entries: entries, templates: templates);

      await tester.tap(find.text('관리비'));
      await settleRoute(tester);
      expect(inForm(find.byKey(const Key('entry-trash'))), findsNothing);
      await tapInForm(tester, const Key('entry-stop'));
      expect(templates.stopped, isEmpty);
      await tester.tap(find.byKey(const Key('entry-stop-confirm')));
      await settleRoute(tester);

      expect(templates.templates, isEmpty);
      expect(find.text('관리비'), findsNothing);
      expect(
        findSentence('고정 지출을 그만했어요.\n미완료 항목 1건을 휴지통에 넣었어요.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('restore-entry')));
      await settle(tester);

      expect(templates.templates, [rentTemplate]);
      expect(templates.resumed.single.months, [october]);
      expect(find.text('관리비'), findsOneWidget);
    });
  });

  group('신용카드 할부', () {
    // 10월에 6개월 할부를 넣는다. 가계부에 10·11월이 있어 두 달에 회차가 바로 생긴다.
    final ledgerWithNovember = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      months: {october, const YearMonth(2026, 11)},
    );

    Future<void> openInstallmentForm(
      WidgetTester tester, {
      required FakeEntriesRepository entries,
      required FakeInstallmentsRepository installments,
      Ledger ledger = mine,
    }) async {
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([ledger]),
        settings: settings,
        entries: entries,
        installments: installments,
      );
      await openTab(tester, HomeTab.entries);
      await openAddForm(tester, EntryKind.extra);
      await enterInForm(tester, const Key('entry-amount'), '1200000');
      await enterInForm(tester, const Key('entry-title'), '냉장고');
      await tapInForm(tester, const Key('entry-method-p-shared'));
    }

    testWidgets('할부 칸은 결제수단이 신용카드일 때만 보인다', (tester) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await pumpApp(
        tester,
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([mine]),
        settings: settings,
        entries: entries,
        installments: installments,
      );
      await openTab(tester, HomeTab.entries);
      await openAddForm(tester, EntryKind.extra);

      expect(inForm(find.byKey(const Key('entry-installment'))), findsNothing);
      await tapInForm(tester, const Key('entry-method-p-account'));
      expect(inForm(find.byKey(const Key('entry-installment'))), findsNothing);
      await tapInForm(tester, const Key('entry-method-p-shared'));
      expect(
        inForm(find.byKey(const Key('entry-installment'))),
        findsOneWidget,
      );
    });

    testWidgets('할부를 켜면 회차별 금액을 미리 보여주고, 저장하면 이번 달과 뒤 달에 회차가 생긴다', (
      tester,
    ) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await openInstallmentForm(
        tester,
        entries: entries,
        installments: installments,
        ledger: ledgerWithNovember,
      );

      await tapInForm(tester, const Key('entry-installment'));
      await enterInForm(tester, const Key('entry-installment-months'), '6');
      expect(findSentence('1~6회차 200,000원'), findsOneWidget);
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      final draft = installments.added.single.draft;
      expect(draft.title, '냉장고');
      expect(draft.amount, 1200000);
      expect(draft.months, 6);
      expect(draft.startMonth, october);
      expect(draft.paymentMethodId, 'p-shared');
      expect(draft.fee, 0);
      // 보통 일상 지출은 더하지 않는다(할부가 회차 항목을 만든다).
      expect(entries.added, isEmpty);
      expect(entries.monthOf(october).extraExpenses.single.amount, 200000);
      expect(
        entries.monthOf(const YearMonth(2026, 11)).extraExpenses.single.title,
        '냉장고 (2/6)',
      );
    });

    testWidgets('부분 무이자는 수수료를 유이자 회차에만 나눠 붙인다', (tester) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await openInstallmentForm(
        tester,
        entries: entries,
        installments: installments,
      );

      await tapInForm(tester, const Key('entry-installment'));
      await enterInForm(tester, const Key('entry-installment-months'), '6');
      await enterInForm(tester, const Key('entry-installment-fee'), '30000');
      await enterInForm(
        tester,
        const Key('entry-installment-free-months'),
        '2',
      );
      expect(findSentence('1~2회차 200,000원 · 3~6회차 207,500원'), findsOneWidget);
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(installments.added.single.draft.fee, 30000);
      expect(installments.added.single.draft.freeMonths, 2);
      expect(entries.monthOf(october).extraExpenses.single.amount, 200000);
    });

    testWidgets('개월 수가 범위 밖이면 회차별 금액을 미리 계산하지 않는다', (tester) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await openInstallmentForm(
        tester,
        entries: entries,
        installments: installments,
      );
      await tapInForm(tester, const Key('entry-installment'));

      // 36개월을 넘는 수를 그대로 넘기면 그만큼 긴 목록을 만들어 화면이 멈춘다.
      await enterInForm(tester, const Key('entry-installment-months'), '99');
      expect(
        inForm(find.byKey(const Key('entry-installment-rounds'))),
        findsNothing,
      );
      // 입력란은 두 자리까지만 받아서 더 큰 수는 아예 들어가지 않는다.
      await enterInForm(
        tester,
        const Key('entry-installment-months'),
        '100000000',
      );
      expect(
        tester
            .widget<TextField>(
              inForm(find.byKey(const Key('entry-installment-months'))),
            )
            .controller
            ?.text
            .length,
        lessThanOrEqualTo(2),
      );

      await enterInForm(tester, const Key('entry-installment-months'), '6');
      expect(
        inForm(find.byKey(const Key('entry-installment-rounds'))),
        findsOneWidget,
      );
    });

    // 오류 문구가 어느 칸 아래에 붙었는지 본다. 한 칸에만 몰면 사용자가 엉뚱한 칸을 고친다.
    String? errorOfField(WidgetTester tester, Key key) =>
        tester.widget<TextField>(inForm(find.byKey(key))).decoration?.errorText;

    testWidgets('무이자 회차가 개월 수 이상이면 그 오류를 무이자 회차 칸 아래에 붙인다', (tester) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await openInstallmentForm(
        tester,
        entries: entries,
        installments: installments,
      );

      await tapInForm(tester, const Key('entry-installment'));
      await enterInForm(tester, const Key('entry-installment-months'), '6');
      await enterInForm(tester, const Key('entry-installment-fee'), '30000');
      await enterInForm(
        tester,
        const Key('entry-installment-free-months'),
        '6',
      );
      await tapInForm(tester, const Key('entry-save'));

      expect(
        errorOfField(tester, const Key('entry-installment-free-months')),
        keepAll('무이자 회차 수는 할부 개월 수보다 적어야 해요.'),
      );
      // 개월 수 칸은 멀쩡하므로 오류가 붙지 않는다.
      expect(
        errorOfField(tester, const Key('entry-installment-months')),
        isNull,
      );
      expect(installments.added, isEmpty);
    });

    testWidgets('할부 개월 수가 비면 저장하지 않고 칸 아래에 알린다', (tester) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await openInstallmentForm(
        tester,
        entries: entries,
        installments: installments,
      );

      await tapInForm(tester, const Key('entry-installment'));
      await tapInForm(tester, const Key('entry-save'));

      expect(
        errorOfField(tester, const Key('entry-installment-months')),
        keepAll('할부 개월 수를 2~36개월 사이로 적어 주세요.'),
      );
      expect(installments.added, isEmpty);
      expect(inForm(find.byKey(const Key('entry-save'))), findsOneWidget);
    });

    testWidgets('신용카드가 아닌 결제수단으로 바꾸면 할부가 꺼진다', (tester) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await openInstallmentForm(
        tester,
        entries: entries,
        installments: installments,
      );

      await tapInForm(tester, const Key('entry-installment'));
      expect(
        inForm(find.byKey(const Key('entry-installment-months'))),
        findsOneWidget,
      );
      await tapInForm(tester, const Key('entry-method-p-account'));

      expect(inForm(find.byKey(const Key('entry-installment'))), findsNothing);
    });

    testWidgets('할부 회차를 고치면 할부 그만하기가 보이고, 되돌리기로 되살아난다', (tester) async {
      final entries = FakeEntriesRepository();
      final installments = FakeInstallmentsRepository();
      await openInstallmentForm(
        tester,
        entries: entries,
        installments: installments,
        ledger: ledgerWithNovember,
      );
      await tapInForm(tester, const Key('entry-installment'));
      await enterInForm(tester, const Key('entry-installment-months'), '6');
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      await tester.tap(inList(find.text('냉장고 (1/6)')));
      await settleRoute(tester);
      expect(
        inForm(find.byKey(const Key('entry-installment-note'))),
        findsOneWidget,
      );
      expect(inForm(find.byKey(const Key('entry-trash'))), findsNothing);
      await tapInForm(tester, const Key('entry-stop-installment'));
      await settleRoute(tester);

      expect(installments.installments, isEmpty);
      expect(entries.monthOf(october).extraExpenses, isEmpty);
      expect(entries.monthOf(const YearMonth(2026, 11)).extraExpenses, isEmpty);
      expect(
        findSentence('할부를 그만했어요.\n이 달부터 남은 회차를 휴지통에 넣었어요.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('restore-entry')));
      await settle(tester);

      expect(installments.installments, hasLength(1));
      expect(entries.monthOf(october).extraExpenses, hasLength(1));
    });
  });

  group('고정 수입', () {
    const salaryTemplate = ExpenseTemplate(
      id: 'salary',
      kind: EntryKind.fixedIncome,
      title: '월급',
      amount: 3000000,
      memberId: 'owner',
      dueDay: 25,
    );
    MonthLedger salaryMonth() => MonthLedger(
      incomes: [
        Income(
          id: 'used',
          memberId: 'partner',
          title: '중고 거래',
          amount: 50000,
          receivedOn: DateTime(2026, 10, 12),
        ),
      ],
      fixedIncomes: [
        FixedIncome(
          id: salaryTemplate.id,
          memberId: salaryTemplate.memberId,
          title: salaryTemplate.title,
          amount: salaryTemplate.amount!,
          dueOn: salaryTemplate.dueOn(october, holidays: const Holidays()),
        ),
      ],
    );

    testWidgets('수입 칸은 고정 수입과 추가 수입을 구역으로 나누고 받기 전 건수를 단다', (tester) async {
      await pumpEntries(
        tester,
        entries: FakeEntriesRepository({october: salaryMonth()}),
        templates: FakeTemplatesRepository(const [salaryTemplate]),
      );

      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);

      expect(textIn(tester, const Key('entries-count')), '2건');
      expect(textIn(tester, const Key('entries-total')), '3,050,000원');
      expect(find.byKey(const ValueKey('section-fixedIncome')), findsOneWidget);
      expect(find.byKey(const ValueKey('section-income')), findsOneWidget);
      expect(find.byKey(const Key('entries-unreceived')), findsOneWidget);
      expect(find.text('받기 전 1건'), findsOneWidget);
      // 10월 25일은 일요일, 24일은 토요일이라 반복 설정으로 만든 예정일이 23일(금)이다.
      expect(find.text('10/23 예정'), findsOneWidget);
      expect(find.text('10/12 입금'), findsOneWidget);
    });

    testWidgets('종류를 고정 수입으로 바꿔 더하면 받기 전으로 반복 설정과 그달 항목이 생긴다', (tester) async {
      final templates = FakeTemplatesRepository();
      final entries = FakeEntriesRepository();
      await pumpEntries(tester, entries: entries, templates: templates);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);

      await openAddForm(tester);
      // + 버튼은 수입 칸에서 첫 번째 종류인 고정 수입으로 연다.
      expect(inForm(find.text('고정 수입')), findsOneWidget);
      expect(
        inForm(find.byKey(const Key('entry-category-c-living'))),
        findsNothing,
      );
      expect(find.text('받은 날'), findsNothing);
      // 고정 수입의 예정일은 돈이 들어오는 날이다.
      expect(inForm(find.text('매달 들어오는 날을 골라 주세요')), findsOneWidget);
      await enterInForm(tester, const Key('entry-amount'), '3000000');
      await enterInForm(tester, const Key('entry-title'), '월급');
      await tapInForm(tester, const Key('entry-due-day'));
      await tester.tap(find.byKey(const Key('due-day-25')));
      await settle(tester);
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      final added = templates.added.single;
      expect(added.draft.kind, EntryKind.fixedIncome);
      expect(added.draft.categoryId, isNull);
      expect(added.entry.date, isNull);
      expect(entries.monthOf(october).fixedIncomes.single.title, '월급');
      expect(find.text('받기 전 1건'), findsOneWidget);
    });

    testWidgets('고치면서 받음 완료를 켜면 받은 날이 생기고, 그만하면 되돌리기를 띄운다', (tester) async {
      final templates = FakeTemplatesRepository(const [salaryTemplate]);
      final entries = FakeEntriesRepository({october: salaryMonth()});
      await pumpEntries(tester, entries: entries, templates: templates);
      await tester.tap(inList(find.byKey(const Key('entry-tab-income'))));
      await settle(tester);

      await tester.tap(find.text('월급'));
      await settleRoute(tester);
      expect(find.text('고정 수입 고치기'), findsOneWidget);
      await tapInForm(tester, const Key('entry-received'));
      expect(inForm(find.text('받은 날')), findsOneWidget);
      await tapInForm(tester, const Key('entry-save'));
      await settleRoute(tester);

      expect(templates.updated.single.entry.date, DateTime(2026, 10, 15));
      expect(entries.monthOf(october).fixedIncomes.single.isReceived, isTrue);
      expect(find.text('받기 전 1건'), findsNothing);

      await tester.tap(find.text('월급'));
      await settleRoute(tester);
      await tapInForm(tester, const Key('entry-stop'));
      expect(templates.stopped, isEmpty);
      await tester.tap(find.byKey(const Key('entry-stop-confirm')));
      await settleRoute(tester);

      // 이미 받은 그달 것은 남는다.
      expect(templates.templates, isEmpty);
      expect(find.text('월급'), findsOneWidget);
      expect(findSentence('고정 수입을 그만했어요.\n완료한 내역은 그대로 남아요.'), findsOneWidget);
    });
  });

  testWidgets('가계부가 바뀌면 키보드가 올라와 있어도 입력 화면이 닫힌다', (tester) async {
    final ledgers = FakeLedgerRepository([mine]);
    await pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: ledgers,
      settings: settings,
      entries: FakeEntriesRepository(),
    );
    await openTab(tester, HomeTab.entries);
    await openAddForm(tester);
    expect(find.byType(EntryFormScreen), findsOneWidget);
    showKeyboard(tester);
    await tester.pump();

    ledgers.replaceAll(const [
      Ledger(id: 'l2', name: '다른 가계부', ownerUid: 'me'),
    ]);
    await settleRoute(tester);

    expect(find.byType(EntryFormScreen), findsNothing);
  });
}
