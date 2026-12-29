/// 알림 내역에서 한 번에 받는 개수. `firestore.rules`의 알림 내역 목록 읽기도 이만큼까지만 받는다.
const notificationPageSize = 50;

/// 알림의 종류. 이름이 Firestore `type` 값이고, 서버 함수가 쓴다(`functions/src/push.ts`).
enum NotificationType {
  /// 상대가 초대 코드로 들어왔다.
  memberJoined,

  /// 상대가 나갔다.
  memberLeft,

  /// 관리자였던 상대가 나가며 넘겨 내가 관리자가 됐다.
  becameOwner,

  /// 내일 나갈 고정 지출이 있다. 건수가 있다.
  plannedDue,

  /// 상대가 오늘 내역을 추가했다. 건수가 있다.
  partnerEntries;

  /// 문구에 건수가 필요한 종류인지.
  bool get needsCount => switch (this) {
    plannedDue || partnerEntries => true,
    memberJoined || memberLeft || becameOwner => false,
  };
}

/// 내가 받은 알림 하나. 상대 닉네임 말고 가계부 이름·제목·금액은 들어 있지 않다.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.ledgerId,
    required this.at,
    this.memberName,
    this.count = 0,
  });

  final String id;
  final NotificationType type;

  /// 어느 가계부의 알림인지.
  final String ledgerId;

  /// 보낸 때(서버 시간).
  final DateTime at;

  /// 알림을 보낼 때의 상대 닉네임. 서버가 몰랐거나 이름을 남기기 전(2026-12-29 이전)의 알림이면 null이다.
  final String? memberName;

  /// 문구에 적을 건수. 건수가 없는 종류([NotificationType.needsCount]가 false)면 0이다.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is AppNotification &&
      other.id == id &&
      other.type == type &&
      other.ledgerId == ledgerId &&
      other.at == at &&
      other.memberName == memberName &&
      other.count == count;

  @override
  int get hashCode => Object.hash(id, type, ledgerId, at, memberName, count);
}
