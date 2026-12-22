import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/entry_preferences_provider.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/budget/stats_period.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

void main() {
  const me = AuthUser(uid: 'me');

  test('저장한 결제수단을 읽고 기기 저장소가 실패해도 항목 입력은 계속할 수 있다', () async {
    final prefs = FakeEntryPreferencesRepository();
    final container = createContainer(
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([
        const Ledger(id: 'book', ownerUid: 'me', name: '연습장'),
      ]),
      entryPreferences: prefs,
    );
    await loadSignedInUser(container);
    container.listen(myLedgersProvider, (_, _) {});
    await container.read(myLedgersProvider.future);
    expect(await container.read(lastPaymentMethodProvider.future), isNull);
    await container.read(lastPaymentMethodProvider.notifier).remember('bank');
    expect(await container.read(lastPaymentMethodProvider.future), 'bank');
    prefs.fail = true;
    await container.read(lastPaymentMethodProvider.notifier).remember('card');
    expect(prefs.methods[('me', 'book')], 'bank');
    container.invalidate(lastPaymentMethodProvider);
    expect(await container.read(lastPaymentMethodProvider.future), isNull);
  });

  test('보는 달은 이번 달에서 시작하고 앞뒤로 옮긴다', () {
    final container = createContainer(now: DateTime(2026, 12, 31, 23));
    final month = container.read(selectedMonthProvider.notifier);

    expect(container.read(selectedMonthProvider), const YearMonth(2026, 12));
    month.next();
    expect(container.read(selectedMonthProvider), const YearMonth(2027, 1));
    month
      ..previous()
      ..previous();
    expect(container.read(selectedMonthProvider), const YearMonth(2026, 11));
  });

  group('통계 기간', () {
    const december = YearMonth(2026, 12);
    const january = YearMonth(2027, 1);

    // 12/24에 연 월급날(25일) 기준 가계부. 12/25 공휴일을 [arrive] 뒤에 받으면 이번 달이 12월에서 1월로 바뀐다.
    Future<ProviderContainer> paydayReady(Future<void> arrive) async {
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([
          const Ledger(
            id: 'l1',
            name: '우리 가계부',
            ownerUid: 'me',
            monthStartDay: 25,
          ),
        ]),
        holidays: FakeHolidaysRepository({
          2026: const Holidays({'2026-12-25': '테스트 휴일'}),
        })..holdWatch = arrive,
        now: DateTime(2026, 12, 24, 9),
      );
      await loadSignedInUser(container);
      container
        ..listen(myLedgersProvider, (_, _) {})
        ..listen(statsPeriodProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      return container;
    }

    test('직접 고르기 전에는 이번 달이 바뀌면 새 이번 달로 끝나는 기간으로 따라간다', () async {
      final arrive = Completer<void>();
      final container = await paydayReady(arrive.future);
      expect(container.read(statsPeriodProvider).to, december);

      arrive.complete();
      await pumpEventQueue();

      expect(
        container.read(statsPeriodProvider),
        StatsPeriod.recent(StatsRange.month6, january),
      );
    });

    test('직접 고른 기간은 이번 달이 바뀌어도 그대로다', () async {
      final arrive = Completer<void>();
      final container = await paydayReady(arrive.future);
      final chosen = StatsPeriod.recent(StatsRange.month3, december);
      container.read(statsPeriodProvider.notifier).select(chosen);

      arrive.complete();
      await pumpEventQueue();

      expect(container.read(thisLedgerMonthProvider), january);
      expect(container.read(statsPeriodProvider), chosen);
    });
  });

  group('홈·내역 탭이 오가는 달', () {
    Future<ProviderContainer> withLedger(Ledger ledger) async {
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([ledger]),
      );
      await loadSignedInUser(container);
      container.listen(myLedgersProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      return container;
    }

    test('가계부가 있는 달만 오래된 것부터 둔다. 이번 달이라도 추가하지 않았으면 없다', () async {
      final container = await withLedger(
        Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          months: {const YearMonth(2026, 12), const YearMonth(2026, 8)},
        ),
      );

      expect(container.read(ledgerMonthsProvider), const [
        YearMonth(2026, 8),
        YearMonth(2026, 12),
      ]);
    });

    test('보는 달은 이번 달 가계부가 있으면 이번 달, 없으면 가장 가까운 달에서 시작한다', () async {
      Future<YearMonth> startOf(Set<YearMonth> months) async =>
          (await withLedger(
            Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me', months: months),
          )).read(selectedMonthProvider);

      expect(
        await startOf({const YearMonth(2026, 9), const YearMonth(2026, 10)}),
        const YearMonth(2026, 10),
      );
      // 거리가 같으면(9월·11월) 앞의 달이다.
      expect(
        await startOf({const YearMonth(2026, 9), const YearMonth(2026, 11)}),
        const YearMonth(2026, 9),
      );
      expect(
        await startOf({const YearMonth(2026, 12), const YearMonth(2027, 3)}),
        const YearMonth(2026, 12),
      );
      // 달이 없으면 이번 달이다(홈·내역 탭은 달 추가를 안내한다).
      expect(await startOf({}), const YearMonth(2026, 10));
    });

    test('달이 하나도 없다가 생기면 보는 달을 그 달로 옮긴다', () async {
      final ledgers = FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me', months: {}),
      ]);
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: ledgers,
      );
      await loadSignedInUser(container);
      container.listen(myLedgersProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      container.listen(selectedMonthProvider, (_, _) {});

      ledgers.addMonth('l1', const YearMonth(2026, 12));
      await pumpEventQueue();

      expect(container.read(selectedMonthProvider), const YearMonth(2026, 12));
    });

    test('달 목록을 아직 모으지 않은 가계부거나 가계부가 없으면 달을 가리지 않는다(null)', () async {
      final container = await withLedger(
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      );
      expect(container.read(ledgerMonthsProvider), isNull);
      expect(createContainer().read(ledgerMonthsProvider), isNull);
    });
  });

  test('이름표는 지금 가계부의 것을 읽는다', () async {
    final settings = FakeSettingsRepository();
    final container = createContainer(
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]),
      settings: settings,
    );
    await loadSignedInUser(container);
    container.listen(membersProvider, (_, _) {});
    // 가계부 목록이 오기 전에는 지금 가계부가 없어 빈 목록이다. 목록을 받은 뒤의 값을 본다.
    await container.read(myLedgersProvider.future);

    expect(await container.read(membersProvider.future), settings.members);
    expect(settings.watched, ['l1']);
  });

  test('가계부가 없으면 설정을 구독하지 않고 빈 목록이다', () async {
    final settings = FakeSettingsRepository();
    final container = createContainer(
      auth: FakeAuthRepository(signedIn: me),
      settings: settings,
    );
    await loadSignedInUser(container);
    for (final provider in [
      membersProvider,
      categoriesProvider,
      paymentMethodsProvider,
    ]) {
      container.listen(provider, (_, _) {});
    }

    expect(await container.read(membersProvider.future), isEmpty);
    expect(await container.read(categoriesProvider.future), isEmpty);
    expect(await container.read(paymentMethodsProvider.future), isEmpty);
    expect(settings.watched, isEmpty);
  });

  test('고정 지출은 지금 가계부의 것을 읽고, 가계부가 없으면 구독하지 않는다', () async {
    const rent = ExpenseTemplate(
      id: 'rent',
      title: '관리비',
      categoryId: 'c1',
      paymentMethodId: 'p1',
      memberId: 'owner',
      dueDay: lastDueDay,
    );
    final templates = FakeTemplatesRepository(const [rent]);
    final container = createContainer(
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]),
      templates: templates,
    );
    await loadSignedInUser(container);
    container.listen(templatesProvider, (_, _) {});

    expect(await container.read(templatesProvider.future), isEmpty);
    expect(templates.watched, isEmpty);

    await container.read(myLedgersProvider.future);
    await pumpEventQueue();

    expect(container.read(templatesProvider).value, [rent]);
    expect(templates.watched, ['l1']);
  });

  group('내 역할과 내역 탭의 종류', () {
    const shared = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'partner',
      roles: {'me': MemberRole.viewer},
    );

    Future<ProviderContainer> signedInWith(List<Ledger> ledgers) async {
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository(ledgers),
      );
      await loadSignedInUser(container);
      container.listen(myRoleProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      return container;
    }

    test('내 역할은 지금 가계부에서의 역할이다', () async {
      final owner = await signedInWith([
        const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
      ]);
      final viewer = await signedInWith([shared]);

      expect(owner.read(myRoleProvider), MemberRole.owner);
      expect(viewer.read(myRoleProvider), MemberRole.viewer);
    });

    test('가계부가 없거나 로그아웃 상태면 역할이 없다', () async {
      final noLedger = await signedInWith(const []);
      final signedOut = createContainer();
      signedOut.listen(myRoleProvider, (_, _) {});

      expect(noLedger.read(myRoleProvider), isNull);
      expect(signedOut.read(myRoleProvider), isNull);
    });

    test('내역 탭은 지출 칸에서 시작하고 고른 칸을 기억한다', () {
      final container = createContainer();

      expect(container.read(selectedEntryTabProvider), EntryTab.expense);
      container.read(selectedEntryTabProvider.notifier).select(EntryTab.income);
      expect(container.read(selectedEntryTabProvider), EntryTab.income);
    });

    test('지출 칸은 고정 지출과 추가 지출을 보이고, + 버튼은 칸의 첫 번째 종류로 연다', () {
      expect(EntryTab.expense.kinds, [EntryKind.planned, EntryKind.extra]);
      expect(EntryTab.expense.addKind, EntryKind.planned);
      expect(EntryTab.income.addKind, EntryKind.fixedIncome);
      expect(EntryTab.cardBill.addKind, EntryKind.cardBill);
      expect(EntryTab.of(EntryKind.extra), EntryTab.expense);
      expect(EntryTab.of(EntryKind.income), EntryTab.income);
      expect([
        for (final tab in EntryTab.values) ...tab.kinds,
      ], unorderedEquals(EntryKind.values));
    });
  });

  group('보는 달의 항목과 요약', () {
    const ledger = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
    const october = YearMonth(2026, 10);
    const november = YearMonth(2026, 11);
    const octoberLedger = MonthLedger(
      incomes: [
        Income(id: 'i1', memberId: 'owner', title: '월급', amount: 3000000),
      ],
      plannedExpenses: [
        PlannedExpense(
          id: 't1',
          categoryId: 'c-principal',
          memberId: 'partner',
          title: '대출원금',
          paymentMethodId: 'p-account',
          amount: 800000,
        ),
      ],
    );

    Future<ProviderContainer> signedIn(FakeEntriesRepository entries) async {
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        ledgers: FakeLedgerRepository([ledger]),
        entries: entries,
      );
      await loadSignedInUser(container);
      container.listen(monthSummaryProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      return container;
    }

    test('지금 가계부의 보는 달만 구독하고, 달을 옮기면 그 달을 구독한다', () async {
      final entries = FakeEntriesRepository({october: octoberLedger});
      final container = await signedIn(entries);

      expect(await selectedMonthLedger(container), octoberLedger);
      container.read(selectedMonthProvider.notifier).next();
      final next = await selectedMonthLedger(container);

      expect(next.incomes, isEmpty);
      expect(entries.watched, [
        (ledgerId: 'l1', month: october),
        (ledgerId: 'l1', month: november),
      ]);
    });

    test('항목·분류·결제수단으로 요약을 계산한다', () async {
      final container = await signedIn(
        FakeEntriesRepository({october: octoberLedger}),
      );
      await selectedMonthLedger(container);
      await container.read(categoriesProvider.future);
      await container.read(paymentMethodsProvider.future);

      final summary = container.read(monthSummaryProvider).value;

      expect(summary?.totals.cashIn, 3000000);
      // 지급 전 계좌 지출은 현금 유출에 넣지 않고, 저축 분류라 저축에 넣는다.
      expect(summary?.totals.cashOut, 0);
      expect(summary?.totals.saving, 800000);
      expect(summary?.categories.first.amount, 800000);
    });

    test('달을 옮긴 직후에는 이전 달 요약 대신 불러오는 중이다', () async {
      final container = await signedIn(
        FakeEntriesRepository({october: octoberLedger}),
      );
      await selectedMonthLedger(container);
      await container.read(categoriesProvider.future);
      await container.read(paymentMethodsProvider.future);
      expect(container.read(monthSummaryProvider).hasValue, isTrue);

      container.read(selectedMonthProvider.notifier).next();

      expect(container.read(monthSummaryProvider), isA<AsyncLoading<Object>>());
      await selectedMonthLedger(container);
      expect(container.read(monthSummaryProvider).value?.isEmpty, isTrue);
    });

    test('항목을 바꾸면 요약도 바뀐다', () async {
      final entries = FakeEntriesRepository({october: octoberLedger});
      final container = await signedIn(entries);
      await selectedMonthLedger(container);
      await container.read(categoriesProvider.future);
      await container.read(paymentMethodsProvider.future);

      entries.put(october, const MonthLedger());
      await pumpEventQueue();

      expect(container.read(monthSummaryProvider).value?.isEmpty, isTrue);
    });

    test('항목을 읽지 못하면 요약도 실패다', () async {
      final container = await signedIn(
        FakeEntriesRepository()..failNextWatch = true,
      );
      await expectLater(
        selectedMonthLedger(container),
        throwsA(isA<FakeFailure>()),
      );

      expect(container.read(monthSummaryProvider).hasError, isTrue);
    });

    test('가계부가 없으면 항목을 구독하지 않고 빈 달이다', () async {
      final entries = FakeEntriesRepository({october: octoberLedger});
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        entries: entries,
      );
      await loadSignedInUser(container);
      container.listen(monthLedgerProvider, (_, _) {});
      await container.read(myLedgersProvider.future);

      final month = await selectedMonthLedger(container);

      expect(month.incomes, isEmpty);
      expect(entries.watched, isEmpty);
    });
  });

  group('공휴일', () {
    Future<Holidays> holidaysOf(ProviderContainer container, int year) async {
      final subscription = container.listen(
        holidaysOfYearProvider(year).future,
        (_, _) {},
      );
      try {
        return await subscription.read();
      } finally {
        subscription.close();
      }
    }

    test('로그인했으면 그해 공휴일 문서를 구독한다', () async {
      final holidays = FakeHolidaysRepository({
        2026: const Holidays({'2026-10-03': '개천절'}),
      });
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: me),
        holidays: holidays,
      );
      await loadSignedInUser(container);

      final year = await holidaysOf(container, 2026);

      expect(year.nameOf(DateTime(2026, 10, 3)), '개천절');
      expect(holidays.watched, [2026]);
    });

    test('로그인하지 않았으면 구독하지 않고 빈 해다', () async {
      final holidays = FakeHolidaysRepository({
        2026: const Holidays({'2026-10-03': '개천절'}),
      });
      final container = createContainer(holidays: holidays);
      await loadSignedInUser(container);

      expect(await holidaysOf(container, 2026), const Holidays());
      expect(holidays.watched, isEmpty);
    });
  });
}
