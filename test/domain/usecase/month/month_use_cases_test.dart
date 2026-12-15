import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/holidays.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/trashed_entry.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/repository/entries_repository.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';
import 'package:shared_ledger/domain/usecase/month/month_use_cases.dart';
import 'package:shared_ledger/domain/usecase/month/plan_auto_settle_use_case.dart';
import 'package:shared_ledger/domain/usecase/month/plan_month_fill_use_case.dart';
import 'package:shared_ledger/domain/usecase/month/plan_months_backfill_use_case.dart';

import '../../../../testing/fakes.dart';
import '../../../../testing/provider_container.dart';

// testNow는 2026년 10월이다.
const september = YearMonth(2026, 9);
const october = YearMonth(2026, 10);
const november = YearMonth(2026, 11);
const december = YearMonth(2026, 12);

const rent = ExpenseTemplate(
  id: 'template-rent',
  title: '관리비',
  amount: 150000,
  categoryId: 'c-living',
  paymentMethodId: 'p-account',
  memberId: 'owner',
  dueDay: 25,
);
const phone = ExpenseTemplate(
  id: 'template-phone',
  title: '통신비',
  categoryId: 'c-living',
  paymentMethodId: 'p-account',
  memberId: 'partner',
  dueDay: 10,
);

/// [template]로 만든 그달 고정 지출(문서 id가 반복 설정 id).
PlannedExpense plannedOf(ExpenseTemplate template) => PlannedExpense(
  id: template.id,
  categoryId: template.categoryId!,
  memberId: template.memberId,
  title: template.title,
  paymentMethodId: template.paymentMethodId!,
);

// 10월이 달 목록에 있는 가계부.
final mine = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  months: {october},
);

MonthUseCases useCasesOf({
  FakeEntriesRepository? entries,
  FakeLedgerRepository? ledgers,
  FakeHolidaysRepository? holidays,
}) => MonthUseCases(
  entries ?? FakeEntriesRepository(),
  ledgers ?? FakeLedgerRepository(),
  holidays ?? FakeHolidaysRepository(),
  now: () => testNow,
);

void main() {
  group('그달 채울 것 정하기', () {
    // 항목·고정 지출을 몇 번 꺼냈는지 센다(꺼낸 것만 공급자가 구독한다).
    var reads = 0;
    PlannedFill? plan({
      Ledger? ledger,
      bool canWrite = true,
      YearMonth month = october,
      List<YearMonth>? ledgerMonths = const [october, november],
      MonthLedger? entries = const MonthLedger(),
      List<ExpenseTemplate>? templates = const [rent, phone],
    }) => useCasesOf().planMonthFill(
      ledger: ledger ?? mine,
      canWrite: canWrite,
      month: month,
      ledgerMonths: ledgerMonths,
      entries: () {
        reads++;
        return entries;
      },
      templates: () {
        reads++;
        return templates;
      },
    );

    setUp(() => reads = 0);

    test('그달에 아직 고정 지출이 없는 반복 설정만 채울 것으로 낸다', () {
      final fill = plan(
        entries: MonthLedger(plannedExpenses: [plannedOf(rent)]),
      );

      expect(
        fill,
        PlannedFill(ledgerId: 'l1', month: october, templates: const [phone]),
      );
    });

    test('채울 반복 설정 목록은 밖에서 고칠 수 없다', () {
      // 공급자가 내놓고 ==로 견주는 값이라, 밖에서 고치면 요청과 hashCode가 같이 바뀐다.
      final fill = plan();

      expect(fill, isNotNull);
      expect(() => fill!.templates.clear(), throwsUnsupportedError);
    });

    test('달 목록에 없는 달을 채우면 그달을 달 목록에 같이 더한다', () {
      final fill = plan(
        ledger: const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          months: {},
        ),
      );

      expect(fill?.recordMonth, isTrue);
    });

    test('다 있으면 null이다', () {
      final fill = plan(
        entries: MonthLedger(
          plannedExpenses: [plannedOf(rent), plannedOf(phone)],
        ),
      );

      expect(fill, isNull);
    });

    test('보기 전용, 지난 달·다다음 달, 오가지 않는 달이면 항목과 고정 지출을 꺼내지 않고 null이다', () {
      expect(plan(canWrite: false), isNull);
      expect(plan(month: september), isNull);
      expect(plan(month: december), isNull);
      expect(plan(month: november, ledgerMonths: const [october]), isNull);
      expect(reads, 0);
    });

    test('항목이나 고정 지출을 아직 받지 못했으면 null이고, 그래도 둘 다 꺼낸다', () {
      expect(plan(entries: null), isNull);
      expect(reads, 2);
      reads = 0;
      expect(plan(templates: null), isNull);
      expect(reads, 2);
    });

    test('달 목록을 아직 모으지 않은 가계부(null)는 달을 가리지 않고 채울 것을 낸다', () {
      final fill = plan(
        ledger: const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
        ledgerMonths: null,
        month: november,
      );

      expect(
        fill,
        PlannedFill(ledgerId: 'l1', month: november, templates: [rent, phone]),
      );
    });
  });

  test('채울 것으로 그달 고정 지출을 만들고 달 목록에도 더한다', () async {
    final entries = FakeEntriesRepository();

    final created = await useCasesOf(entries: entries).fillMonthFromTemplates(
      PlannedFill(
        ledgerId: 'l1',
        month: november,
        templates: [rent, phone],
        recordMonth: true,
      ),
      uid: 'me',
    );

    expect(created, 2);
    expect(entries.monthOf(november).plannedIds, {
      'template-rent',
      'template-phone',
    });
    expect(entries.recordedMonths, [november]);
  });

  test('캐시에 남은 목록이어도 그사이 그만한 반복 설정은 채우지 않고, 고친 반복 설정은 지금 값으로 채운다', () async {
    // 다른 기기가 통신비를 그만하고(지움) 관리비 금액을 고친 뒤다. 이 기기의 목록은 그 전 것이다.
    final entries = FakeEntriesRepository()
      ..templateSource = FakeTemplatesRepository([
        const ExpenseTemplate(
          id: 'template-rent',
          title: '관리비',
          amount: 170000,
          categoryId: 'c-living',
          paymentMethodId: 'p-account',
          memberId: 'owner',
          dueDay: 25,
        ),
      ]);

    final created = await useCasesOf(entries: entries).fillMonthFromTemplates(
      PlannedFill(
        ledgerId: 'l1',
        month: november,
        templates: [rent, phone],
        recordMonth: false,
      ),
      uid: 'me',
    );

    expect(created, 1);
    expect(entries.monthOf(november).plannedIds, {'template-rent'});
    expect(entries.monthOf(november).plannedExpenses.single.amount, 170000);
  });

  group('채울 때의 예정일과 공휴일', () {
    // 매달 1일인 고정 지출. 2027-01-01(금)은 신정, 2026-12-31(목)은 가상의 임시공휴일이다.
    const firstDay = ExpenseTemplate(
      id: 'template-loan',
      title: '대출 이자',
      amount: 300000,
      categoryId: 'c-living',
      paymentMethodId: 'p-account',
      memberId: 'owner',
      dueDay: 1,
    );
    FakeHolidaysRepository yearEnd() => FakeHolidaysRepository({
      2026: const Holidays({'2026-12-31': '임시공휴일'}),
      2027: const Holidays({'2027-01-01': '신정'}),
    });

    test('그달 해의 공휴일을 읽어 넘기고, 1월이면 전해도 읽되 1월 1일에서 멈춘다', () async {
      final entries = FakeEntriesRepository();
      final holidays = yearEnd();

      await useCasesOf(
        entries: entries,
        holidays: holidays,
      ).fillMonthFromTemplates(
        PlannedFill(
          ledgerId: 'l1',
          month: const YearMonth(2027, 1),
          templates: const [firstDay],
        ),
        uid: 'me',
      );

      expect(holidays.loaded, [2026, 2027]);
      expect(
        entries.filled.single.holidays,
        const Holidays({'2026-12-31': '임시공휴일', '2027-01-01': '신정'}),
      );
      // 예정일은 그 달 기간 안이라(2026-12-15) 1월 1일 신정이어도 지난해로 넘어가지 않는다.
      expect(
        entries.monthOf(const YearMonth(2027, 1)).plannedExpenses.single.dueOn,
        DateTime(2027, 1, 1),
      );
    });

    test('1월이 아니면 그해 공휴일만 읽는다', () async {
      final holidays = FakeHolidaysRepository();

      await useCasesOf(holidays: holidays).fillMonthFromTemplates(
        PlannedFill(ledgerId: 'l1', month: november, templates: const [rent]),
        uid: 'me',
      );

      expect(holidays.loaded, [2026]);
    });

    test('공휴일을 읽지 못하면 채우지 않고 그 실패를 던진다', () async {
      final entries = FakeEntriesRepository();

      await expectLater(
        useCasesOf(
          entries: entries,
          holidays: FakeHolidaysRepository()..failing = true,
        ).fillMonthFromTemplates(
          PlannedFill(ledgerId: 'l1', month: november, templates: const [rent]),
          uid: 'me',
        ),
        throwsA(isA<FakeFailure>()),
      );
      expect(entries.filled, isEmpty);
    });

    test('연결이 없어 공휴일을 못 읽으면 채우기의 오프라인과 같이 실패하고 채우지 않는다', () async {
      final entries = FakeEntriesRepository();

      await expectLater(
        useCasesOf(
          entries: entries,
          holidays: FakeHolidaysRepository()..offline = true,
        ).fillMonthFromTemplates(
          PlannedFill(ledgerId: 'l1', month: november, templates: const [rent]),
          uid: 'me',
        ),
        throwsA(
          isA<EntryWriteException>().having(
            (e) => e.reason,
            'reason',
            EntryWriteFailure.offline,
          ),
        ),
      );
      expect(entries.filled, isEmpty);
    });

    test('달력에서 그달을 만들 때 연결이 없어 공휴일을 못 읽으면 달 만들기의 오프라인과 같이 실패한다', () async {
      final entries = FakeEntriesRepository();

      await expectLater(
        useCasesOf(
          entries: entries,
          holidays: FakeHolidaysRepository()..offline = true,
        ).addMonth(
          ledgerId: 'l1',
          month: november,
          uid: 'me',
          templates: () async => const [rent],
          startDay: 1,
        ),
        throwsA(
          isA<EntryWriteException>().having(
            (e) => e.reason,
            'reason',
            EntryWriteFailure.offline,
          ),
        ),
      );
      expect(entries.filled, isEmpty);
    });

    test('달력에서 그달을 만들 때 연결 문제가 아닌 공휴일 읽기 실패는 그대로 던진다', () async {
      final entries = FakeEntriesRepository();

      await expectLater(
        useCasesOf(
          entries: entries,
          holidays: FakeHolidaysRepository()..failing = true,
        ).addMonth(
          ledgerId: 'l1',
          month: november,
          uid: 'me',
          templates: () async => const [rent],
          startDay: 1,
        ),
        throwsA(isA<FakeFailure>()),
      );
      expect(entries.filled, isEmpty);
    });

    test('달력에서 그달을 만들 때도 공휴일을 읽어 기간 안의 예정일로 채운다', () async {
      final entries = FakeEntriesRepository();
      final holidays = yearEnd();

      await useCasesOf(entries: entries, holidays: holidays).addMonth(
        ledgerId: 'l1',
        month: const YearMonth(2027, 1),
        uid: 'me',
        templates: () async => const [firstDay],
        startDay: 1,
      );

      expect(holidays.loaded, [2026, 2027]);
      // 1월 1일 신정이어도 달력대로 가계부의 첫날에서 멈춘다(2026-12-15).
      expect(
        entries.monthOf(const YearMonth(2027, 1)).plannedExpenses.single.dueOn,
        DateTime(2027, 1, 1),
      );
    });

    test('지난 달을 만들 때는 채우지 않아서 공휴일도 읽지 않는다', () async {
      final holidays = FakeHolidaysRepository();

      await useCasesOf(holidays: holidays).addMonth(
        ledgerId: 'l1',
        month: september,
        uid: 'me',
        templates: () async => const [rent],
        startDay: 1,
      );

      expect(holidays.loaded, isEmpty);
    });

    test('반복 설정이 없으면 채울 것이 없어서 공휴일을 읽지 않고 달만 만든다', () async {
      final entries = FakeEntriesRepository();
      final holidays = FakeHolidaysRepository();

      await useCasesOf(entries: entries, holidays: holidays).addMonth(
        ledgerId: 'l1',
        month: november,
        uid: 'me',
        templates: () async => const [],
        startDay: 1,
      );

      expect(holidays.loaded, isEmpty);
      expect(entries.filled.single.month, november);
    });
  });

  group('달력에서 그달 만들기', () {
    test('이번 달 이후면 고정 지출을 읽어 채우고 그달을 달 목록에 더한다', () async {
      final entries = FakeEntriesRepository();
      var loads = 0;

      await useCasesOf(entries: entries).addMonth(
        ledgerId: 'l1',
        month: november,
        uid: 'me',
        templates: () async {
          loads++;
          return const [rent];
        },
        startDay: 1,
      );

      expect(loads, 1);
      expect(entries.filled.single.templateIds, ['template-rent']);
      expect(entries.recordedMonths, [november]);
    });

    test('지난 달이면 고정 지출을 읽지 않고 달만 만든다', () async {
      final entries = FakeEntriesRepository();
      var loads = 0;

      await useCasesOf(entries: entries).addMonth(
        ledgerId: 'l1',
        month: september,
        uid: 'me',
        templates: () async {
          loads++;
          return const [rent];
        },
        startDay: 1,
      );

      expect(loads, 0);
      expect(entries.filled.single.templateIds, isEmpty);
      expect(entries.recordedMonths, [september]);
    });

    test('연결이 없으면 저장소의 실패를 그대로 던진다', () async {
      final useCases = useCasesOf(
        entries: FakeEntriesRepository()..offline = true,
      );

      await expectLater(
        useCases.addMonth(
          ledgerId: 'l1',
          month: november,
          uid: 'me',
          templates: () async => const [rent],
          startDay: 1,
        ),
        throwsA(isA<EntryWriteException>()),
      );
    });
  });

  group('항목 있는 달 목록 처음 모으기', () {
    test('살펴볼 달은 만든 달 1년 전부터 이번 달 1년 뒤까지다', () {
      final months = monthsToBackfill(
        createdIn: const YearMonth(2026, 10),
        thisMonth: const YearMonth(2026, 11),
      );

      expect(months.first, const YearMonth(2025, 10));
      expect(months.last, const YearMonth(2027, 11));
      expect(months, hasLength(26));
    });

    // 달 목록이 생기기 전에 만든 가계부(months가 null). 2026년 10월에 만들었다.
    final legacy = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      createdAt: DateTime(2026, 10, 1),
    );

    test('달 목록이 없는 가계부이고 쓸 수 있을 때만 범위를 낸다', () {
      final useCases = useCasesOf();

      expect(
        useCases.planMonthsBackfill(ledger: legacy, canWrite: true),
        MonthsBackfill(
          ledgerId: 'l1',
          months: monthsToBackfill(createdIn: october, thisMonth: october),
        ),
      );
      expect(
        useCases.planMonthsBackfill(ledger: legacy, canWrite: false),
        isNull,
      );
      expect(useCases.planMonthsBackfill(ledger: mine, canWrite: true), isNull);
      expect(useCases.planMonthsBackfill(ledger: null, canWrite: true), isNull);
    });

    test('범위에서 항목(휴지통 포함)이 있는 달과 이번 달을 가계부에 적는다', () async {
      final entries = FakeEntriesRepository({
        september: const MonthLedger(
          extraExpenses: [
            ExtraExpense(
              id: 'x1',
              memberId: 'owner',
              title: '간식',
              paymentMethodId: 'p-account',
              amount: 5000,
            ),
          ],
        ),
      });
      final ledgers = FakeLedgerRepository([legacy]);

      await useCasesOf(entries: entries, ledgers: ledgers).backfillMonths(
        MonthsBackfill(ledgerId: 'l1', months: const [september, october]),
      );

      expect(entries.scannedMonths, [september, october]);
      expect(ledgers.recordedMonths.single.ledgerId, 'l1');
      // 옛 가계부는 이번 달을 늘 보여 줬으니 이번 달도 이어서 쓴다.
      expect(ledgers.recordedMonths.single.months, {september, october});
    });

    test('연결이 없으면 적지 않고 저장소의 실패를 그대로 던진다', () async {
      final ledgers = FakeLedgerRepository([legacy]);
      final useCases = useCasesOf(
        entries: FakeEntriesRepository()..offline = true,
        ledgers: ledgers,
      );

      await expectLater(
        useCases.backfillMonths(
          const MonthsBackfill(ledgerId: 'l1', months: [october]),
        ),
        throwsA(isA<EntryWriteException>()),
      );
      expect(ledgers.recordedMonths, isEmpty);
    });
  });

  // testNow는 2026-10-15다.
  final dueRent = PlannedExpense(
    id: rent.id,
    categoryId: rent.categoryId!,
    memberId: rent.memberId,
    title: rent.title,
    paymentMethodId: rent.paymentMethodId!,
    amount: rent.amount,
    dueOn: DateTime(2026, 10, 10),
  );
  final dueSalary = FixedIncome(
    id: 'template-salary',
    memberId: 'partner',
    title: '월급',
    amount: 2000000,
    dueOn: DateTime(2026, 10, 15),
  );
  final laterPhone = PlannedExpense(
    id: phone.id,
    categoryId: phone.categoryId!,
    memberId: phone.memberId,
    title: phone.title,
    paymentMethodId: phone.paymentMethodId!,
    dueOn: DateTime(2026, 10, 25),
  );

  group('예정일 자동 완료할 것 정하기', () {
    var reads = 0;
    AutoSettle? plan({
      Ledger? ledger,
      bool canWrite = true,
      YearMonth month = october,
      List<YearMonth>? ledgerMonths = const [september, october],
      MonthLedger? entries,
    }) => useCasesOf().planAutoSettle(
      ledger: ledger ?? mine,
      canWrite: canWrite,
      month: month,
      ledgerMonths: ledgerMonths,
      entries: () {
        reads++;
        return entries ??
            MonthLedger(
              plannedExpenses: [dueRent, laterPhone],
              fixedIncomes: [dueSalary],
            );
      },
    );

    setUp(() => reads = 0);

    test('예정일이 오늘이거나 지난 항목만 종류와 함께 낸다', () {
      expect(
        plan(),
        AutoSettle(
          ledgerId: 'l1',
          month: october,
          targets: const [
            (kind: EntryKind.fixedIncome, id: 'template-salary'),
            (kind: EntryKind.planned, id: 'template-rent'),
          ],
        ),
      );
    });

    test('지난 달도 대상이다', () {
      final august = PlannedExpense(
        id: rent.id,
        categoryId: rent.categoryId!,
        memberId: rent.memberId,
        title: rent.title,
        paymentMethodId: rent.paymentMethodId!,
        dueOn: DateTime(2026, 9, 25),
      );

      final request = plan(
        month: september,
        entries: MonthLedger(plannedExpenses: [august]),
      );

      expect(request?.month, september);
      expect(request?.targets, [(kind: EntryKind.planned, id: rent.id)]);
    });

    test('대상 목록은 밖에서 고칠 수 없다', () {
      final request = plan();

      expect(request, isNotNull);
      expect(() => request!.targets.clear(), throwsUnsupportedError);
    });

    test('대상이 없으면 null이다', () {
      expect(plan(entries: MonthLedger(plannedExpenses: [laterPhone])), isNull);
    });

    test('보기 전용, 가계부 없음, 오가지 않는 달이면 항목을 꺼내지 않고 null이다', () {
      expect(plan(canWrite: false), isNull);
      expect(
        useCasesOf().planAutoSettle(
          ledger: null,
          canWrite: true,
          month: october,
          ledgerMonths: const [october],
          entries: () {
            reads++;
            return MonthLedger(plannedExpenses: [dueRent]);
          },
        ),
        isNull,
      );
      expect(plan(ledgerMonths: const [september]), isNull);
      expect(reads, 0);
    });

    test('그달 항목을 아직 받지 못했으면 null이다', () {
      final request = useCasesOf().planAutoSettle(
        ledger: mine,
        canWrite: true,
        month: october,
        ledgerMonths: const [october],
        entries: () => null,
      );

      expect(request, isNull);
    });

    test('달 목록을 아직 모으지 않은 가계부(null)는 달을 가리지 않는다', () {
      expect(plan(ledgerMonths: null)?.targets, hasLength(2));
    });
  });

  group('예정일 자동 완료', () {
    FakeEntriesRepository entriesWithDue() => FakeEntriesRepository({
      october: MonthLedger(
        plannedExpenses: [dueRent, laterPhone],
        fixedIncomes: [dueSalary],
      ),
    });

    AutoSettle requestOf(FakeEntriesRepository entries) =>
        useCasesOf(entries: entries).planAutoSettle(
          ledger: mine,
          canWrite: true,
          month: october,
          ledgerMonths: const [october],
          entries: () => entries.monthOf(october),
        )!;

    test('지급한 날·받은 날을 예정일로 넣고 autoSettled를 남기며, 변경 기록은 남기지 않는다', () async {
      final entries = entriesWithDue();
      final activity = FakeActivityRepository();
      entries.activity = activity;

      final settled = await useCasesOf(
        entries: entries,
      ).autoSettle(requestOf(entries), uid: 'me');

      expect(settled, 2);
      final month = entries.monthOf(october);
      final rentNow = month.plannedExpenses.firstWhere((e) => e.id == rent.id);
      expect(rentNow.paidOn, DateTime(2026, 10, 10));
      expect(rentNow.autoSettled, isTrue);
      expect(month.fixedIncomes.single.receivedOn, DateTime(2026, 10, 15));
      expect(month.fixedIncomes.single.autoSettled, isTrue);
      // 예정일이 아직 오지 않은 항목은 그대로다.
      final phoneNow = month.plannedExpenses.firstWhere(
        (e) => e.id == phone.id,
      );
      expect(phoneNow.isPaid, isFalse);
      expect(phoneNow.autoSettled, isFalse);
      expect(entries.autoSettled.single.uid, 'me');
      expect(entries.autoSettled.single.today, testNow);
      expect(activity.logged, isEmpty);
    });

    test('한 번 자동 완료한 뒤 사람이 완료를 끄고 다시 돌려도 켜지 않는다', () async {
      final entries = entriesWithDue();
      final useCases = useCasesOf(entries: entries);
      final first = requestOf(entries);
      await useCases.autoSettle(first, uid: 'me');

      // 자동이체가 실패해 사람이 지급 완료를 끈다.
      final settled = entries
          .monthOf(october)
          .plannedExpenses
          .firstWhere((e) => e.id == rent.id);
      final base = EntryDraft.of(settled);
      await entries.update(
        ledgerId: 'l1',
        month: october,
        id: rent.id,
        base: base,
        draft: EntryDraft(
          kind: base.kind,
          memberId: base.memberId,
          amount: base.amount,
          title: base.title,
          categoryId: base.categoryId,
          paymentMethodId: base.paymentMethodId,
          dueOn: base.dueOn,
        ),
        uid: 'partner-uid',
      );
      final reopened = entries
          .monthOf(october)
          .plannedExpenses
          .firstWhere((e) => e.id == rent.id);
      expect(reopened.isPaid, isFalse);
      expect(reopened.autoSettled, isTrue);

      // 대상에서 빠지고, 예전 요청으로 다시 불러도 저장소가 건너뛴다.
      expect(
        useCases.planAutoSettle(
          ledger: mine,
          canWrite: true,
          month: october,
          ledgerMonths: const [october],
          entries: () => entries.monthOf(october),
        ),
        isNull,
      );
      expect(await useCases.autoSettle(first, uid: 'me'), 0);
      expect(
        entries
            .monthOf(october)
            .plannedExpenses
            .firstWhere((e) => e.id == rent.id)
            .isPaid,
        isFalse,
      );
    });

    test('그사이 상대가 먼저 완료했거나 휴지통에 넣은 항목은 건너뛴다', () async {
      final entries = entriesWithDue();
      final request = requestOf(entries);
      // 상대가 받은 날을 다르게 적어 먼저 완료하고, 관리비는 휴지통에 넣었다.
      entries.put(
        october,
        MonthLedger(
          fixedIncomes: [
            FixedIncome(
              id: dueSalary.id,
              memberId: dueSalary.memberId,
              title: dueSalary.title,
              amount: dueSalary.amount,
              dueOn: dueSalary.dueOn,
              receivedOn: DateTime(2026, 10, 14),
            ),
          ],
          plannedExpenses: [laterPhone],
          trashed: [TrashedEntry(entry: dueRent)],
        ),
      );

      final settled = await useCasesOf(
        entries: entries,
      ).autoSettle(request, uid: 'me');

      expect(settled, 0);
      final month = entries.monthOf(october);
      expect(month.fixedIncomes.single.receivedOn, DateTime(2026, 10, 14));
      expect(month.fixedIncomes.single.autoSettled, isFalse);
      expect(month.trashed.single.entry, same(dueRent));
    });

    test(
      '그사이 예정일을 바꿨으면 지금 예정일로 다시 본다: 앞으로 미뤘으면 건너뛰고, 지난 날로 바꿨으면 그 날로 완료한다',
      () async {
        final entries = entriesWithDue();
        final request = requestOf(entries);
        // 관리비는 앞으로(10/20) 미루고, 월급은 이미 지난 날(10/12)로 바꿨다.
        entries.put(
          october,
          MonthLedger(
            plannedExpenses: [
              PlannedExpense(
                id: dueRent.id,
                categoryId: dueRent.categoryId,
                memberId: dueRent.memberId,
                title: dueRent.title,
                paymentMethodId: dueRent.paymentMethodId,
                amount: dueRent.amount,
                dueOn: DateTime(2026, 10, 20),
              ),
              laterPhone,
            ],
            fixedIncomes: [
              FixedIncome(
                id: dueSalary.id,
                memberId: dueSalary.memberId,
                title: dueSalary.title,
                amount: dueSalary.amount,
                dueOn: DateTime(2026, 10, 12),
              ),
            ],
          ),
        );

        final settled = await useCasesOf(
          entries: entries,
        ).autoSettle(request, uid: 'me');

        expect(settled, 1);
        final month = entries.monthOf(october);
        final rentNow = month.plannedExpenses.firstWhere(
          (e) => e.id == rent.id,
        );
        expect(rentNow.isPaid, isFalse);
        expect(rentNow.autoSettled, isFalse);
        expect(month.fixedIncomes.single.receivedOn, DateTime(2026, 10, 12));
        expect(month.fixedIncomes.single.autoSettled, isTrue);
      },
    );

    test('연결이 없으면 저장소의 실패를 그대로 던지고 바꾸지 않는다', () async {
      final entries = entriesWithDue();
      final request = requestOf(entries);
      entries.offline = true;

      await expectLater(
        useCasesOf(entries: entries).autoSettle(request, uid: 'me'),
        throwsA(isA<EntryWriteException>()),
      );
      expect(
        entries.monthOf(october).plannedExpenses.every((e) => !e.isPaid),
        isTrue,
      );
    });
  });

  group('월급날 기준 가계부의 이번 달(2026-12-15)', () {
    // 월급날 25일. 12월 가계부는 11/25(수)~12/24(목)이다.
    final payday = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      months: {november, december},
      monthStartDay: 25,
    );
    const january = YearMonth(2027, 1);

    MonthUseCases useCasesAt(
      DateTime now, {
      FakeEntriesRepository? entries,
      FakeLedgerRepository? ledgers,
    }) => MonthUseCases(
      entries ?? FakeEntriesRepository(),
      ledgers ?? FakeLedgerRepository(),
      FakeHolidaysRepository(),
      now: () => now,
    );

    PlannedFill? planAt(DateTime now, YearMonth month) =>
        useCasesAt(now).planMonthFill(
          ledger: payday,
          canWrite: true,
          month: month,
          ledgerMonths: [november, december, january],
          entries: () => const MonthLedger(),
          templates: () => const [rent, phone],
        );

    test('11/25부터는 12월이 이번 달이라 11월은 채우지 않고 12월·1월을 채운다', () {
      final now = DateTime(2026, 11, 25, 9);
      expect(planAt(now, november), isNull);
      expect(planAt(now, december)?.startDay, 25);
      expect(planAt(now, january), isNotNull);
    });

    test('11/24까지는 11월이 이번 달이다', () {
      final now = DateTime(2026, 11, 24, 23);
      expect(planAt(now, november), isNotNull);
      expect(planAt(now, january), isNull);
    });

    test('12월을 채우면 매달 25일은 11/25, 매달 10일은 12/10이다', () async {
      final entries = FakeEntriesRepository();
      await useCasesAt(
        DateTime(2026, 11, 25, 9),
        entries: entries,
      ).fillMonthFromTemplates(
        planAt(DateTime(2026, 11, 25, 9), december)!,
        uid: 'me',
      );

      final planned = entries.monthOf(december).plannedExpenses;
      expect(
        planned.firstWhere((e) => e.id == rent.id).dueOn,
        DateTime(2026, 11, 25),
      );
      expect(
        planned.firstWhere((e) => e.id == phone.id).dueOn,
        DateTime(2026, 12, 10),
      );
      expect(entries.filledStartDays, [25]);
    });

    test('11/25에 12월 항목의 예정일(11/25)이 되면 자동 완료할 것으로 낸다', () {
      final dueRent = PlannedExpense(
        id: rent.id,
        categoryId: rent.categoryId!,
        memberId: rent.memberId,
        title: rent.title,
        paymentMethodId: rent.paymentMethodId!,
        dueOn: DateTime(2026, 11, 25),
      );
      final request = useCasesAt(DateTime(2026, 11, 25, 9)).planAutoSettle(
        ledger: payday,
        canWrite: true,
        month: december,
        ledgerMonths: [november, december],
        entries: () => MonthLedger(plannedExpenses: [dueRent]),
      );
      expect(request?.month, december);
      expect(request?.targets, [(kind: EntryKind.planned, id: rent.id)]);
    });

    test('항목 있는 달을 모을 때 이번 달은 오늘이 든 가계부 달이다', () async {
      final ledgers = FakeLedgerRepository([payday]);
      await useCasesAt(
        DateTime(2026, 11, 25, 9),
        ledgers: ledgers,
      ).backfillMonths(
        const MonthsBackfill(ledgerId: 'l1', months: [], startDay: 25),
      );
      expect(ledgers.recordedMonths.single.months, {december});
    });
  });

  group('한 달 나누기 바꾸기', () {
    const salary = ExpenseTemplate(
      id: 'template-salary',
      kind: EntryKind.fixedIncome,
      title: '월급',
      amount: 2000000,
      memberId: 'partner',
      dueDay: 25,
    );
    final calendar = Ledger(
      id: 'l1',
      name: '우리 가계부',
      ownerUid: 'me',
      months: {october, november, december},
    );

    PlannedExpense unpaid(
      ExpenseTemplate template,
      DateTime dueOn, {
      bool autoSettled = false,
      DateTime? paidOn,
    }) => PlannedExpense(
      id: template.id,
      categoryId: template.categoryId!,
      memberId: template.memberId,
      title: template.title,
      paymentMethodId: template.paymentMethodId!,
      dueOn: dueOn,
      paidOn: paidOn,
      autoSettled: autoSettled,
    );

    test('1~28 밖이면 쓰지 않고 입력 문제를 돌려준다', () async {
      final ledgers = FakeLedgerRepository([calendar]);
      final problem = await useCasesOf(ledgers: ledgers).setMonthStartDay(
        ledger: calendar,
        startDay: 29,
        uid: 'me',
        templates: () async => const [rent],
      );
      expect(problem, MonthStartDayProblem.outOfRange);
      expect(ledgers.monthStartDays, isEmpty);
    });

    test('지금과 같으면 가계부는 쓰지 않고 이번 달·다음 달 예정일 다시 정하기만 한다', () async {
      final ledgers = FakeLedgerRepository([calendar]);
      final entries = FakeEntriesRepository({
        november: MonthLedger(
          plannedExpenses: [unpaid(rent, DateTime(2026, 11, 25))],
        ),
      });
      final problem = await useCasesOf(ledgers: ledgers, entries: entries)
          .setMonthStartDay(
            ledger: calendar,
            startDay: 1,
            uid: 'me',
            templates: () async => const [rent],
          );
      expect(problem, isNull);
      expect(ledgers.monthStartDays, isEmpty);
      expect(entries.redated.map((r) => r.month), [october, november]);
      // 이미 그 기준의 예정일이라 바꾸지 않는다.
      expect(entries.redated.map((r) => r.changed), [0, 0]);
      expect(
        entries.monthOf(november).plannedExpenses.single.dueOn,
        DateTime(2026, 11, 25),
      );
    });

    test(
      '다음 달 다시 정하기가 실패하면 시작일은 그대로이고, 다시 저장하면 두 달 모두 새 예정일이 된 뒤 시작일을 쓴다',
      () async {
        final ledgers = FakeLedgerRepository([calendar]);
        final entries = FakeEntriesRepository({
          october: MonthLedger(
            plannedExpenses: [unpaid(rent, DateTime(2026, 10, 23))],
          ),
          november: MonthLedger(
            plannedExpenses: [unpaid(rent, DateTime(2026, 11, 25))],
          ),
        })..offlineRedateMonths.add(november);
        final useCases = useCasesOf(ledgers: ledgers, entries: entries);

        await expectLater(
          useCases.setMonthStartDay(
            ledger: calendar,
            startDay: 25,
            uid: 'me',
            templates: () async => const [rent],
          ),
          throwsA(isA<EntryWriteException>()),
        );
        // 예정일을 먼저 다시 정하므로 시작일은 아직 그대로이고, 이번 달만 바뀌고 다음 달은 옛 예정일이다.
        expect(ledgers.monthStartDays, isEmpty);
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 9, 25),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 11, 25),
        );

        // 연결이 돌아와 다시 저장한다. 시작일은 아직 1이다.
        entries.offlineRedateMonths.clear();
        final problem = await useCases.setMonthStartDay(
          ledger: calendar,
          startDay: 25,
          uid: 'me',
          templates: () async => const [rent],
        );

        expect(problem, isNull);
        // 두 달을 다 다시 정한 뒤에야 시작일을 쓴다.
        expect(ledgers.monthStartDays.single.startDay, 25);
        // 11월 가계부(10/23~11/24)의 매달 25일은 기간 첫날 10/23이고, 10월은 이미 새 예정일이라 그대로다.
        expect(
          entries.monthOf(october).plannedExpenses.single.dueOn,
          DateTime(2026, 9, 25),
        );
        expect(
          entries.monthOf(november).plannedExpenses.single.dueOn,
          DateTime(2026, 10, 23),
        );
        expect(entries.redated.map((r) => (r.month, r.changed)), [
          (october, 1),
          (october, 0),
          (november, 1),
        ]);
      },
    );

    test('이번 달·다음 달의 지급 전·받기 전 항목만 새 기준으로 다시 정하고, 완료·자동 완료·다른 달은 그대로다', () async {
      // testNow는 2026-10-15다. 월급날 25일이면 10/25(일)이 10/23(금)으로 당겨져 이번 달은 여전히 10월이다.
      final ledgers = FakeLedgerRepository([calendar]);
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          plannedExpenses: [
            // 달력대로 만든 예정일(10/25 일요일 → 10/23).
            unpaid(rent, DateTime(2026, 10, 23)),
            // 자동 완료한 뒤 사람이 완료를 끈 항목은 사람이 고른 상태라 건드리지 않는다.
            // 옛 규칙(토요일은 그대로)의 10/10이라, 다시 정하면 10/9(금)가 된다. 건드리지 않았으면 10/10으로 남는다.
            unpaid(phone, DateTime(2026, 10, 10), autoSettled: true),
          ],
          fixedIncomes: [
            FixedIncome(
              id: salary.id,
              memberId: salary.memberId,
              title: salary.title,
              amount: salary.amount!,
              dueOn: DateTime(2026, 10, 23),
              receivedOn: DateTime(2026, 10, 23),
            ),
          ],
        ),
        november: MonthLedger(
          plannedExpenses: [unpaid(rent, DateTime(2026, 11, 25))],
        ),
        december: MonthLedger(
          plannedExpenses: [unpaid(rent, DateTime(2026, 12, 24))],
        ),
      });

      final problem = await useCasesOf(ledgers: ledgers, entries: entries)
          .setMonthStartDay(
            ledger: calendar,
            startDay: 25,
            uid: 'me',
            templates: () async => const [rent, phone, salary],
          );

      expect(problem, isNull);
      expect(ledgers.monthStartDays.single.startDay, 25);
      expect(entries.redated.map((r) => r.month), [october, november]);
      // 10월 가계부(9/25~10/22)의 매달 25일은 9/25(금)이다.
      final octoberNow = entries.monthOf(october);
      expect(
        octoberNow.plannedExpenses.firstWhere((e) => e.id == rent.id).dueOn,
        DateTime(2026, 9, 25),
      );
      expect(
        octoberNow.plannedExpenses.firstWhere((e) => e.id == phone.id).dueOn,
        DateTime(2026, 10, 10),
      );
      // 받은 고정 수입은 그대로다.
      expect(octoberNow.fixedIncomes.single.dueOn, DateTime(2026, 10, 23));
      expect(octoberNow.fixedIncomes.single.receivedOn, DateTime(2026, 10, 23));
      // 11월 가계부(10/23~11/24)의 매달 25일은 기간 첫날 10/23이다.
      expect(
        entries.monthOf(november).plannedExpenses.single.dueOn,
        DateTime(2026, 10, 23),
      );
      // 다다음 달은 옮기지 않는다.
      expect(
        entries.monthOf(december).plannedExpenses.single.dueOn,
        DateTime(2026, 12, 24),
      );
    });

    test('연결이 없어 공휴일을 못 읽으면 아무것도 쓰지 않고 설정 쓰기의 오프라인으로 실패한다', () async {
      final ledgers = FakeLedgerRepository([calendar]);
      final entries = FakeEntriesRepository();
      final holidays = FakeHolidaysRepository()..offline = true;
      await expectLater(
        MonthUseCases(
          entries,
          ledgers,
          holidays,
          now: () => testNow,
        ).setMonthStartDay(
          ledger: calendar,
          startDay: 25,
          uid: 'me',
          templates: () async => const [rent],
        ),
        throwsA(
          isA<SettingsWriteException>().having(
            (e) => e.reason,
            'reason',
            SettingsWriteFailure.offline,
          ),
        ),
      );
      expect(ledgers.monthStartDays, isEmpty);
      expect(entries.redated, isEmpty);
    });
  });
}
