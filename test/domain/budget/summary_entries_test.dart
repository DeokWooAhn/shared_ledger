import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/budget/month_summary.dart';
import 'package:shared_ledger/domain/budget/summary_entries.dart';
import 'package:shared_ledger/domain/model/category.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/payment_method.dart';

void main() {
  final day = DateTime(2026, 10, 15);
  PlannedExpense planned(
    String id,
    int? amount, {
    bool paid = false,
    bool card = false,
  }) => PlannedExpense(
    id: id,
    categoryId: 'save',
    memberId: 'owner',
    title: id,
    paymentMethodId: card ? 'credit' : 'bank',
    amount: amount,
    paidOn: paid ? day : null,
  );
  final summary = MonthSummary.of(
    MonthLedger(
      incomes: const [
        Income(id: 'bonus', memberId: 'owner', title: '성과급', amount: 10),
      ],
      fixedIncomes: [
        FixedIncome(
          id: 'salary',
          memberId: 'owner',
          title: '월급',
          amount: 100,
          receivedOn: day,
        ),
        const FixedIncome(
          id: 'later',
          memberId: 'partner',
          title: '다음 급여',
          amount: 200,
        ),
      ],
      plannedExpenses: [
        planned('paid', 20, paid: true),
        planned('unpaid', 30),
        planned('zero', 0),
        planned('unknown', null),
        planned('old', null, paid: true),
        planned('planned-card', 40, card: true),
      ],
      extraExpenses: const [
        ExtraExpense(
          id: 'meal',
          memberId: 'owner',
          title: '식사',
          amount: 12,
          paymentMethodId: 'bank',
        ),
        ExtraExpense(
          id: 'coffee',
          memberId: 'owner',
          title: '커피',
          amount: 13,
          paymentMethodId: 'credit',
        ),
      ],
      cardBills: const [
        CardBill(id: 'bill', memberId: 'partner', cardId: 'credit', amount: 14),
      ],
    ),
    categories: const [Category(id: 'save', name: '저축', countsAsSaving: true)],
    paymentMethods: const [
      PaymentMethod(
        id: 'credit',
        name: '신용카드',
        kind: PaymentKind.card,
        hidden: true,
      ),
    ],
  );
  List<String> ids(SummaryPart part) =>
      summary.entries.of(part).map((e) => e.id).toList();

  test('현금 상세에서 지급 전과 신용카드 사용을 제외하고 출금된 대금을 센다', () {
    expect(ids(SummaryPart.cashIn), unorderedEquals(['salary', 'bonus']));
    expect(
      ids(SummaryPart.cashOut),
      unorderedEquals(['paid', 'old', 'meal', 'bill']),
    );
    expect(
      ids(SummaryPart.cardUsage),
      unorderedEquals(['planned-card', 'coffee']),
    );
    expect(ids(SummaryPart.cardBills), ['bill']);
  });

  test('미정은 이미 완료했어도 포함하고 미지급 건수에서 중복으로 세지 않는다', () {
    expect(ids(SummaryPart.unpriced), ['unknown', 'old']);
    expect(ids(SummaryPart.unpaid), ['unpaid', 'zero', 'planned-card']);
    expect(ids(SummaryPart.unreceived), ['later']);
    expect(summary.entries.pendingCount, 6);
  });

  test('상세 목록별 원 단위 합계가 월 요약의 각 숫자와 같다', () {
    final totals = summary.totals;
    for (final (part, expected) in [
      (SummaryPart.cashIn, totals.cashIn),
      (SummaryPart.cashOut, totals.cashOut),
      (SummaryPart.spending, totals.consumption),
      (SummaryPart.saving, totals.saving),
      (SummaryPart.cardUsage, totals.cardUsage),
      (SummaryPart.cardBills, totals.cardBillTotal),
    ]) {
      expect(summary.entries.total(part), expected, reason: part.name);
    }
    expect(summary.entries.total(SummaryPart.cash), totals.remainingCash);
  });
}
