import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/installment.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/year_month.dart';

const december = YearMonth(2026, 12);

Installment installmentOf({
  int amount = 1200000,
  int months = 6,
  int fee = 0,
  int freeMonths = 0,
  YearMonth startMonth = december,
}) => Installment(
  id: 'i1',
  title: '냉장고',
  amount: amount,
  months: months,
  startMonth: startMonth,
  paymentMethodId: 'p-card',
  memberId: 'owner',
  fee: fee,
  freeMonths: freeMonths,
);

void main() {
  group('회차별 금액', () {
    test('무이자는 총금액을 개월 수로 똑같이 나눈다', () {
      expect(installmentRoundAmounts(amount: 1200000, months: 6), [
        200000,
        200000,
        200000,
        200000,
        200000,
        200000,
      ]);
    });

    test('나누어떨어지지 않는 원은 1회차에 몰아 준다', () {
      final amounts = installmentRoundAmounts(amount: 100000, months: 3);

      expect(amounts, [33334, 33333, 33333]);
      expect(amounts.reduce((a, b) => a + b), 100000);
    });

    test('유이자는 수수료를 모든 회차에 똑같이 나눠 붙인다', () {
      expect(installmentRoundAmounts(amount: 1200000, months: 6, fee: 30000), [
        205000,
        205000,
        205000,
        205000,
        205000,
        205000,
      ]);
    });

    test('부분 무이자는 앞의 무이자 회차를 빼고 나머지 회차에만 수수료를 붙인다', () {
      expect(
        installmentRoundAmounts(
          amount: 1200000,
          months: 6,
          fee: 30000,
          freeMonths: 2,
        ),
        // 수수료 30,000원을 유이자 4회차에 7,500원씩 나눈다.
        [200000, 200000, 207500, 207500, 207500, 207500],
      );
    });

    test('수수료의 남는 원은 수수료가 처음 붙는 회차에 몰아 준다', () {
      final amounts = installmentRoundAmounts(
        amount: 1200000,
        months: 6,
        fee: 10000,
        freeMonths: 2,
      );

      // 10,000원을 4회차에 나누면 2,500원씩 딱 떨어지므로 1원짜리 나머지를 만드는 값으로 다시 본다.
      expect(amounts, [200000, 200000, 202500, 202500, 202500, 202500]);
      final odd = installmentRoundAmounts(
        amount: 1200000,
        months: 6,
        fee: 10001,
        freeMonths: 2,
      );
      expect(odd, [200000, 200000, 202501, 202500, 202500, 202500]);
      expect(odd.reduce((a, b) => a + b), 1200000 + 10001);
    });

    test('합계는 늘 총금액 + 수수료와 같다', () {
      for (final (amount, months, fee, free) in [
        (1000000, 7, 0, 0),
        (999999, 36, 12345, 0),
        (1, 2, 0, 0),
        (0, 12, 0, 0),
        (123457, 11, 7, 5),
      ]) {
        final amounts = installmentRoundAmounts(
          amount: amount,
          months: months,
          fee: fee,
          freeMonths: free,
        );

        expect(amounts.length, months);
        expect(
          amounts.reduce((a, b) => a + b),
          amount + fee,
          reason: '$amount',
        );
      }
    });

    test('무이자 회차가 할부 개월 수 이상이면 수수료를 붙일 회차가 없어 무이자로 본다', () {
      expect(
        installmentRoundAmounts(
          amount: 600000,
          months: 3,
          fee: 30000,
          freeMonths: 3,
        ),
        [200000, 200000, 200000],
      );
    });

    test('금액이 같은 이웃 회차끼리 묶는다', () {
      expect(installmentRoundRanges([200000, 200000, 207500, 207500]), [
        (from: 1, to: 2, amount: 200000),
        (from: 3, to: 4, amount: 207500),
      ]);
      expect(installmentRoundRanges(const []), isEmpty);
    });
  });

  group('회차와 달', () {
    test('1회차는 산 달이고 그 뒤로 한 달씩 간다', () {
      final installment = installmentOf(months: 3);

      expect(installment.monthOfRound(1), december);
      expect(installment.monthOfRound(2), const YearMonth(2027, 1));
      expect(installment.monthOfRound(3), const YearMonth(2027, 2));
      expect(installment.lastMonth, const YearMonth(2027, 2));
    });

    test('할부 기간 밖의 달은 회차가 없다', () {
      final installment = installmentOf(months: 3);

      expect(installment.roundOf(const YearMonth(2026, 11)), isNull);
      expect(installment.roundOf(december), 1);
      expect(installment.roundOf(const YearMonth(2027, 2)), 3);
      expect(installment.roundOf(const YearMonth(2027, 3)), isNull);
    });

    test('회차마다 문서 id와 제목이 정해져 있다', () {
      final installment = installmentOf(months: 12);

      expect(installment.entryIdOfRound(3), 'i1_3');
      expect(installment.titleOfRound(3), '냉장고 (3/12)');
    });

    test('그달에 만들 항목은 그 회차 금액의 추가 지출이다', () {
      final installment = installmentOf(
        amount: 1200000,
        months: 6,
        fee: 30000,
        freeMonths: 2,
      );

      final draft = installment.draftFor(const YearMonth(2027, 2));

      expect(draft, isNotNull);
      expect(draft!.kind, EntryKind.extra);
      expect(draft.amount, 207500);
      expect(draft.title, '냉장고 (3/6)');
      expect(draft.paymentMethodId, 'p-card');
      expect(draft.memberId, 'owner');
      expect(installment.draftFor(const YearMonth(2027, 7)), isNull);
    });

    test('그달에 회차 항목이 없는 할부만 고른다', () {
      final fridge = installmentOf(months: 3);
      final sofa = Installment(
        id: 'i2',
        title: '소파',
        amount: 600000,
        months: 3,
        startMonth: december,
        paymentMethodId: 'p-card',
        memberId: 'partner',
      );

      // 휴지통에 넣은 회차도 있는 것으로 보고 다시 만들지 않는다.
      expect(installmentsMissingIn(december, [fridge, sofa], {'i1_1'}), [sofa]);
      // 기간이 지난 달에는 만들지 않는다.
      expect(
        installmentsMissingIn(const YearMonth(2027, 5), [fridge, sofa], {}),
        isEmpty,
      );
    });

    test('그만할 때는 가계부 달 목록과 상관없이 남은 회차의 달을 모두 돌려준다', () {
      // 달 목록을 아직 모으지 않은 옛 가계부에서도 뒤 달의 회차가 남지 않아야 한다.
      expect(
        installmentMonthsLeft(startMonth: december, months: 3, from: december),
        [december, const YearMonth(2027, 1), const YearMonth(2027, 2)],
      );
      expect(
        installmentMonthsLeft(
          startMonth: december,
          months: 3,
          from: const YearMonth(2027, 1),
        ),
        [const YearMonth(2027, 1), const YearMonth(2027, 2)],
      );
      // 할부 기간 밖에서 그만하면 손댈 달이 없다.
      expect(
        installmentMonthsLeft(
          startMonth: december,
          months: 3,
          from: const YearMonth(2027, 3),
        ),
        isEmpty,
      );
    });

    test('더할 때 바로 만들 달은 1회차 달과 가계부에 이미 있는 뒤 달이다', () {
      expect(
        installmentMonthsFrom(
          startMonth: december,
          months: 3,
          from: december,
          // 할부 기간 밖(2026-11, 2027-04)과 앞의 달은 빠진다.
          ledgerMonths: const [
            YearMonth(2026, 11),
            YearMonth(2027, 1),
            YearMonth(2027, 4),
          ],
        ),
        [december, const YearMonth(2027, 1)],
      );
    });
  });

  group('할부 입력 검사', () {
    Set<InstallmentProblem> problemsOf({
      int? months = 6,
      int fee = 0,
      int freeMonths = 0,
      bool paidByCard = true,
    }) => installmentProblemsOf(
      months: months,
      fee: fee,
      freeMonths: freeMonths,
      paidByCard: paidByCard,
    );

    test('문제가 없으면 빈 집합이다', () {
      expect(problemsOf(), isEmpty);
      expect(problemsOf(months: 2), isEmpty);
      expect(problemsOf(months: 36), isEmpty);
      expect(problemsOf(fee: 30000, freeMonths: 5), isEmpty);
    });

    test('할부 개월 수는 2~36개월이어야 한다', () {
      expect(problemsOf(months: null), {InstallmentProblem.monthsInvalid});
      expect(problemsOf(months: 1), {InstallmentProblem.monthsInvalid});
      expect(problemsOf(months: 37), {InstallmentProblem.monthsInvalid});
    });

    test('수수료가 있으면 무이자 회차는 할부 개월 수보다 적어야 한다', () {
      expect(problemsOf(fee: 30000, freeMonths: 6), {
        InstallmentProblem.freeMonthsInvalid,
      });
      // 수수료가 없으면 무이자 회차 수는 따지지 않는다.
      expect(problemsOf(freeMonths: 6), isEmpty);
      expect(problemsOf(freeMonths: -1), {
        InstallmentProblem.freeMonthsInvalid,
      });
      expect(problemsOf(fee: -1), {InstallmentProblem.feeNegative});
    });

    test('회차 표시까지 붙인 제목이 40자를 넘으면 막는다', () {
      // 그달 항목 제목은 '냉장고 (3/6)'이라, 내용만 40자 안이어도 회차가 붙으면 규칙이 거부한다.
      final ok = '가' * (entryTitleMaxLength - ' (12/12)'.length);
      expect(
        installmentProblemsOf(
          months: 12,
          fee: 0,
          freeMonths: 0,
          paidByCard: true,
          title: ok,
        ),
        isEmpty,
      );
      expect(
        installmentProblemsOf(
          months: 12,
          fee: 0,
          freeMonths: 0,
          paidByCard: true,
          title: '$ok가',
        ),
        {InstallmentProblem.titleTooLongWithRound},
      );
      // 마지막 회차가 가장 길다. 1회차만 보면 놓친다.
      expect(installmentRoundTitleLength('가' * 33, 12), 41);
    });

    test('수수료가 없으면 무이자 회차 수를 0으로 맞춰 저장한다', () {
      // 수수료 칸을 지우면 무이자 회차 칸이 숨지만 옛 값은 그대로 실려 온다.
      // 규칙은 freeMonths < months만 받으므로 그대로 두면 쓰기가 거부된다.
      final draft = installmentDraftFor(
        const EntryDraft(
          kind: EntryKind.extra,
          memberId: 'owner',
          amount: 600000,
          title: '소파',
          paymentMethodId: 'p-card',
        ),
        startMonth: december,
        months: 3,
        fee: 0,
        freeMonths: 5,
      );

      expect(draft.freeMonths, 0);
    });

    test('신용카드가 아니면 할부로 적을 수 없다', () {
      expect(problemsOf(paidByCard: false), {InstallmentProblem.notCard});
    });

    test('항목 칸과 할부 칸의 문제를 따로 돌려준다', () {
      final problems = installmentEntryProblemsOf(
        const EntryDraft(
          kind: EntryKind.extra,
          memberId: 'owner',
          amount: 1200000,
          title: '',
          paymentMethodId: 'p-card',
        ),
        months: 1,
        fee: 0,
        freeMonths: 0,
        paidByCard: true,
      );

      expect(problems.entry, {EntryProblem.titleMissing});
      expect(problems.installment, {InstallmentProblem.monthsInvalid});
    });

    test('추가 지출과 할부 칸으로 저장할 할부 값을 만든다', () {
      final draft = installmentDraftFor(
        const EntryDraft(
          kind: EntryKind.extra,
          memberId: 'partner',
          amount: 1200000,
          title: '  냉장고 ',
          paymentMethodId: 'p-card',
        ),
        startMonth: december,
        months: 6,
        fee: 30000,
        freeMonths: 2,
      );

      expect(draft.title, '냉장고');
      expect(draft.amount, 1200000);
      expect(draft.months, 6);
      expect(draft.startMonth, december);
      expect(draft.paymentMethodId, 'p-card');
      expect(draft.memberId, 'partner');
      expect(draft.fee, 30000);
      expect(draft.freeMonths, 2);
    });
  });
}
