import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../../domain/repository/push_repository.dart';

/// 로그아웃할 때 기기 토큰 없애기를 기다리는 시간. 로그아웃을 오래 붙잡지 않는다.
const pushForgetTimeout = Duration(seconds: 3);

/// [PushRepository]의 Firebase 구현. 토큰은 FCM에서 받고, 목록은 Firestore `users/{uid}`에 둔다.
class FirebasePushRepository implements PushRepository {
  FirebasePushRepository(this._firestore);

  final FirebaseFirestore _firestore;

  // FCM은 기본 Firebase 앱에만 붙는다. 쓸 때 꺼내서, 기본 앱이 없는 Maestro 시작점(iOS)에서도 앱이 뜨게 한다.
  // 그때는 FirebaseException(no-app)으로 실패하고, 로그아웃은 forgetDevice가 false를 돌려줘 그대로 된다.
  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  DocumentReference<Map<String, dynamic>> _user(String uid) =>
      _firestore.collection('users').doc(uid);

  @override
  Future<PushPermission> permission() async {
    final settings = await _messaging.getNotificationSettings();
    return pushPermissionOf(settings.authorizationStatus);
  }

  @override
  Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission();
    return pushPermissionOf(settings.authorizationStatus) ==
        PushPermission.granted;
  }

  @override
  Future<bool> registerDevice(String uid) async {
    final String? token;
    try {
      token = await _messaging.getToken();
    } on FirebaseException catch (e) {
      // iOS는 APNs 토큰을 받기 전에는 FCM 토큰을 주지 않는다(APNs 키가 없거나 시뮬레이터).
      if (e.code == 'apns-token-not-set') return false;
      rethrow;
    }
    if (token == null || token.isEmpty) return false;
    final doc = _user(uid);
    await _firestore.runTransaction((transaction) async {
      final current = pushTokensFromFirestore(
        (await transaction.get(doc)).data(),
      );
      transaction.set(doc, pushTokensData(withPushToken(current, token!)));
    });
    return true;
  }

  @override
  Future<bool> forgetDevice() async {
    try {
      await _messaging.deleteToken().timeout(pushForgetTimeout);
      return true;
    } on FirebaseException {
      // 연결이 없거나 iOS에서 APNs가 준비되지 않았다. 서버 목록의 옛 토큰은 알림을 보낼 때 함수가 지운다.
      return false;
    } on TimeoutException {
      return false;
    }
  }

  @override
  Future<void> deleteTokens(String uid) {
    final doc = _user(uid);
    // 트랜잭션은 연결이 없으면 실패한다. 그냥 지우면 연결될 때까지 끝나지 않아 탈퇴가 멈춘다.
    return _firestore.runTransaction((transaction) async {
      transaction.delete(doc);
    });
  }
}

/// FCM이 알려 준 권한 상태를 앱의 [PushPermission]으로 바꾼다. iOS의 임시 허락(provisional)도 알림이 오니 허락이다.
PushPermission pushPermissionOf(AuthorizationStatus status) => switch (status) {
  AuthorizationStatus.authorized ||
  AuthorizationStatus.provisional => PushPermission.granted,
  AuthorizationStatus.denied ||
  AuthorizationStatus.deniedPermanently => PushPermission.denied,
  AuthorizationStatus.notDetermined => PushPermission.notAsked,
};

/// 토큰 목록 문서(`users/{uid}`)의 토큰. 문서나 목록이 없으면 빈 목록이고, 문자열이 아닌 값은 건너뛴다.
List<String> pushTokensFromFirestore(Map<String, dynamic>? data) =>
    switch (data?['fcmTokens']) {
      final List<dynamic> tokens => [
        for (final token in tokens)
          if (token is String) token,
      ],
      _ => const [],
    };

/// [token]을 목록 맨 뒤에 넣는다. 이미 있으면 맨 뒤로 옮기고, [pushTokensMax]개가 넘으면 앞(오래된 것)부터 버린다.
List<String> withPushToken(List<String> tokens, String token) {
  final next = [
    for (final existing in tokens)
      if (existing != token) existing,
    token,
  ];
  return next.length <= pushTokensMax
      ? next
      : next.sublist(next.length - pushTokensMax);
}

/// 토큰 목록 문서에 쓰는 값. 규칙의 validTokens가 받는 필드와 같아야 한다.
Map<String, Object> pushTokensData(List<String> tokens) => {
  'fcmTokens': tokens,
  'updatedAt': FieldValue.serverTimestamp(),
};
