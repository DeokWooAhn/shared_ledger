import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/core/providers/repositories.dart';
import 'package:shared_ledger/core/providers/theme_mode_notifier.dart';
import 'package:shared_ledger/domain/model/month_ledger.dart';

import 'fakes.dart';

/// 테스트의 '지금'. 날짜에 따라 결과가 흔들리지 않게 고정한다.
final testNow = DateTime(2026, 10, 15, 9);

/// 테스트에서는 실패한 공급자를 다시 시도하지 않는다. 실패 화면을 바로 보려는 것이다.
///
/// 실제 앱은 Riverpod 기본값대로 [Exception](Firestore의 `FirebaseException`, 가짜의 [FakeFailure])이면
/// 최대 10번까지 간격을 늘려 가며 다시 시도하고, [Error](프로그래밍 오류)는 다시 시도하지 않는다.
Duration? noRetry(int retryCount, Object error) => null;

/// 쓰기를 하는 가짜 저장소들이 같은 변경 기록 저장소에 기록을 남기게 잇는다. 넘기지 않은 것은 새로 만든다.
({
  FakeSettingsRepository settings,
  FakeMemberPhotoRepository memberPhotos,
  FakeEntriesRepository entries,
  FakeTemplatesRepository templates,
  FakeInstallmentsRepository installments,
  FakeActivityRepository activity,
})
linkActivity({
  FakeLedgerRepository? ledgers,
  FakeSettingsRepository? settings,
  FakeMemberPhotoRepository? memberPhotos,
  FakeEntriesRepository? entries,
  FakeTemplatesRepository? templates,
  FakeInstallmentsRepository? installments,
  FakeActivityRepository? activity,
}) {
  final linked = (
    settings: settings ?? FakeSettingsRepository(),
    memberPhotos: memberPhotos ?? FakeMemberPhotoRepository(),
    entries: entries ?? FakeEntriesRepository(),
    templates: templates ?? FakeTemplatesRepository(),
    installments: installments ?? FakeInstallmentsRepository(),
    activity: activity ?? FakeActivityRepository(),
  );
  for (final fake in <LogsActivity>[
    ?ledgers,
    linked.settings,
    linked.entries,
    linked.templates,
    linked.installments,
  ]) {
    fake.activity ??= linked.activity;
  }
  // 사진 포인터는 이름표에 있다(실제는 같은 이름표 문서).
  linked.memberPhotos.settings ??= linked.settings;
  // 항목을 더하면 가계부의 항목 있는 달 목록도 같이 바뀐다(실제는 같은 일괄 쓰기).
  linked.entries.ledgers ??= ledgers;
  // 고정 지출을 더하거나 그만하면 그달 항목도 같이 바뀐다(실제는 같은 트랜잭션).
  linked.templates.entries ??= linked.entries;
  // 할부를 더하거나 그만하면 그달 추가 지출도 같이 바뀐다(실제는 같은 트랜잭션).
  linked.installments.entries ??= linked.entries;
  // 자동 채우기는 반복 설정을 같은 트랜잭션에서 다시 읽는다.
  linked.entries.templateSource ??= linked.templates;
  return linked;
}

/// 가짜 저장소를 끼운 ProviderContainer. 테스트가 끝나면 정리된다.
///
/// 앱 테마는 [themeMode]에 저장된 값으로 시작한다(앱 시작점이 읽어 넣는 처음 값).
ProviderContainer createContainer({
  FakeAuthRepository? auth,
  FakeLedgerRepository? ledgers,
  FakeSettingsRepository? settings,
  FakeMemberPhotoRepository? memberPhotos,
  FakeEntriesRepository? entries,
  FakeTemplatesRepository? templates,
  FakeInstallmentsRepository? installments,
  FakeActivityRepository? activity,
  FakeHolidaysRepository? holidays,
  FakeEntryPreferencesRepository? entryPreferences,
  FakeThemeModeRepository? themeMode,
  FakePushRepository? push,
  FakeNotificationsRepository? notifications,
  FakeDeletionFeedbackRepository? deletionFeedback,
  FakeProductEventsRepository? productEvents,
  DateTime? now,
}) {
  final ledgerFake = ledgers ?? FakeLedgerRepository();
  final themeModeFake = themeMode ?? FakeThemeModeRepository();
  final fakes = linkActivity(
    ledgers: ledgerFake,
    settings: settings,
    memberPhotos: memberPhotos,
    entries: entries,
    templates: templates,
    installments: installments,
    activity: activity,
  );
  final container = ProviderContainer(
    retry: noRetry,
    overrides: [
      authRepositoryProvider.overrideWithValue(auth ?? FakeAuthRepository()),
      ledgerRepositoryProvider.overrideWithValue(ledgerFake),
      settingsRepositoryProvider.overrideWithValue(fakes.settings),
      memberPhotoRepositoryProvider.overrideWithValue(fakes.memberPhotos),
      entryPreferencesRepositoryProvider.overrideWithValue(
        entryPreferences ?? FakeEntryPreferencesRepository(),
      ),
      entriesRepositoryProvider.overrideWithValue(fakes.entries),
      templatesRepositoryProvider.overrideWithValue(fakes.templates),
      installmentsRepositoryProvider.overrideWithValue(fakes.installments),
      activityRepositoryProvider.overrideWithValue(fakes.activity),
      holidaysRepositoryProvider.overrideWithValue(
        holidays ?? FakeHolidaysRepository(),
      ),
      themeModeRepositoryProvider.overrideWithValue(themeModeFake),
      pushRepositoryProvider.overrideWithValue(push ?? FakePushRepository()),
      notificationsRepositoryProvider.overrideWithValue(
        notifications ?? FakeNotificationsRepository(),
      ),
      deletionFeedbackRepositoryProvider.overrideWithValue(
        deletionFeedback ?? FakeDeletionFeedbackRepository(),
      ),
      productEventsRepositoryProvider.overrideWithValue(
        productEvents ?? FakeProductEventsRepository(),
      ),
      initialThemeModeProvider.overrideWithValue(themeModeFake.stored),
      clockProvider.overrideWithValue(() => now ?? testNow),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// 로그인 상태를 먼저 받아 둔다. Notifier가 `authUserProvider`의 값을 바로 읽을 수 있게 한다.
Future<void> loadSignedInUser(ProviderContainer container) async {
  container.listen(authUserProvider, (_, _) {});
  await container.read(authUserProvider.future);
}

/// 보고 있는 달의 항목을 받을 때까지 기다린다. 기다리는 동안 그달 구독을 살려 둔다.
Future<MonthLedger> selectedMonthLedger(ProviderContainer container) async {
  final month = container.read(selectedMonthProvider);
  final subscription = container.listen(
    monthLedgerOfProvider(month).future,
    (_, _) {},
  );
  try {
    return await subscription.read();
  } finally {
    subscription.close();
  }
}

/// autoDispose Notifier를 테스트 동안 살려 두고, 지나간 상태를 모두 기록한다.
List<S> recordStates<S>(
  ProviderContainer container,
  ProviderListenable<S> provider,
) {
  final states = <S>[];
  container.listen(provider, (_, next) => states.add(next));
  return states;
}
