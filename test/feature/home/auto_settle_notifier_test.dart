import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/domain/usecase/month/plan_auto_settle_use_case.dart';
import 'package:shared_ledger/feature/home/auto_settle_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const october = YearMonth(2026, 10);

// testNow는 2026-10-15다.
final rent = PlannedExpense(
  id: 'rent',
  categoryId: 'c-spending',
  memberId: 'partner',
  title: '관리비',
  paymentMethodId: 'p-account',
  amount: 150000,
  dueOn: DateTime(2026, 10, 10),
);
final salary = FixedIncome(
  id: 'salary',
  memberId: 'owner',
  title: '월급',
  amount: 2000000,
  dueOn: DateTime(2026, 10, 25),
);

/// 10월에 예정일이 지난 관리비와 아직 오지 않은 월급이 있는 가짜 항목 저장소.
FakeEntriesRepository entriesWithDue() => FakeEntriesRepository({
  october: MonthLedger(plannedExpenses: [rent], fixedIncomes: [salary]),
});

/// 로그인하고 가계부 목록·그달 항목까지 받은 컨테이너. 홈 틀처럼 [autoSettleProvider]를 듣는다.
Future<ProviderContainer> ready({
  FakeEntriesRepository? entries,
  Ledger ledger = mine,
}) async {
  final container = createContainer(
    auth: FakeAuthRepository(signedIn: me),
    ledgers: FakeLedgerRepository([ledger]),
    entries: entries ?? entriesWithDue(),
  );
  await loadSignedInUser(container);
  container.listen(myLedgersProvider, (_, _) {});
  await container.read(myLedgersProvider.future);
  container
    ..listen(monthLedgerProvider, (_, _) {})
    ..listen(autoSettleProvider, (_, _) {});
  await selectedMonthLedger(container);
  return container;
}

/// 자동 완료할 것을 꺼낸다. 없으면 그 테스트의 전제가 깨진 것이라 바로 실패한다.
AutoSettle requestOf(ProviderContainer container) {
  final request = container.read(autoSettleProvider);
  if (request == null) fail('예정일이 지난 항목이 있어 자동 완료할 것이 있어야 한다');
  return request;
}

void main() {
  group('자동 완료할 것(autoSettleProvider)', () {
    test('보고 있는 달에서 예정일이 지난 항목만 낸다', () async {
      final container = await ready();

      expect(
        container.read(autoSettleProvider),
        AutoSettle(
          ledgerId: 'l1',
          month: october,
          targets: const [(kind: EntryKind.planned, id: 'rent')],
        ),
      );
    });

    test('보기 전용은 자동 완료하지 않는다(규칙이 막는다)', () async {
      final container = await ready(
        ledger: const Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'partner-uid',
          roles: {'me': MemberRole.viewer},
        ),
      );

      expect(container.read(autoSettleProvider), isNull);
    });

    test('달 목록에 없는 달은 보기만 해서는 건드리지 않는다', () async {
      final container = await ready(
        ledger: Ledger(
          id: 'l1',
          name: '우리 가계부',
          ownerUid: 'me',
          months: {const YearMonth(2026, 9)},
        ),
      );
      container.read(selectedMonthProvider.notifier).select(october);
      await selectedMonthLedger(container);

      expect(container.read(autoSettleProvider), isNull);
    });
  });

  group('자동 완료(AutoSettleNotifier)', () {
    test('공급자 값이 바뀌면 홈 틀처럼 한 번 불러 예정일로 완료하고, 다 하면 할 것이 없어진다', () async {
      final entries = FakeEntriesRepository();
      final container = await ready(entries: entries);
      final states = recordStates(container, autoSettleNotifierProvider);
      // 홈 틀(home_shell.dart)처럼 값이 바뀔 때 Notifier로 넘긴다.
      container.listen(autoSettleProvider, (_, request) {
        if (request == null) return;
        container.read(autoSettleNotifierProvider.notifier).settle(request);
      });
      expect(container.read(autoSettleProvider), isNull);

      entries.put(
        october,
        MonthLedger(plannedExpenses: [rent], fixedIncomes: [salary]),
      );
      await selectedMonthLedger(container);
      await pumpEventQueue();

      expect(entries.autoSettled, hasLength(1));
      expect(entries.autoSettled.single.uid, 'me');
      expect(entries.autoSettled.single.targets, [
        (kind: EntryKind.planned, id: 'rent'),
      ]);
      expect(states, [true, false]);
      final paid = entries.monthOf(october).plannedExpenses.single;
      expect(paid.paidOn, DateTime(2026, 10, 10));
      expect(paid.autoSettled, isTrue);
      expect(container.read(autoSettleProvider), isNull);
    });

    test('완료하는 중에 같은 요청으로 다시 불러도 한 번만 한다', () async {
      final entries = entriesWithDue();
      final container = await ready(entries: entries);
      recordStates(container, autoSettleNotifierProvider);
      final request = requestOf(container);
      final notifier = container.read(autoSettleNotifierProvider.notifier);

      await Future.wait([notifier.settle(request), notifier.settle(request)]);

      expect(entries.autoSettled, hasLength(1));
    });

    test('오프라인이면 알리지 않고 상태를 풀며, 다음에 다시 할 수 있다', () async {
      final entries = entriesWithDue()..offline = true;
      final container = await ready(entries: entries);
      final states = recordStates(container, autoSettleNotifierProvider);
      final request = requestOf(container);
      final notifier = container.read(autoSettleNotifierProvider.notifier);

      await notifier.settle(request);

      expect(states, [true, false]);
      expect(entries.monthOf(october).plannedExpenses.single.isPaid, isFalse);
      expect(container.read(autoSettleProvider), request);

      entries.offline = false;
      await notifier.settle(request);
      expect(entries.monthOf(october).plannedExpenses.single.isPaid, isTrue);
    });

    test('완료하는 중에 같은 요청이 다시 왔는데 이번 것이 실패하면 버리지 않고 한 번 더 한다', () async {
      final entries = entriesWithDue()..offline = true;
      final container = await ready(entries: entries);
      recordStates(container, autoSettleNotifierProvider);
      final request = requestOf(container);
      final notifier = container.read(autoSettleNotifierProvider.notifier);

      // 오프라인에서 시작한 쓰기가 끝나기 전에 연결이 돌아오고 앱으로 돌아와 같은 요청이 온다.
      final first = notifier.settle(request);
      entries.offline = false;
      await notifier.settle(request);
      await first;

      expect(entries.autoSettled, hasLength(1));
      expect(entries.monthOf(october).plannedExpenses.single.isPaid, isTrue);
    });

    test('다시 해도 실패하면 두 번에서 멈추고 상태를 푼다', () async {
      final entries = entriesWithDue()..offline = true;
      final container = await ready(entries: entries);
      final states = recordStates(container, autoSettleNotifierProvider);
      final request = requestOf(container);
      final notifier = container.read(autoSettleNotifierProvider.notifier);

      final first = notifier.settle(request);
      await notifier.settle(request);
      await first;

      expect(entries.autoSettleCalls, 2);
      expect(states, [true, false]);
      expect(entries.monthOf(october).plannedExpenses.single.isPaid, isFalse);
    });

    test('기다리던 요청은 이어서 하기 직전에 다시 물어, 그사이 할 수 없게 됐으면 하지 않는다', () async {
      final entries = entriesWithDue()..offline = true;
      final container = await ready(entries: entries);
      recordStates(container, autoSettleNotifierProvider);
      final request = requestOf(container);
      final notifier = container.read(autoSettleNotifierProvider.notifier);
      // 앱으로 돌아와 같은 요청이 왔지만, 첫 쓰기가 끝나기 전에 다시 앱을 내렸다.
      var foreground = true;

      final first = notifier.settle(request);
      entries.offline = false;
      final again = notifier.settle(request, canRun: () => foreground);
      foreground = false;
      await Future.wait([first, again]);

      expect(entries.autoSettleCalls, 1);
      expect(entries.monthOf(october).plannedExpenses.single.isPaid, isFalse);
    });

    test('예상 못 한 오류도 밖으로 내보내지 않고 상태를 푼다', () async {
      final entries = entriesWithDue()..failNextWrite = true;
      final container = await ready(entries: entries);
      final states = recordStates(container, autoSettleNotifierProvider);

      await expectLater(
        container
            .read(autoSettleNotifierProvider.notifier)
            .settle(requestOf(container)),
        completes,
      );

      expect(states, [true, false]);
      expect(entries.autoSettled, isEmpty);
    });
  });
}
