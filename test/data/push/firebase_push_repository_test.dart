import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/push/firebase_push_repository.dart';
import 'package:shared_ledger/domain/repository/push_repository.dart';

void main() {
  test('FCM의 권한 상태를 안 물음·허락·거절로 바꾼다', () {
    expect(
      {
        for (final status in AuthorizationStatus.values)
          status: pushPermissionOf(status),
      },
      {
        AuthorizationStatus.authorized: PushPermission.granted,
        AuthorizationStatus.provisional: PushPermission.granted,
        AuthorizationStatus.denied: PushPermission.denied,
        AuthorizationStatus.deniedPermanently: PushPermission.denied,
        AuthorizationStatus.notDetermined: PushPermission.notAsked,
      },
    );
  });

  group('withPushToken', () {
    test('새 토큰은 맨 뒤에 넣는다', () {
      expect(withPushToken(['a'], 'b'), ['a', 'b']);
      expect(withPushToken([], 'a'), ['a']);
    });

    test('이미 있는 토큰은 맨 뒤로 옮겨 최근에 쓴 기기로 둔다', () {
      expect(withPushToken(['a', 'b', 'c'], 'a'), ['b', 'c', 'a']);
    });

    test('다섯 개가 넘으면 오래된 것부터 버린다', () {
      // 보안 규칙이 다섯 개까지만 받는다.
      expect(pushTokensMax, 5);
      expect(withPushToken(['1', '2', '3', '4', '5'], '6'), [
        '2',
        '3',
        '4',
        '5',
        '6',
      ]);
      // 이미 있는 것을 옮길 때는 버리지 않는다.
      expect(withPushToken(['1', '2', '3', '4', '5'], '1'), [
        '2',
        '3',
        '4',
        '5',
        '1',
      ]);
    });
  });

  group('pushTokensFromFirestore', () {
    test('문자열 토큰만 꺼낸다', () {
      expect(
        pushTokensFromFirestore({
          'fcmTokens': ['a', 3, null, 'b'],
        }),
        ['a', 'b'],
      );
    });

    test('문서나 목록이 없으면 빈 목록', () {
      expect(pushTokensFromFirestore(null), isEmpty);
      expect(pushTokensFromFirestore({}), isEmpty);
      expect(pushTokensFromFirestore({'fcmTokens': 'a'}), isEmpty);
    });
  });

  test('토큰 목록 문서에는 보안 규칙이 받는 두 필드만 쓰고, 시각은 서버 시각이다', () {
    final data = pushTokensData(['a', 'b']);

    expect(data.keys.toSet(), {'fcmTokens', 'updatedAt'});
    expect(data['fcmTokens'], ['a', 'b']);
    expect(data['updatedAt'], FieldValue.serverTimestamp());
  });
}
