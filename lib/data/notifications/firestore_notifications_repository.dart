import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/model/app_notification.dart';
import '../../domain/repository/notifications_repository.dart';

/// 알림 내역을 지울 때 한 번의 읽기와 쓰기를 기다리는 시간. 연결이 없거나 응답이 늦으면 멈춰 있지 않고 실패한다.
const notificationDeleteTimeout = Duration(seconds: 10);

/// [NotificationsRepository]의 Firestore 구현. 내역은 `users/{uid}/notifications`에 있고 서버 함수만 쓴다.
class FirestoreNotificationsRepository implements NotificationsRepository {
  FirestoreNotificationsRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _notifications(String uid) =>
      _firestore.collection('users').doc(uid).collection('notifications');

  // 단일 필드 정렬이라 자동 색인으로 된다. 가계부로 거르는 것은 읽은 뒤에 한다(WatchRecentNotificationsUseCase).
  @override
  Stream<List<AppNotification>> watchRecent(
    String uid, {
    int limit = notificationPageSize,
  }) => _notifications(uid)
      .orderBy('at', descending: true)
      .limit(limit)
      .snapshots()
      .map(
        (snapshot) => List.unmodifiable([
          for (final doc in snapshot.docs)
            ?notificationFromFirestore(doc.id, doc.data()),
        ]),
      );

  @override
  Future<void> deleteAll(String uid) => deleteInPages(
    pageSize: notificationPageSize,
    // 캐시에 남은 것만 보고 끝내지 않도록 서버에서 읽는다.
    readPage: () async {
      final snapshot = await _notifications(uid)
          .limit(notificationPageSize)
          .get(const GetOptions(source: Source.server))
          .timeout(notificationDeleteTimeout);
      return [for (final doc in snapshot.docs) doc.reference];
    },
    // 트랜잭션은 연결이 없으면 실패한다. 그냥 지우면 연결될 때까지 끝나지 않아 탈퇴가 멈춘다.
    // 트랜잭션의 timeout은 커밋 응답을 기다리는 시간을 재지 않아 바깥에도 건다. 늦게 지워졌어도 다시 시도하면 남은 것만 지운다.
    deletePage: (page) => _firestore
        .runTransaction((transaction) async {
          for (final reference in page) {
            transaction.delete(reference);
          }
        }, timeout: notificationDeleteTimeout)
        .timeout(notificationDeleteTimeout),
  );
}

/// [readPage]로 남은 것을 최대 [pageSize]개씩 읽어 [deletePage]로 지우기를 남은 것이 없을 때까지 되풀이한다.
///
/// 규칙이 한 번에 읽는 개수를, Firestore가 트랜잭션 하나의 쓰기 개수를 제한해서 나눠 지운다.
/// Firebase 없이 시험하려고 읽기와 지우기를 함수로 받는다. 실패는 그대로 던진다.
Future<void> deleteInPages<T>({
  required int pageSize,
  required Future<List<T>> Function() readPage,
  required Future<void> Function(List<T> page) deletePage,
}) async {
  while (true) {
    final page = await readPage();
    if (page.isEmpty) return;
    await deletePage(page);
    // 꽉 차지 않았으면 마지막 묶음이다.
    if (page.length < pageSize) return;
  }
}

/// Firestore 알림 내역 문서를 [AppNotification]으로 바꾼다.
///
/// 모르는 종류(새 버전 함수가 남긴 것), 건수가 필요한데 없는 것, 가계부나 시간이 없는 것은 null이다.
/// 상대 닉네임(`memberName`)은 없거나 쓸 수 없는 값이어도 알림을 남기고 이름만 비운다.
AppNotification? notificationFromFirestore(
  String id,
  Map<String, dynamic> data,
) {
  final type = NotificationType.values.asNameMap()[data['type']];
  final ledgerId = data['ledgerId'];
  final at = data['at'];
  if (type == null || ledgerId is! String || at is! Timestamp) return null;
  final count = switch (data['count']) {
    final int count when type.needsCount && count > 0 => count,
    _ => 0,
  };
  if (type.needsCount && count == 0) return null;
  return AppNotification(
    id: id,
    type: type,
    ledgerId: ledgerId,
    at: at.toDate(),
    memberName: switch (data['memberName']) {
      final String name when name.trim().isNotEmpty => name.trim(),
      _ => null,
    },
    count: count,
  );
}
