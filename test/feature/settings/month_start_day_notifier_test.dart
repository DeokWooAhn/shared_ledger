import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/expense_template.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/settings/month_start_day_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

void main() {
  const me = AuthUser(uid: 'me');
  const rent = ExpenseTemplate(
    id: 'rent',
    title: '관리비',
    amount: 100000,
    categoryId: 'c-living',
    paymentMethodId: 'p-account',
    memberId: 'owner',
    dueDay: 10,
  );

  test('저장 중에 시트를 닫았다 다시 열어도 저장 중으로 보이고, 두 번째 저장은 하지 않는다', () async {
    final hold = Completer<void>();
    final ledgers = FakeLedgerRepository([
      const Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me'),
    ]);
    final container = createContainer(
      auth: FakeAuthRepository(signedIn: me),
      ledgers: ledgers,
      entries: FakeEntriesRepository()..holdRedate = hold.future,
      templates: FakeTemplatesRepository(const [rent]),
    );
    await loadSignedInUser(container);
    container.listen(myLedgersProvider, (_, _) {});
    await container.read(myLedgersProvider.future);

    // 시트를 열고 25일로 저장한다. 예정일 다시 정하기에서 붙잡힌다.
    final sheet = container.listen(monthStartDayNotifierProvider, (_, _) {});
    final first = container
        .read(monthStartDayNotifierProvider.notifier)
        .save(25);
    await pumpEventQueue();
    expect(container.read(monthStartDayNotifierProvider).saving, isTrue);

    // 저장 중에 시트를 닫았다가 다시 열어 10일로 저장한다.
    sheet.close();
    await pumpEventQueue();
    container.listen(monthStartDayNotifierProvider, (_, _) {});
    expect(container.read(monthStartDayNotifierProvider).saving, isTrue);
    await container.read(monthStartDayNotifierProvider.notifier).save(10);

    hold.complete();
    await first;

    expect(ledgers.monthStartDays.map((write) => write.startDay), [25]);
  });
}
