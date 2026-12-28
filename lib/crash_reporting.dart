import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 오류 하나를 Crashlytics에 남긴다. [error]는 [crashSummaryOf]로 줄인 글이다.
typedef RecordCrash =
    Future<void> Function(
      String error,
      StackTrace? stack, {
      required bool fatal,
    });

/// 처리하지 못한 오류를 Crashlytics로 보내기 시작한다. 시작점(main.dart)이 첫 화면을 그리기 전에 한 번 부른다.
///
/// [enabled]가 false면(디버그·프로필 빌드) 수집을 끄고 오류 처리도 바꾸지 않는다. 수집 여부는 기기에 남으므로 끌 때도 알린다.
/// 네이티브 기본값도 꺼 두었다(AndroidManifest.xml, Info.plist). 그래서 이 함수를 부르지 않는 Maestro 시작점도 새로 설치하면 보내지 않는다.
/// 한 기기에서 릴리스와 디버그 빌드를 덮어 설치할 때의 예외는 firebase 스킬의 '오류 보고'에 있다.
/// 오류 보고를 켜지 못해도 앱은 그대로 뜬다.
Future<void> startCrashReporting({
  required bool enabled,
  required Future<void> Function(bool enabled) setCollectionEnabled,
  required RecordCrash record,
}) async {
  try {
    await setCollectionEnabled(enabled);
  } on Exception catch (error) {
    debugPrint('오류 보고 설정을 바꾸지 못했다: ${crashSummaryOf(error)}');
    return;
  }
  if (!enabled) return;

  // 보내다 실패한 오류를 놓치면 아래 onError가 다시 받아 끝없이 돈다. 그래서 Error까지 여기서 끝내고,
  // 원래 오류를 잃지 않게 기기 로그에 남긴다.
  Future<void> send(
    Object error,
    StackTrace? stack, {
    required bool fatal,
  }) async {
    final summary = crashSummaryOf(error);
    try {
      await record(summary, stack, fatal: fatal);
    } on Object catch (failure) {
      debugPrint(
        '오류 보고를 남기지 못했다(${crashSummaryOf(failure)}). 원래 오류: $summary\n$stack',
      );
    }
  }

  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    previous?.call(details);
    // silent는 화면이 이미 대신 처리한 오류다(사진을 못 받은 것 등).
    unawaited(send(details.exception, details.stack, fatal: !details.silent));
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    unawaited(send(error, stack, fatal: true));
    return true;
  };
}

/// 오류를 종류와 코드로만 줄인다. 무엇이 어디서 났는지는 같이 보내는 스택으로 찾는다.
///
/// 오류 글을 그대로 보내지 않는다. [FormatException]은 입력한 글을, Firestore 오류는 uid가 든 문서 경로를 담을 수 있다
/// (AGENTS.md '보안·공개 저장소').
String crashSummaryOf(Object error) => switch (error) {
  FirebaseException(:final plugin, :final code) =>
    '${error.runtimeType}($plugin/$code)',
  PlatformException(:final code) => 'PlatformException($code)',
  // 값이 아니라 타입 이름만 들어 있다.
  TypeError() => error.toString(),
  _ => '${error.runtimeType}',
};
