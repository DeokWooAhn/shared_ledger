import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/crash_reporting.dart';

typedef _Crash = ({String error, StackTrace? stack, bool fatal});

void main() {
  late FlutterExceptionHandler? flutterHandler;
  late bool Function(Object, StackTrace)? platformHandler;
  final presented = <FlutterErrorDetails>[];
  final crashes = <_Crash>[];
  final collection = <bool>[];

  Future<void> record(
    String error,
    StackTrace? stack, {
    required bool fatal,
  }) async => crashes.add((error: error, stack: stack, fatal: fatal));

  Future<void> start({required bool enabled, RecordCrash? recorder}) =>
      startCrashReporting(
        enabled: enabled,
        setCollectionEnabled: (value) async => collection.add(value),
        record: recorder ?? record,
      );

  setUp(() {
    flutterHandler = FlutterError.onError;
    platformHandler = PlatformDispatcher.instance.onError;
    FlutterError.onError = presented.add;
    presented.clear();
    crashes.clear();
    collection.clear();
  });

  tearDown(() {
    FlutterError.onError = flutterHandler;
    PlatformDispatcher.instance.onError = platformHandler;
  });

  test('꺼 두면 수집을 끄고 오류 처리를 바꾸지 않는다', () async {
    final before = PlatformDispatcher.instance.onError;

    await start(enabled: false);
    FlutterError.onError!(FlutterErrorDetails(exception: StateError('오류')));

    expect(collection, [false]);
    expect(presented, hasLength(1));
    expect(crashes, isEmpty);
    expect(PlatformDispatcher.instance.onError, before);
  });

  test('화면 오류는 원래 처리를 거친 뒤 스택과 함께 남긴다', () async {
    await start(enabled: true);
    final stack = StackTrace.current;
    FlutterError.onError!(
      FlutterErrorDetails(exception: StateError('오류'), stack: stack),
    );

    expect(collection, [true]);
    expect(presented, hasLength(1));
    expect(crashes, [(error: 'StateError', stack: stack, fatal: true)]);
  });

  test('화면이 대신 처리한 오류는 치명적이지 않게 남긴다', () async {
    await start(enabled: true);
    FlutterError.onError!(
      FlutterErrorDetails(exception: StateError('오류'), silent: true),
    );

    expect(crashes.single.fatal, isFalse);
  });

  test('아무도 잡지 않은 비동기 오류를 남긴다', () async {
    await start(enabled: true);
    final handled = PlatformDispatcher.instance.onError!(
      const FormatException('잘못된 금액', '점심 12000원'),
      StackTrace.empty,
    );

    expect(handled, isTrue);
    expect(crashes.single.error, 'FormatException');
    expect(crashes.single.fatal, isTrue);
  });

  // Error도 새면 안 된다. 새면 onError가 다시 받아 보고가 끝없이 돈다.
  for (final failure in <Object>[
    PlatformException(code: 'unavailable'),
    StateError('보고 실패'),
  ]) {
    test('보내다 ${failure.runtimeType}가 나도 새 오류를 만들지 않는다', () async {
      final leaked = <Object>[];
      await runZonedGuarded(() async {
        await start(
          enabled: true,
          recorder: (error, stack, {required fatal}) async => throw failure,
        );
        PlatformDispatcher.instance.onError!(
          StateError('오류'),
          StackTrace.empty,
        );
        await pumpEventQueue();
      }, (error, _) => leaked.add(error));

      expect(leaked, isEmpty);
    });
  }

  test('수집을 켜지 못하면 오류 처리를 바꾸지 않고 앱을 계속 띄운다', () async {
    final before = PlatformDispatcher.instance.onError;

    await startCrashReporting(
      enabled: true,
      setCollectionEnabled: (_) async =>
          throw PlatformException(code: 'unavailable'),
      record: record,
    );

    expect(PlatformDispatcher.instance.onError, before);
  });

  group('오류 글을 줄일 때', () {
    test('사용자가 입력한 값과 문서 경로를 빼고 종류와 코드만 남긴다', () {
      expect(
        crashSummaryOf(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message: 'ledgers/uid_abc',
          ),
        ),
        'FirebaseException(cloud_firestore/permission-denied)',
      );
      expect(
        crashSummaryOf(
          PlatformException(code: 'sign_in_failed', message: 'a@example.test'),
        ),
        'PlatformException(sign_in_failed)',
      );
      expect(crashSummaryOf(ArgumentError.value('점심 12000원')), 'ArgumentError');
    });

    test('타입 오류는 어떤 타입이 어긋났는지 남긴다', () {
      final Object value = '글자';
      Object? caught;
      try {
        value as int;
      } on TypeError catch (error) {
        caught = error;
      }

      expect(crashSummaryOf(caught!), contains("type 'String'"));
      expect(crashSummaryOf(caught), isNot(contains('글자')));
    });
  });
}
