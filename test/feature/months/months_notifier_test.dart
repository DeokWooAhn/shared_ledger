import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/months/months_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const october = YearMonth(2026, 10);
const december = YearMonth(2026, 12);
const rent = ExpenseTemplate(
  id: 'rent',
  title: '관리비',
  amount: 150000,
  categoryId: 'c-living',
  paymentMethodId: 'p-account',
  memberId: 'owner',
  dueDay: 25,
);

void main() {
  group('달 고르기에서 새 달 추가', () {
    test('월급날 25일 가계부에 12월을 더하면 매달 25일 예정일을 그 기간의 11/25로 채운다', () async {
      // testNow는 2026-10-15다. 12월 가계부는 11/25(수)~12/24다.
      final entries = FakeEntriesRepository();
      final container = createContainer(
        auth: FakeAuthRepository(signedIn: const AuthUser(uid: 'me')),
        ledgers: FakeLedgerRepository([
          Ledger(
            id: 'l1',
            name: '우리 가계부',
            ownerUid: 'me',
            months: {october},
            monthStartDay: 25,
          ),
        ]),
        entries: entries,
        templates: FakeTemplatesRepository(const [rent]),
      );
      await loadSignedInUser(container);
      container.listen(myLedgersProvider, (_, _) {});
      await container.read(myLedgersProvider.future);
      recordStates(container, monthsNotifierProvider);

      final added = await container
          .read(monthsNotifierProvider.notifier)
          .add(december);

      expect(added, isTrue);
      expect(entries.filledStartDays, [25]);
      expect(
        entries.monthOf(december).plannedExpenses.single.dueOn,
        DateTime(2026, 11, 25),
      );
    });
  });
}
