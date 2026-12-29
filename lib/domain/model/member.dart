/// 이름표 이름 길이 제한. `firestore.rules`의 validMember와 같다.
const memberNameMaxLength = 10;

/// 상대가 들어오기 전의 이름표 이름. 설정 탭에서 바꾼다.
const defaultPartnerName = '상대';

/// 문구에서 상대를 부르는 말. '하늘님'처럼 '님'을 붙이고(이미 '님'으로 끝나면 그대로), 이름을 모르거나
/// 기본값([defaultPartnerName])이면 '상대'다.
String partnerCallName(String? name) => switch (name?.trim()) {
  null || '' || defaultPartnerName => defaultPartnerName,
  final name when name.endsWith('님') => name,
  final name => '$name님',
};

/// [partnerCallName]을 주어로 쓴 말. '하늘님이', 이름을 모르면 '상대가'.
///
/// 서버가 보내는 푸시 문구(`functions/src/push.ts`의 subjectOf)와 같다.
String partnerSubject(String? name) => switch (partnerCallName(name)) {
  defaultPartnerName => '$defaultPartnerName가',
  final callName => '$callName이',
};

/// 새 가계부의 이름표에 쓸 내 이름. 로그인 이름을 [memberNameMaxLength]자로 자르고, 없으면 '나'.
String ownerMemberName(String? displayName) {
  final name = displayName?.trim() ?? '';
  if (name.isEmpty) return '나';
  return String.fromCharCodes(name.runes.take(memberNameMaxLength)).trim();
}

/// 닉네임 칸에 미리 채울 이름. 로그인 이름을 [memberNameMaxLength]자로 자르고, 없으면 빈 문자열.
///
/// 저장 검사(`nameProblemOf`)처럼 UTF-16 단위로 세어 자르므로 미리 채운 이름은 그대로 저장할 수 있다.
/// 이모지처럼 두 단위인 글자는 반으로 가르지 않고 통째로 뺀다.
/// 참여한 뒤 내 이름표에 쓸 이름도 이것으로 자른다(`JoinLedgerUseCase`).
String suggestedNickname(String? displayName) {
  final name = displayName?.trim() ?? '';
  final kept = StringBuffer();
  for (final rune in name.runes) {
    final char = String.fromCharCode(rune);
    if (kept.length + char.length > memberNameMaxLength) break;
    kept.write(char);
  }
  return kept.toString().trim();
}

/// 두 사람을 나란히 보여 줄 순서. 내 자리([mine])를 앞에 둔다. 내 자리를 모르면(구성원이 아님) 관리자 자리부터.
///
/// 입력 화면의 '누가' 칸과 통계의 구성원별 고정 지출이 쓴다. 돌려주는 목록은 바꿀 수 없다.
List<MemberSlot> slotsMineFirst(MemberSlot? mine) => switch (mine) {
  final mine? => List.unmodifiable([mine, mine.other]),
  null => MemberSlot.values,
};

/// 가계부의 두 사람 자리. Firestore 이름표 문서 id(`members/owner`, `members/partner`)와 같다.
///
/// 항목의 '누가'는 이 자리로 적는다. 상대가 초대로 들어오기 전에도 상대 몫을 적을 수 있고,
/// 들어오면 그 사람이 [partner]가 된다.
///
/// 이름은 가계부를 만든 때의 것이다. 관리자가 나가며 관리자를 넘기면 넘겨받은 사람은 앉아 있던 [partner] 자리에 그대로 있고
/// (지난 항목의 '누가'가 맞도록), 가계부가 관리자 자리를 따로 적는다(`Ledger.ownerSlot`). 나간 사람의 자리는 이름표와
/// 지난 항목을 남긴 채 비고, 다음에 초대로 들어오는 사람이 이어받는다.
enum MemberSlot {
  /// 가계부를 만든 사람(관리자).
  owner,

  /// 초대 코드로 들어온 사람.
  partner;

  /// 다른 한 자리.
  MemberSlot get other => switch (this) {
    owner => partner,
    partner => owner,
  };
}

/// [members]에서 [slot] 자리의 이름표.
///
/// 이름표를 아직 못 받았거나 이름표가 생기기 전(2026-10-22 이전)에 만든 가계부면 역할 이름('관리자', '상대')으로 만든다.
Member memberIn(List<Member> members, MemberSlot slot) =>
    members.where((m) => m.slot == slot).firstOrNull ??
    Member(
      slot: slot,
      name: switch (slot) {
        MemberSlot.owner => '관리자',
        MemberSlot.partner => defaultPartnerName,
      },
    );

/// 두 사람의 이름표(하늘·바다처럼 화면에 보일 이름).
class Member {
  const Member({required this.slot, required this.name, this.photo});

  final MemberSlot slot;
  final String name;

  /// 프로필 사진. 없으면 null이고 [initial]을 그린다.
  final MemberPhoto? photo;

  /// 동그라미 안에 보일 첫 글자. 이름이 비어 있으면 빈 문자열.
  String get initial => String.fromCharCodes(name.trim().runes.take(1));

  @override
  bool operator ==(Object other) =>
      other is Member &&
      other.slot == slot &&
      other.name == name &&
      other.photo == photo;

  @override
  int get hashCode => Object.hash(slot, name, photo);
}

/// 이름표가 가리키는 프로필 사진(Firestore 이름표의 `photo` 포인터 + 그 이름표가 있는 가계부).
///
/// 사진 파일은 가계부·자리·[uid]·[revision]으로 정해지는 경로에 있고, 사진을 바꿀 때마다 [revision]이 새로 생긴다.
/// 그래서 같은 값이면 같은 사진이다. [uid]는 사진을 올린 사람이다. 그 사람이 지금 그 자리에 없으면(나감) 보여주지 않는다.
class MemberPhoto {
  const MemberPhoto({
    required this.ledgerId,
    required this.uid,
    required this.revision,
  });

  /// 이 이름표가 있는 가계부. 읽은 문서의 경로에서 얻는다.
  final String ledgerId;
  final String uid;
  final String revision;

  @override
  bool operator ==(Object other) =>
      other is MemberPhoto &&
      other.ledgerId == ledgerId &&
      other.uid == uid &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(ledgerId, uid, revision);
}

/// 사진 revision 모양: 32자리 소문자 16진수. `firestore.rules`의 validMemberPhoto, `storage.rules`의 validPath와 같다.
final memberPhotoRevisionPattern = RegExp(r'^[0-9a-f]{32}$');

/// 사진 경로에 들어가는 uid 모양. 규칙과 같다. 이 모양이 아닌 uid는 사진을 올릴 수 없다.
final memberPhotoUidPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

/// 올릴 프로필 사진(PNG)의 최대 크기. `storage.rules`의 create 규칙과 같다(512 KiB).
const memberPhotoMaxBytes = 512 * 1024;

/// 프로필 사진을 올리거나 지울 수 없는 이유(`memberPhotoProblemOf`, ledger.dart).
enum MemberPhotoProblem {
  /// 내 자리가 아니거나 보기 전용이다(또는 사진 경로에 쓸 수 없는 uid).
  notAllowed,

  /// 사진이 비었다.
  empty,

  /// [memberPhotoMaxBytes]보다 크다.
  tooLarge,
}
