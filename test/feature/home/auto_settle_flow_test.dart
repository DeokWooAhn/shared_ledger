import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/app.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/core/providers/repositories.dart';
import 'package:shared_ledger/di.dart' show themeModeOverrides;
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/ledger_entries.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';
import 'package:shared_ledger/domain/model/year_month.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/feature/settings/member_photo_sheet.dart';
import 'package:shared_ledger/feature/settings/trash_screen.dart';

import '../../../testing/app.dart';
import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

// 예정일 자동 완료를 언제 부르는지(홈 틀의 _AutoSettleGate) 앱 전체로 본다. testNow는 2026-10-15다.

const me = AuthUser(uid: 'me');
// 달 목록을 아직 모으지 않은 가계부라 어느 달이든 홈·내역 탭이 오가는 달로 본다.
const mine = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');
const october = YearMonth(2026, 10);
const september = YearMonth(2026, 9);

/// [dueOn]이 예정일인 아직 지급 전 관리비.
PlannedExpense rentDueOn(DateTime dueOn) => PlannedExpense(
  id: 'rent',
  categoryId: 'c-spending',
  memberId: 'partner',
  title: '관리비',
  paymentMethodId: 'p-account',
  amount: 150000,
  dueOn: dueOn,
);

/// [month]의 관리비 지금 값.
PlannedExpense rentOf(FakeEntriesRepository entries, YearMonth month) =>
    entries.monthOf(month).plannedExpenses.single;

Future<void> pumpHome(WidgetTester tester, FakeEntriesRepository entries) =>
    pumpApp(
      tester,
      auth: FakeAuthRepository(signedIn: me),
      ledgers: FakeLedgerRepository([mine]),
      entries: entries,
    );

/// [pumpApp]과 같지만 '지금'을 [now]로 그때그때 읽는다. 앱을 내려 둔 사이 날짜가 바뀌는 것을 흉내 낸다.
Future<void> pumpHomeWithClock(
  WidgetTester tester,
  FakeEntriesRepository entries, {
  required DateTime Function() now,
}) async {
  tester.view.physicalSize = phoneSize * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
  final ledgers = FakeLedgerRepository([mine]);
  final fakes = linkActivity(ledgers: ledgers, entries: entries);
  final themeOverrides = await themeModeOverrides(
    repository: FakeThemeModeRepository(),
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: noRetry,
      overrides: [
        ...themeOverrides,
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(signedIn: me),
        ),
        ledgerRepositoryProvider.overrideWithValue(ledgers),
        settingsRepositoryProvider.overrideWithValue(fakes.settings),
        memberPhotoRepositoryProvider.overrideWithValue(fakes.memberPhotos),
        memberPhotoPickerProvider.overrideWithValue(FakeMemberPhotoPicker()),
        entriesRepositoryProvider.overrideWithValue(fakes.entries),
        entryPreferencesRepositoryProvider.overrideWithValue(
          FakeEntryPreferencesRepository(),
        ),
        templatesRepositoryProvider.overrideWithValue(fakes.templates),
        installmentsRepositoryProvider.overrideWithValue(fakes.installments),
        activityRepositoryProvider.overrideWithValue(fakes.activity),
        holidaysRepositoryProvider.overrideWithValue(FakeHolidaysRepository()),
        pushRepositoryProvider.overrideWithValue(FakePushRepository()),
        notificationsRepositoryProvider.overrideWithValue(
          FakeNotificationsRepository(),
        ),
        deletionFeedbackRepositoryProvider.overrideWithValue(
          FakeDeletionFeedbackRepository(),
        ),
        productEventsRepositoryProvider.overrideWithValue(
          FakeProductEventsRepository(),
        ),
        clockProvider.overrideWithValue(now),
      ],
      child: const SharedLedgerApp(),
    ),
  );
  await settle(tester);
}

/// 앱을 백그라운드로 보냈다가 다시 앞으로 가져온다. 내려 둔 사이에 할 일은 [whileAway]로 넘긴다.
Future<void> leaveAndReturn(
  WidgetTester tester, {
  void Function()? whileAway,
}) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  whileAway?.call();
  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await settle(tester);
}

void main() {
  group('예정일 자동 완료를 부르는 때', () {
    testWidgets('금액 미정인 채로 예정일을 넘긴 고정 지출은 금액을 적을 때까지 자동 완료하지 않는다', (
      tester,
    ) async {
      final due = DateTime(2026, 10, 10);
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          plannedExpenses: [
            PlannedExpense(
              id: 'rent',
              categoryId: 'c-spending',
              memberId: 'partner',
              title: '관리비',
              paymentMethodId: 'p-account',
              dueOn: due,
            ),
          ],
        ),
      });
      await pumpHome(tester, entries);
      await openTab(tester, HomeTab.entries);
      expect(entries.autoSettled, isEmpty);
      expect(rentOf(entries, october).isPaid, isFalse);

      entries.put(october, MonthLedger(plannedExpenses: [rentDueOn(due)]));
      await settle(tester);
      expect(entries.autoSettled, hasLength(1));
      expect(rentOf(entries, october).paidOn, due);
      expect(rentOf(entries, october).autoSettled, isTrue);
    });

    testWidgets('설정 탭의 휴지통에서 지난달로 옮겨도 완료하지 않고, 홈 탭으로 돌아오면 그때 완료한다', (
      tester,
    ) async {
      final entries = FakeEntriesRepository({
        september: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 9, 25))],
        ),
      });
      await pumpHome(tester, entries);
      await openTab(tester, HomeTab.settings);
      await tester.ensureVisible(find.byKey(const Key('open-trash')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('open-trash')));
      await settleRoute(tester);

      await swipeMonth(
        tester,
        next: false,
        title: find.descendant(
          of: find.byType(TrashScreen),
          matching: find.byKey(const Key('month-title')),
        ),
      );

      expect(entries.autoSettled, isEmpty);
      expect(rentOf(entries, september).isPaid, isFalse);

      await openTab(tester, HomeTab.home);

      expect(entries.autoSettled, hasLength(1));
      expect(entries.autoSettled.single.month, september);
      expect(rentOf(entries, september).paidOn, DateTime(2026, 9, 25));
      expect(rentOf(entries, september).autoSettled, isTrue);
    });

    testWidgets('통계 탭에 있는 동안 생긴 요청은 내역 탭으로 옮길 때 그대로인 값으로 한 번 부른다', (
      tester,
    ) async {
      final entries = FakeEntriesRepository();
      await pumpHome(tester, entries);
      await openTab(tester, HomeTab.stats);

      // 통계 탭에 있는 동안 상대가 예정일이 지난 관리비를 더했다. 요청은 생기지만 부르지 않는다.
      entries.put(
        october,
        MonthLedger(plannedExpenses: [rentDueOn(DateTime(2026, 10, 10))]),
      );
      await settle(tester);
      expect(entries.autoSettled, isEmpty);
      expect(rentOf(entries, october).isPaid, isFalse);

      await openTab(tester, HomeTab.entries);

      expect(entries.autoSettled, hasLength(1));
      expect(rentOf(entries, october).paidOn, DateTime(2026, 10, 10));
    });

    testWidgets('예정일 전날 홈을 본 채 내려 두었다가 당일에 돌아오면 완료한다', (tester) async {
      var now = DateTime(2026, 10, 15, 22);
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 10, 16))],
        ),
      });
      await pumpHomeWithClock(tester, entries, now: () => now);
      expect(entries.autoSettled, isEmpty);
      expect(rentOf(entries, october).isPaid, isFalse);

      await leaveAndReturn(
        tester,
        whileAway: () => now = DateTime(2026, 10, 16, 8),
      );

      expect(entries.autoSettled, hasLength(1));
      expect(entries.autoSettled.single.today, DateTime(2026, 10, 16, 8));
      expect(rentOf(entries, october).paidOn, DateTime(2026, 10, 16));
      expect(rentOf(entries, october).autoSettled, isTrue);
    });

    testWidgets('통계 탭을 밤새 두었다가 다음 날 내역 탭으로 옮기면 오늘 날짜로 다시 판단해 완료한다', (
      tester,
    ) async {
      var now = DateTime(2026, 10, 15, 22);
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 10, 16))],
        ),
      });
      await pumpHomeWithClock(tester, entries, now: () => now);
      await openTab(tester, HomeTab.stats);
      expect(entries.autoSettled, isEmpty);

      now = DateTime(2026, 10, 16, 8);
      await openTab(tester, HomeTab.entries);

      expect(entries.autoSettled, hasLength(1));
      expect(rentOf(entries, october).paidOn, DateTime(2026, 10, 16));
    });

    testWidgets('앱을 내려 둔 동안 그달 항목이 바뀌어도 쓰지 않고, 돌아오면 그때 완료한다', (tester) async {
      final entries = FakeEntriesRepository();
      await pumpHome(tester, entries);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      entries.put(
        october,
        MonthLedger(plannedExpenses: [rentDueOn(DateTime(2026, 10, 10))]),
      );
      await settle(tester);
      expect(entries.autoSettled, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);

      expect(entries.autoSettled, hasLength(1));
      expect(rentOf(entries, october).paidOn, DateTime(2026, 10, 10));
    });

    testWidgets('홈에서 자정을 넘긴 뒤 내역 탭으로 옮겨도 오늘 날짜로 다시 판단해 완료한다', (tester) async {
      var now = DateTime(2026, 10, 15, 22);
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 10, 16))],
        ),
      });
      await pumpHomeWithClock(tester, entries, now: () => now);
      expect(entries.autoSettled, isEmpty);

      now = DateTime(2026, 10, 16, 0, 30);
      await openTab(tester, HomeTab.entries);

      expect(entries.autoSettled, hasLength(1));
      expect(rentOf(entries, october).paidOn, DateTime(2026, 10, 16));
    });

    testWidgets('완료하는 중에 들어온 다른 달 요청은, 끝나기 전에 또 다른 달로 옮겼으면 하지 않는다', (
      tester,
    ) async {
      const august = YearMonth(2026, 8);
      final entries = FakeEntriesRepository({
        august: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 8, 25))],
        ),
        // 9월 관리비는 예정일이 아직 오지 않아 할 것이 없다.
        september: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 10, 30))],
        ),
        october: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 10, 10))],
        ),
      });
      final hold = Completer<void>();
      entries.holdAutoSettle = hold.future;
      await pumpHome(tester, entries);
      expect(entries.autoSettleCalls, 1);

      // 10월을 완료하는 동안 8월로 가서 8월 요청이 기다리고, 끝나기 전에 할 것이 없는 9월로 돌아온다.
      await swipeMonth(tester, next: false);
      await swipeMonth(tester, next: false);
      expect(monthTitle(tester), contains('8월'));
      await swipeMonth(tester);
      expect(monthTitle(tester), contains('9월'));
      hold.complete();
      await settle(tester);

      expect(entries.autoSettleCalls, 1);
      expect(rentOf(entries, october).isPaid, isTrue);
      expect(rentOf(entries, august).isPaid, isFalse);
    });

    testWidgets('오프라인으로 실패한 뒤 요청이 그대로여도 앱으로 돌아오면 다시 시도해 완료한다', (tester) async {
      final entries = FakeEntriesRepository({
        october: MonthLedger(
          plannedExpenses: [rentDueOn(DateTime(2026, 10, 10))],
        ),
      })..offline = true;
      await pumpHome(tester, entries);
      expect(rentOf(entries, october).isPaid, isFalse);

      await leaveAndReturn(tester, whileAway: () => entries.offline = false);

      expect(entries.autoSettled, hasLength(1));
      expect(rentOf(entries, october).paidOn, DateTime(2026, 10, 10));
    });
  });
}
