import '../model/ledger_entries.dart';
import '../model/month_ledger.dart';

/// 월 요약에서 누른 숫자나 확인할 일. 현금은 들어온 돈과 나간 돈을 함께 보여준다.
enum SummaryPart {
  cash,
  cashIn,
  cashOut,
  spending,
  saving,
  cardUsage,
  cardBills,
  unreceived,
  unpaid,
  unpriced,
}

/// 월 요약과 똑같은 항목·결제수단·분류를 기준으로 상세 내역을 고른다.
/// 신용카드로 쓴 고정 지출은 지급 전이어도 청구 예정액에 들어간다.
class SummaryEntries {
  const SummaryEntries(
    this._ledger, {
    required Set<String> cards,
    required Set<String> savings,
  }) : _cards = cards,
       _savings = savings;

  final MonthLedger _ledger;
  final Set<String> _cards;
  final Set<String> _savings;

  /// 금액 미정은 지급 전과 겹칠 수 있어 미정에만 넣는다.
  List<LedgerEntry> of(SummaryPart part) => switch (part) {
    SummaryPart.cash => [...of(SummaryPart.cashIn), ...of(SummaryPart.cashOut)],
    SummaryPart.cashIn => [
      ..._ledger.incomes,
      ..._ledger.fixedIncomes.where((e) => e.isReceived),
    ],
    SummaryPart.cashOut => [
      ..._ledger.plannedExpenses.where(
        (e) => e.isPaid && !_cards.contains(e.paymentMethodId),
      ),
      ..._ledger.extraExpenses.where(
        (e) => !_cards.contains(e.paymentMethodId),
      ),
      ..._ledger.cardBills,
    ],
    // 화면의 '지출'은 저축을 뺀 것이다(BudgetSummary.consumption).
    SummaryPart.spending => [
      ..._ledger.plannedExpenses.where((e) => !_savings.contains(e.categoryId)),
      ..._ledger.extraExpenses,
    ],
    SummaryPart.saving => [
      ..._ledger.plannedExpenses.where((e) => _savings.contains(e.categoryId)),
    ],
    SummaryPart.cardUsage => [
      ..._ledger.plannedExpenses.where(
        (e) => _cards.contains(e.paymentMethodId),
      ),
      ..._ledger.extraExpenses.where((e) => _cards.contains(e.paymentMethodId)),
    ],
    SummaryPart.cardBills => [..._ledger.cardBills],
    SummaryPart.unreceived => [
      ..._ledger.fixedIncomes.where((e) => !e.isReceived),
    ],
    SummaryPart.unpaid => [
      ..._ledger.plannedExpenses.where((e) => !e.isPaid && e.amount != null),
    ],
    SummaryPart.unpriced => [
      ..._ledger.plannedExpenses.where((e) => e.amount == null),
    ],
  };

  /// 홈의 확인할 일 순서. 한 항목은 한 곳에서만 센다.
  static const pending = [
    SummaryPart.unpriced,
    SummaryPart.unpaid,
    SummaryPart.unreceived,
  ];

  /// 금액을 입력하거나 입출금 여부를 확인해야 하는 건수.
  int get pendingCount => pending.fold(0, (n, part) => n + of(part).length);

  /// 상세 목록의 원 단위 합계. 현금만 들어온 돈에서 나간 돈을 뺀다.
  int total(SummaryPart part) => part == SummaryPart.cash
      ? total(SummaryPart.cashIn) - total(SummaryPart.cashOut)
      : of(part).fold<int>(0, (n, item) => n + (item.amount ?? 0));
}
