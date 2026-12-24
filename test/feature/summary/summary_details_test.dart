import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/core/widget/keep_all.dart';
import 'package:shared_ledger/domain/budget/month_summary.dart';
import 'package:shared_ledger/domain/budget/summary_entries.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/summary/summary_details.dart';

import '../../../testing/fakes.dart';

void main() {
  testWidgets('열린 상세는 재조회 중과 실패 시 이전 내역을 숨기고 복구되면 다시 보여 준다', (tester) async {
    const month = YearMonth(2026, 10);
    const ledger = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
    final data = AsyncData(
      MonthSummary.of(
        const MonthLedger(
          extraExpenses: [
            ExtraExpense(
              id: 'x1',
              memberId: 'owner',
              title: '간식',
              paymentMethodId: 'p-account',
              amount: 3000,
            ),
          ],
        ),
        categories: const [],
        paymentMethods: const [],
      ),
    );
    AsyncValue<MonthSummary> state = data;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authUserProvider.overrideWith(
            (_) => Stream.value(const AuthUser(uid: 'me')),
          ),
          currentLedgerProvider.overrideWithValue(ledger),
          thisLedgerMonthProvider.overrideWithValue(month),
          ledgerMonthsProvider.overrideWithValue(const [month]),
          monthSummaryProvider.overrideWith((_) => state),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SummaryDetails(
              part: SummaryPart.spending,
              ledgerId: ledger.id,
              uid: ledger.ownerUid,
              month: month,
              buildRow: (entry, _) => Text(entry.id),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SummaryDetails)),
    );
    final total = find.byKey(const Key('details-total'));
    expect(total, findsOneWidget);
    expect(find.text('x1'), findsOneWidget);

    Future<void> show(AsyncValue<MonthSummary> next) async {
      state = next;
      container.invalidate(monthSummaryProvider);
      await tester.pump();
      expect(find.byType(CloseButton), findsOneWidget);
      expect(find.textContaining(keepAll('· 지출')), findsOneWidget);
    }

    await show(const AsyncLoading());
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(total, findsNothing);
    expect(find.text('x1'), findsNothing);

    await show(AsyncError(const FakeFailure('watch'), StackTrace.current));
    final error = find.textContaining(keepAll('이 달 요약을 불러오지 못했어요.'));
    expect(error, findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(total, findsNothing);
    expect(find.text('x1'), findsNothing);

    await show(data);
    expect(error, findsNothing);
    expect(total, findsOneWidget);
    expect(find.text('x1'), findsOneWidget);
  });
}
