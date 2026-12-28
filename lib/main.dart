import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'crash_reporting.dart';
import 'data/analytics/firebase_product_events_repository.dart';
import 'data/entries/firestore_entries_repository.dart';
import 'di.dart';
import 'firebase_options.dart';

/// 개발할 때 운영 DB 대신 로컬 Firestore·Storage 에뮬레이터를 쓰려면
/// `--dart-define=FIRESTORE_EMULATOR_HOST=<주소>`를 넘긴다. 주소는 그대로 쓴다.
/// 실기기는 `adb reverse` 후 127.0.0.1, Android 에뮬레이터는 10.0.2.2(방법은 verification 스킬).
/// 디버그 빌드에서만 쓰인다.
const _firestoreEmulatorHost = String.fromEnvironment(
  'FIRESTORE_EMULATOR_HOST',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 시스템 바 뒤까지 그리고, 화면은 SafeArea로 가려지지 않게 한다. 바 색은 app.dart에서 정한다.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // 뒤의 준비 단계에서 난 오류도 남도록 Firebase 바로 다음에 켠다. 개발 중의 오류는 보내지 않는다.
  final crashlytics = FirebaseCrashlytics.instance;
  await startCrashReporting(
    enabled: kReleaseMode,
    setCollectionEnabled: crashlytics.setCrashlyticsCollectionEnabled,
    record: (error, stack, {required fatal}) =>
        crashlytics.recordError(error, stack, fatal: fatal),
  );
  // 사용 기록도 릴리스 빌드에서만 모은다. 켠 값이 기기에 남으므로 끌 때도 알린다.
  final productEvents = FirebaseProductEventsRepository(
    FirebaseAnalytics.instance,
    onFailure: (error) =>
        debugPrint('사용 기록을 남기지 못했다: ${crashSummaryOf(error)}'),
  )..setEnabled(kReleaseMode);
  if (kDebugMode && _firestoreEmulatorHost.isNotEmpty) {
    // Firestore와 Storage는 같이 에뮬레이터로 보낸다. 사진 포인터(Firestore)만 로컬이고 사진 파일(Storage)이
    // 운영 버킷이면, 사진을 바꾸거나 지울 때 포인터는 로컬에서 바뀌는데 운영 사진 파일이 실제로 지워진다.
    // Storage 에뮬레이터가 떠 있지 않으면 사진 작업은 연결 실패로 끝난다. 운영에 쓰는 것보다 그쪽이 낫다.
    // 플러그인은 Android에서 localhost·127.0.0.1을 에뮬레이터 주소(10.0.2.2)로 바꾸는데,
    // 실기기에서는 adb reverse로 127.0.0.1을 써야 해서 둘 다 바꾸지 않게 한다. 포트는 firebase.json과 같다.
    FirebaseFirestore.instance.useFirestoreEmulator(
      _firestoreEmulatorHost,
      8080,
      automaticHostMapping: false,
    );
    await FirebaseStorage.instance.useStorageEmulator(
      _firestoreEmulatorHost,
      9199,
      automaticHostMapping: false,
    );
  }
  // 지난 실행에서 오프라인으로 더한 항목을 서버가 거부했는지 확인한다. Firestore는 처음 쓰일 때 밀린 쓰기를 보내므로
  // 다른 Firestore 작업보다 먼저 시작해야 한다. 끝나기를 기다리지 않고, 거부는 저장소가 모아 뒀다가 홈 화면에 알린다.
  final entries = FirestoreEntriesRepository(FirebaseFirestore.instance);
  unawaited(entries.checkUnsentFromLastRun());
  // 앱 테마를 기기에서 읽어 둔 뒤에 띄워서, 로그인·불러오는 중 화면부터 고른 밝기로 그린다.
  final overrides = await repositoryOverrides(
    entries: entries,
    productEvents: productEvents,
  );
  runApp(ProviderScope(overrides: overrides, child: const SharedLedgerApp()));
}
