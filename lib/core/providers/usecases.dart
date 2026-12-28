import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/usecase/activity/activity_use_cases.dart';
import '../../domain/usecase/auth/auth_use_cases.dart';
import '../../domain/usecase/entry/entry_use_cases.dart';
import '../../domain/usecase/holiday/holiday_use_cases.dart';
import '../../domain/usecase/installment/installment_use_cases.dart';
import '../../domain/usecase/ledger/ledger_use_cases.dart';
import '../../domain/usecase/member_photo/member_photo_use_cases.dart';
import '../../domain/usecase/month/month_use_cases.dart';
import '../../domain/usecase/notification/notification_use_cases.dart';
import '../../domain/usecase/product_event/product_event_use_cases.dart';
import '../../domain/usecase/push/push_use_cases.dart';
import '../../domain/usecase/settings/settings_use_cases.dart';
import '../../domain/usecase/summary/summary_use_cases.dart';
import '../../domain/usecase/template/template_use_cases.dart';
import '../../domain/usecase/theme_mode/theme_mode_use_cases.dart';
import 'clock.dart';
import 'repositories.dart';

// UseCase 묶음 공급자. Notifier와 공급자(providers.dart)는 저장소 대신 이것을 읽는다.
// 묶음은 저장소 공급자로 만들어서, 테스트가 저장소 자리에 가짜를 넣으면 UseCase도 그 가짜를 쓴다.
// 시간이 필요한 UseCase는 clockProvider로 받는다(테스트는 testNow로 고정한다).

final authUseCasesProvider = Provider<AuthUseCases>(
  (ref) => AuthUseCases(
    ref.watch(authRepositoryProvider),
    ref.watch(ledgerRepositoryProvider),
    ref.watch(pushRepositoryProvider),
    ref.watch(deletionFeedbackRepositoryProvider),
    ref.watch(notificationsRepositoryProvider),
    events: ref.watch(productEventsRepositoryProvider),
  ),
);

final pushUseCasesProvider = Provider<PushUseCases>(
  (ref) => PushUseCases(ref.watch(pushRepositoryProvider)),
);

final notificationUseCasesProvider = Provider<NotificationUseCases>(
  (ref) => NotificationUseCases(ref.watch(notificationsRepositoryProvider)),
);

final ledgerUseCasesProvider = Provider<LedgerUseCases>(
  (ref) => LedgerUseCases(
    ref.watch(ledgerRepositoryProvider),
    ref.watch(settingsRepositoryProvider),
    events: ref.watch(productEventsRepositoryProvider),
  ),
);

final settingsUseCasesProvider = Provider<SettingsUseCases>(
  (ref) => SettingsUseCases(
    ref.watch(settingsRepositoryProvider),
    ref.watch(entriesRepositoryProvider),
  ),
);

final memberPhotoUseCasesProvider = Provider<MemberPhotoUseCases>(
  (ref) => MemberPhotoUseCases(ref.watch(memberPhotoRepositoryProvider)),
);

final entryUseCasesProvider = Provider<EntryUseCases>(
  (ref) => EntryUseCases(
    ref.watch(entriesRepositoryProvider),
    ref.watch(entryPreferencesRepositoryProvider),
    now: ref.watch(clockProvider),
    events: ref.watch(productEventsRepositoryProvider),
  ),
);

final monthUseCasesProvider = Provider<MonthUseCases>(
  (ref) => MonthUseCases(
    ref.watch(entriesRepositoryProvider),
    ref.watch(ledgerRepositoryProvider),
    ref.watch(holidaysRepositoryProvider),
    now: ref.watch(clockProvider),
    events: ref.watch(productEventsRepositoryProvider),
  ),
);

final templateUseCasesProvider = Provider<TemplateUseCases>(
  (ref) => TemplateUseCases(
    ref.watch(templatesRepositoryProvider),
    ref.watch(holidaysRepositoryProvider),
    events: ref.watch(productEventsRepositoryProvider),
  ),
);

final installmentUseCasesProvider = Provider<InstallmentUseCases>(
  (ref) => InstallmentUseCases(
    ref.watch(installmentsRepositoryProvider),
    now: ref.watch(clockProvider),
    events: ref.watch(productEventsRepositoryProvider),
  ),
);

final activityUseCasesProvider = Provider<ActivityUseCases>(
  (ref) => ActivityUseCases(ref.watch(activityRepositoryProvider)),
);

final summaryUseCasesProvider = Provider<SummaryUseCases>(
  (ref) => const SummaryUseCases(),
);

final holidayUseCasesProvider = Provider<HolidayUseCases>(
  (ref) => HolidayUseCases(ref.watch(holidaysRepositoryProvider)),
);

final themeModeUseCasesProvider = Provider<ThemeModeUseCases>(
  (ref) => ThemeModeUseCases(ref.watch(themeModeRepositoryProvider)),
);

final productEventUseCasesProvider = Provider<ProductEventUseCases>(
  (ref) => ProductEventUseCases(ref.watch(productEventsRepositoryProvider)),
);
