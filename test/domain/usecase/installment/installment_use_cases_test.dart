import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/installment.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/repository/installments_repository.dart';
import 'package:shared_ledger/domain/usecase/installment/installment_use_cases.dart';
import 'package:shared_ledger/domain/usecase/installment/plan_installment_fill_use_case.dart';

import '../../../../testing/fakes.dart';
import '../../../../testing/provider_container.dart';

const october = YearMonth(2026, 10);
const november = YearMonth(2026, 11);
const december = YearMonth(2026, 12);

// 10월과 11월을 가진 가계부. 아직 10월에 항목이 없어 needsToRecord는 false다.
final mine = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  months: {october, november},
);

const fridge = EntryDraft(
  kind: EntryKind.extra,
  memberId: 'owner',
  amount: 1200000,
  title: '냉장고',
  paymentMethodId: 'p-card',
);

const saved = Installment(
  id: 'i1',
  title: '냉장고',
  amount: 1200000,
  months: 6,
  startMonth: october,
  paymentMethodId: 'p-card',
  memberId: 'owner',
);

InstallmentUseCases useCasesOf(FakeInstallmentsRepository installments) =>
    InstallmentUseCases(installments, now: () => testNow);

void main() {
  group('AddInstallmentUseCase', () {
    test('1회차 달과 가계부에 이미 있는 뒤 달에 회차 항목을 만든다', () async {
      final installments = FakeInstallmentsRepository();
      final entries = FakeEntriesRepository();
      installments.entries = entries;

      final problems = await useCasesOf(installments).addInstallment(
        ledger: mine,
        month: october,
        entry: fridge,
        months: 6,
        fee: 0,
        freeMonths: 0,
        paidByCard: true,
        uid: 'me',
      );

      expect(problems.entry, isEmpty);
      expect(problems.installment, isEmpty);
      expect(installments.added.single.months, [october, november]);
      expect(installments.installments.single.months, 6);
      expect(entries.monthOf(october).extraExpenses.single.amount, 200000);
      expect(entries.monthOf(november).extraExpenses.single.title, '냉장고 (2/6)');
      // 할부 기간 안이어도 가계부에 없는 달은 그달을 열 때 채운다.
      expect(entries.monthOf(december).extraExpenses, isEmpty);
    });

    test('할부 칸에 문제가 있으면 쓰지 않고 문제를 돌려준다', () async {
      final installments = FakeInstallmentsRepository();

      final problems = await useCasesOf(installments).addInstallment(
        ledger: mine,
        month: october,
        entry: fridge,
        months: 1,
        fee: 0,
        freeMonths: 0,
        paidByCard: true,
        uid: 'me',
      );

      expect(problems.installment, {InstallmentProblem.monthsInvalid});
      expect(installments.added, isEmpty);
    });

    test('신용카드가 아니면 쓰지 않는다', () async {
      final installments = FakeInstallmentsRepository();

      final problems = await useCasesOf(installments).addInstallment(
        ledger: mine,
        month: october,
        entry: fridge,
        months: 6,
        fee: 0,
        freeMonths: 0,
        paidByCard: false,
        uid: 'me',
      );

      expect(problems.installment, {InstallmentProblem.notCard});
      expect(installments.added, isEmpty);
    });

    test('항목 칸에 문제가 있어도 쓰지 않는다', () async {
      final installments = FakeInstallmentsRepository();

      final problems = await useCasesOf(installments).addInstallment(
        ledger: mine,
        month: october,
        entry: const EntryDraft(
          kind: EntryKind.extra,
          memberId: 'owner',
          amount: 1200000,
          title: '',
          paymentMethodId: 'p-card',
        ),
        months: 6,
        fee: 0,
        freeMonths: 0,
        paidByCard: true,
        uid: 'me',
      );

      expect(problems.entry, {EntryProblem.titleMissing});
      expect(installments.added, isEmpty);
    });

    test('저장소 실패는 그대로 던진다', () async {
      final installments = FakeInstallmentsRepository()..offline = true;

      await expectLater(
        useCasesOf(installments).addInstallment(
          ledger: mine,
          month: october,
          entry: fridge,
          months: 6,
          fee: 0,
          freeMonths: 0,
          paidByCard: true,
          uid: 'me',
        ),
        throwsA(isA<InstallmentWriteException>()),
      );
    });
  });

  group('FillMonthInstallmentsUseCase', () {
    test('그달에 없는 회차만 만든다', () async {
      final installments = FakeInstallmentsRepository([saved]);
      final entries = FakeEntriesRepository();
      installments.entries = entries;
      final fill = useCasesOf(installments).planInstallmentFill(
        ledger: mine,
        canWrite: true,
        month: october,
        ledgerMonths: const [october, november],
        entries: () => const MonthLedger(),
        installments: () => [saved],
      );

      expect(fill, isNotNull);
      final count = await useCasesOf(
        installments,
      ).fillMonthInstallments(fill!, uid: 'me');

      expect(count, 1);
      expect(entries.monthOf(october).extraExpenses.single.id, 'i1_1');
    });

    test('그사이 그만한 할부는 건너뛴다', () async {
      final installments = FakeInstallmentsRepository();
      installments.entries = FakeEntriesRepository();

      final count = await useCasesOf(installments).fillMonthInstallments(
        InstallmentFill(ledgerId: 'l1', month: october, installments: [saved]),
        uid: 'me',
      );

      expect(count, 0);
    });
  });

  group('PlanInstallmentFillUseCase', () {
    InstallmentFill? planOf({
      bool canWrite = true,
      YearMonth month = october,
      List<YearMonth>? ledgerMonths = const [october, november],
      MonthLedger ledger = const MonthLedger(),
      List<Installment>? installments = const [saved],
    }) => useCasesOf(FakeInstallmentsRepository()).planInstallmentFill(
      ledger: mine,
      canWrite: canWrite,
      month: month,
      ledgerMonths: ledgerMonths,
      entries: () => ledger,
      installments: () => installments,
    );

    test('채울 할부 목록은 밖에서 고칠 수 없다', () {
      // 공급자가 내놓고 ==로 견주는 값이라, 밖에서 고치면 요청과 hashCode가 같이 바뀐다.
      final fill = planOf();

      expect(fill, isNotNull);
      expect(() => fill!.installments.clear(), throwsUnsupportedError);
    });

    test('보기 전용은 채우지 않는다', () {
      expect(planOf(canWrite: false), isNull);
    });

    test('지난 달과 다음 달보다 먼 달은 채우지 않는다', () {
      // 테스트의 오늘은 2026-10-15라 이번 달은 10월이다.
      expect(planOf(month: const YearMonth(2026, 9)), isNull);
      expect(planOf(month: december), isNull);
    });

    test('홈·내역 탭이 오가지 않는 달은 채우지 않는다', () {
      expect(planOf(ledgerMonths: const [november]), isNull);
    });

    test('그달 할부를 아직 받지 못했으면 채우지 않는다', () {
      expect(planOf(installments: null), isNull);
    });

    test('그달에 이미 회차 항목이 있으면 채울 것이 없다', () {
      expect(
        planOf(
          ledger: const MonthLedger(
            extraExpenses: [
              ExtraExpense(
                id: 'i1_1',
                memberId: 'owner',
                title: '냉장고 (1/6)',
                paymentMethodId: 'p-card',
                amount: 200000,
              ),
            ],
          ),
        ),
        isNull,
      );
    });
  });

  group('StopInstallmentUseCase·ResumeInstallmentUseCase', () {
    test('그만하면 이 달과 뒤 달의 회차를 휴지통에 넣고, 앞의 달은 남긴다', () async {
      final installments = FakeInstallmentsRepository();
      final entries = FakeEntriesRepository();
      installments.entries = entries;
      await useCasesOf(installments).addInstallment(
        ledger: mine,
        month: october,
        entry: fridge,
        months: 6,
        fee: 0,
        freeMonths: 0,
        paidByCard: true,
        uid: 'me',
      );
      final installment = installments.installments.single;

      final trashed = await useCasesOf(installments).stopInstallment(
        ledger: mine,
        installment: installment,
        month: november,
        uid: 'me',
      );

      expect(trashed, [november]);
      expect(installments.installments, isEmpty);
      expect(entries.monthOf(october).extraExpenses, hasLength(1));
      expect(entries.monthOf(november).extraExpenses, isEmpty);
      expect(entries.monthOf(november).trashed, hasLength(1));

      await useCasesOf(installments).resumeInstallment(
        ledgerId: 'l1',
        installment: installment,
        months: trashed,
        uid: 'me',
      );

      expect(installments.installments, [installment]);
      expect(entries.monthOf(november).extraExpenses, hasLength(1));
    });

    test('달 목록을 아직 모으지 않은 옛 가계부에서도 뒤 달의 회차가 남지 않는다', () async {
      // months가 null이면 그달을 채워도 달 목록에 적히지 않아서(needsToRecord가 false),
      // 달 목록만 보고 그만하면 뒤 달의 회차 항목이 추가 지출로 남는다.
      const legacy = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
      final installments = FakeInstallmentsRepository([saved]);
      final entries = FakeEntriesRepository();
      installments.entries = entries;
      for (final month in [october, november, december]) {
        await useCasesOf(installments).fillMonthInstallments(
          InstallmentFill(
            ledgerId: 'l1',
            month: month,
            installments: const [saved],
          ),
          uid: 'me',
        );
      }
      expect(entries.monthOf(december).extraExpenses, hasLength(1));

      final trashed = await useCasesOf(installments).stopInstallment(
        ledger: legacy,
        installment: saved,
        month: october,
        uid: 'me',
      );

      expect(trashed, [october, november, december]);
      for (final month in [october, november, december]) {
        expect(entries.monthOf(month).extraExpenses, isEmpty, reason: '$month');
      }
    });

    test('없는 할부를 그만하면 notFound로 실패한다', () async {
      final installments = FakeInstallmentsRepository();

      await expectLater(
        useCasesOf(installments).stopInstallment(
          ledger: mine,
          installment: saved,
          month: october,
          uid: 'me',
        ),
        throwsA(isA<InstallmentWriteException>()),
      );
    });
  });

  test('가계부의 할부를 그 가계부로만 지켜본다', () async {
    final installments = FakeInstallmentsRepository([saved]);

    final list = await useCasesOf(installments).watchInstallments('l1').first;

    expect(list, [saved]);
    expect(installments.watched, ['l1']);
  });
}
