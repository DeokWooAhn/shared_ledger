import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:google_sign_in/google_sign_in.dart';

import 'core/providers/repositories.dart';
import 'core/providers/theme_mode_notifier.dart';
import 'data/activity/firestore_activity_repository.dart';
import 'data/app_preferences/shared_preferences_entry_preferences_repository.dart';
import 'data/app_preferences/shared_preferences_theme_mode_repository.dart';
import 'data/auth/firebase_auth_repository.dart';
import 'data/entries/firestore_entries_repository.dart';
import 'data/feedback/firestore_deletion_feedback_repository.dart';
import 'data/holidays/firestore_holidays_repository.dart';
import 'data/installments/firestore_installments_repository.dart';
import 'data/ledger/firestore_ledger_repository.dart';
import 'data/notifications/firestore_notifications_repository.dart';
import 'data/push/firebase_push_repository.dart';
import 'data/settings/firebase_member_photo_repository.dart';
import 'data/settings/firestore_settings_repository.dart';
import 'data/templates/firestore_templates_repository.dart';
import 'domain/model/app_theme_mode.dart';
import 'domain/repository/product_events_repository.dart';
import 'domain/repository/theme_mode_repository.dart';
import 'domain/usecase/theme_mode/theme_mode_use_cases.dart';
import 'firebase_options.dart';

/// 저장소 인터페이스(domain)에 Firebase 구현과 기기 저장 구현(data)을 넣는다. 앱에서 data를 아는 곳은 여기와 시작점뿐이다.
///
/// Firebase 구현은 처음 쓸 때 만든다. Firebase를 초기화한 뒤 기다려서 [ProviderScope]의 overrides로 넘긴다(main.dart).
/// 앱 테마는 첫 화면부터 맞는 밝기로 그리려고 여기서 기기 저장소를 한 번 읽는다([themeModeOverrides]).
/// 항목 저장소([entries])는 앱을 켤 때 다른 Firestore 작업보다 먼저 확인할 것이 있어 시작점이 만들어 넘긴다.
/// 사용 기록([productEvents])은 시작점이 수집을 켤지 정해서 넘긴다. 생략하면(Maestro) 아무것도 남기지 않는다.
/// [auth]·[firestore]·[storage]를 넘기면 테스트 전용 Firebase 앱을 쓰고, 생략하면 기본 앱을 쓴다.
/// 프로필 사진은 같은 Firebase 앱의 Firestore와 Storage를 같이 써야 한다(Storage 규칙이 그 Firestore를 읽는다).
Future<List<Override>> repositoryOverrides({
  required FirestoreEntriesRepository entries,
  ProductEventsRepository productEvents = const NoProductEventsRepository(),
  FirebaseAuth? auth,
  FirebaseFirestore? firestore,
  FirebaseStorage? storage,
}) async => [
  ...await themeModeOverrides(),
  authRepositoryProvider.overrideWith(
    (ref) => FirebaseAuthRepository(
      auth: auth ?? FirebaseAuth.instance,
      googleSignIn: GoogleSignIn.instance,
      // Android는 google-services.json에서 읽으므로 null이다.
      iosClientId: DefaultFirebaseOptions.currentPlatform.iosClientId,
    ),
  ),
  ledgerRepositoryProvider.overrideWith(
    (ref) => FirestoreLedgerRepository(firestore ?? FirebaseFirestore.instance),
  ),
  settingsRepositoryProvider.overrideWith(
    (ref) =>
        FirestoreSettingsRepository(firestore ?? FirebaseFirestore.instance),
  ),
  // 사진을 처음 그리거나 고를 때 만든다. SDK의 다시 시도는 정한 시간까지만 하고, 그 뒤는 연결 문제로 알린다.
  memberPhotoRepositoryProvider.overrideWith(
    (ref) => FirebaseMemberPhotoRepository(
      firestore ?? FirebaseFirestore.instance,
      (storage ?? FirebaseStorage.instance)
        ..setMaxUploadRetryTime(const Duration(seconds: 30))
        ..setMaxDownloadRetryTime(const Duration(seconds: 30))
        ..setMaxOperationRetryTime(const Duration(seconds: 15)),
    ),
  ),
  entryPreferencesRepositoryProvider.overrideWith(
    (ref) => SharedPreferencesEntryPreferencesRepository(),
  ),
  entriesRepositoryProvider.overrideWithValue(entries),
  productEventsRepositoryProvider.overrideWithValue(productEvents),
  templatesRepositoryProvider.overrideWith(
    (ref) =>
        FirestoreTemplatesRepository(firestore ?? FirebaseFirestore.instance),
  ),
  installmentsRepositoryProvider.overrideWith(
    (ref) => FirestoreInstallmentsRepository(
      firestore ?? FirebaseFirestore.instance,
    ),
  ),
  activityRepositoryProvider.overrideWith(
    (ref) =>
        FirestoreActivityRepository(firestore ?? FirebaseFirestore.instance),
  ),
  holidaysRepositoryProvider.overrideWith(
    (ref) =>
        FirestoreHolidaysRepository(firestore ?? FirebaseFirestore.instance),
  ),
  // 알림 토큰 목록은 같은 Firebase 앱의 Firestore에 둔다. FCM은 기본 앱에만 붙는다(저장소가 쓸 때 꺼낸다).
  pushRepositoryProvider.overrideWith(
    (ref) => FirebasePushRepository(firestore ?? FirebaseFirestore.instance),
  ),
  notificationsRepositoryProvider.overrideWith(
    (ref) => FirestoreNotificationsRepository(
      firestore ?? FirebaseFirestore.instance,
    ),
  ),
  // 회원 탈퇴 페이지에서 고른 탈퇴 사유. 익명으로 남긴다.
  deletionFeedbackRepositoryProvider.overrideWith(
    (ref) => FirestoreDeletionFeedbackRepository(
      firestore ?? FirebaseFirestore.instance,
    ),
  ),
];

/// 앱 테마 저장소와 앱을 켤 때의 앱 테마를 넣는다. 첫 화면을 그리기 전에 저장한 값을 한 번 읽는다.
///
/// [repository]를 넘기면 그것을 쓰고(테스트), 생략하면 기기 저장 구현을 하나 만든다.
/// 읽지 못하면 시스템으로 시작하고, 저장한 값은 건드리지 않는다.
Future<List<Override>> themeModeOverrides({
  ThemeModeRepository? repository,
}) async {
  final themeMode = repository ?? SharedPreferencesThemeModeRepository();
  AppThemeMode initial;
  try {
    initial = await ThemeModeUseCases(themeMode).loadThemeMode();
  } on Exception {
    // 기기 저장소의 오류 내용은 남기지 않는다.
    debugPrint('앱 테마를 읽지 못해 시스템 설정으로 시작한다');
    initial = AppThemeMode.system;
  }
  return [
    themeModeRepositoryProvider.overrideWithValue(themeMode),
    initialThemeModeProvider.overrideWithValue(initial),
  ];
}
