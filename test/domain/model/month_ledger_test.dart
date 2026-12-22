import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/trashed_entry.dart';

/// 예정일이 [dueOn]인 지급 전 고정 지출.
PlannedExpense plannedDue(
  String id,
  DateTime? dueOn, {
  DateTime? paidOn,
  int? amount = 150000,
  bool autoSettled = false,
}) => PlannedExpense(
  id: id,
  categoryId: 'c-living',
  memberId: 'owner',
  title: '관리비',
  paymentMethodId: 'p-account',
  amount: amount,
  paidOn: paidOn,
  dueOn: dueOn,
  autoSettled: autoSettled,
);

/// 예정일이 [dueOn]인 받기 전 고정 수입.
FixedIncome incomeDue(
  String id,
  DateTime? dueOn, {
  DateTime? receivedOn,
  bool autoSettled = false,
}) => FixedIncome(
  id: id,
  memberId: 'partner',
  title: '월급',
  amount: 2000000,
  receivedOn: receivedOn,
  dueOn: dueOn,
  autoSettled: autoSettled,
);

void main() {
  // 오늘은 10월 15일 오후. 예정일은 시각 없이 날짜만 있다.
  final today = DateTime(2026, 10, 15, 21, 30);

  group('예정일 자동 완료 대상(autoSettleTargets)', () {
    test('예정일이 오늘이거나 지난 지급 전·받기 전 항목이 대상이고, 내일은 아니다', () {
      final month = MonthLedger(
        plannedExpenses: [
          plannedDue('today', DateTime(2026, 10, 15)),
          plannedDue('past', DateTime(2026, 10, 1)),
          plannedDue('tomorrow', DateTime(2026, 10, 16)),
        ],
        fixedIncomes: [
          incomeDue('salary-today', DateTime(2026, 10, 15)),
          incomeDue('salary-tomorrow', DateTime(2026, 10, 16)),
        ],
      );

      expect(autoSettleTargets(month, today).map((e) => (e.kind, e.id)), [
        (EntryKind.fixedIncome, 'salary-today'),
        (EntryKind.planned, 'today'),
        (EntryKind.planned, 'past'),
      ]);
    });

    test('예정일이 지나도 금액 미정은 남기고 직접 입력한 0원은 자동 완료한다', () {
      final due = DateTime(2026, 10, 10);
      final month = MonthLedger(
        plannedExpenses: [
          plannedDue('unknown', due, amount: null),
          plannedDue('zero', due, amount: 0),
        ],
      );

      expect(autoSettleTargets(month, today).map((e) => e.id), ['zero']);
      // 자동 완료 대상에서 빠져도 가계부 시작일을 바꾸면 예정일은 다시 맞춘다.
      expect(redatesFixed(month.plannedExpenses.first, today), isTrue);
    });

    test('오늘 0시여도 예정일 당일은 대상이다(시각은 보지 않는다)', () {
      final month = MonthLedger(
        plannedExpenses: [plannedDue('today', DateTime(2026, 10, 15))],
      );

      expect(autoSettleTargets(month, DateTime(2026, 10, 15)), hasLength(1));
      expect(autoSettleTargets(month, DateTime(2026, 10, 14, 23, 59)), isEmpty);
    });

    test('이미 지급·받음 완료한 항목은 빠진다', () {
      final month = MonthLedger(
        plannedExpenses: [
          plannedDue(
            'paid',
            DateTime(2026, 10, 10),
            paidOn: DateTime(2026, 10, 9),
          ),
        ],
        fixedIncomes: [
          incomeDue(
            'received',
            DateTime(2026, 10, 10),
            receivedOn: DateTime(2026, 10, 10),
          ),
        ],
      );

      expect(autoSettleTargets(month, today), isEmpty);
    });

    test('한 번 자동 완료한 뒤 사람이 완료를 끈 항목은 다시 대상이 되지 않는다', () {
      final month = MonthLedger(
        plannedExpenses: [
          plannedDue('reopened', DateTime(2026, 10, 10), autoSettled: true),
        ],
        fixedIncomes: [
          incomeDue(
            'reopened-income',
            DateTime(2026, 10, 10),
            autoSettled: true,
          ),
        ],
      );

      expect(autoSettleTargets(month, today), isEmpty);
    });

    test('예정일이 없는 옛 고정 지출은 빠진다', () {
      final month = MonthLedger(plannedExpenses: [plannedDue('legacy', null)]);

      expect(autoSettleTargets(month, today), isEmpty);
    });

    test('휴지통에 넣은 항목은 빠진다', () {
      final month = MonthLedger(
        trashed: [
          TrashedEntry(entry: plannedDue('trashed', DateTime(2026, 10, 10))),
          TrashedEntry(
            entry: incomeDue('trashed-income', DateTime(2026, 10, 10)),
          ),
        ],
      );

      expect(autoSettleTargets(month, today), isEmpty);
    });

    test('고정 지출·고정 수입이 아닌 항목은 자동 완료하지 않는다', () {
      const others = <LedgerEntry>[
        Income(id: 'i', memberId: 'owner', title: '용돈', amount: 1000),
        ExtraExpense(
          id: 'e',
          memberId: 'owner',
          title: '장보기',
          paymentMethodId: 'p',
          amount: 1000,
        ),
        CardBill(id: 'c', memberId: 'owner', cardId: 'card', amount: 1000),
      ];

      for (final entry in others) {
        expect(autoSettlesOn(entry, today), isFalse, reason: '${entry.kind}');
      }
    });
  });
}
