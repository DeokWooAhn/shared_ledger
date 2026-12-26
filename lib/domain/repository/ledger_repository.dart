import '../model/holidays.dart';
import '../model/invite.dart';
import '../model/ledger.dart';
import '../model/member.dart';
import '../model/month_ledger.dart';
import '../model/year_month.dart';

/// 초대 코드로 참여하지 못한 이유.
enum JoinFailure {
  /// 코드가 없거나 관리자가 지웠다.
  notFound,

  /// 유효기간이 지났다.
  expired,

  /// 두 명이 다 찼거나 그사이 가계부가 없어졌다. 보안 규칙이 참여를 거부한 경우다.
  unavailable,

  /// 서버에 아직 닿지 않아 초대 코드를 읽지 못했다. 초대 링크로 앱이 막 켜졌을 때처럼
  /// 연결이 곧 붙는 경우가 많아, 참여는 조금 기다렸다가 다시 시도한다([JoinLedgerUseCase]).
  offline,
}

class JoinLedgerException implements Exception {
  const JoinLedgerException(this.reason);

  final JoinFailure reason;

  @override
  String toString() => 'JoinLedgerException($reason)';
}

abstract interface class LedgerRepository {
  /// 내가 속한 가계부 목록. 먼저 만든 가계부가 앞에 온다.
  ///
  /// 첫 값은 기기 캐시일 수 있다. 서버의 지금 목록이 꼭 필요하면 [fetchMyLedgers]를 쓴다.
  Stream<List<Ledger>> watchMyLedgers(String uid);

  /// 내가([uid]) 속한 가계부 목록을 기기 캐시가 아니라 서버에서 한 번 읽는다. 순서는 [watchMyLedgers]와 같다.
  ///
  /// 탈퇴처럼 다른 기기에서 막 들어간 가계부까지 빠뜨리면 안 될 때 쓴다. 서버에서 확인하지 못하면(연결 없음, 시간 초과)
  /// 캐시로 대신하지 않고 `SettingsWriteException`(`SettingsWriteFailure.offline`)으로 실패한다(settings_repository.dart).
  Future<List<Ledger>> fetchMyLedgers(String uid);

  /// 나를 관리자로 하는 가계부를 만들고 id를 돌려준다.
  ///
  /// 기본 설정(이름표 두 장, 기본 분류·결제수단)도 같이 만든다. 이름표의 내 이름은 [ownerName]이다.
  /// 처음 쓸 달 [firstMonth]를 가계부의 달 목록에 넣어 만든다. 이번 달이라도 저절로 생기지 않는다.
  /// 한 달의 시작일은 [monthStartDay]다(1이면 달력대로, [Ledger.monthStartDay]).
  /// 둘 중 하나만 생기는 일이 없게 한 번의 일괄 쓰기로 한다.
  Future<String> create({
    required String name,
    required String ownerUid,
    required String ownerName,
    required YearMonth firstMonth,
    int monthStartDay = ledgerCalendarStartDay,
  });

  /// [ledgerId]에 [role]로 들어올 사람을 위한 초대 코드를 만든다. 관리자만 할 수 있다.
  Future<Invite> createInvite({
    required String ledgerId,
    required MemberRole role,
    required String createdBy,
  });

  /// 초대 코드로 가계부에 들어가고, 들어간 가계부 id를 돌려준다. 들어가지 못하면 [JoinLedgerException]을 던진다.
  ///
  /// 들어간 뒤에 가계부를 읽지 않는다. 내 이름표 자리는 [mySlotIn]으로 따로 묻는다.
  Future<String> joinWithInvite({required String code, required String uid});

  /// [ledgerId] 가계부에서 [uid]가 앉은 이름표 자리([Ledger.slotOf]). 구성원이 아니면 null.
  ///
  /// 참여한 뒤 내 이름표를 바꿀 자리를 찾는 데 쓴다. 가계부를 읽지 못하면(연결 없음 등) 던지지 않고 null을 돌려준다.
  Future<MemberSlot?> mySlotIn({required String ledgerId, required String uid});

  /// 가계부 이름을 [name]으로 바꾼다. 관리자([uid])만 할 수 있다(규칙의 ownerManages).
  ///
  /// 다른 설정처럼 온라인에서만 되고 변경 기록을 같이 남긴다. 연결이 없으면 `SettingsWriteException`(`SettingsWriteFailure.offline`),
  /// 가계부가 없어졌으면 `SettingsWriteFailure.notFound`로 실패한다(settings_repository.dart).
  Future<void> rename({
    required String ledgerId,
    required String name,
    required String uid,
  });

  /// 가계부의 한 달의 시작일을 [startDay](1이면 달력대로, 2~[ledgerMonthStartDayMax]면 월급날부터)로 바꾼다.
  /// **관리자([uid])만** 할 수 있다(규칙의 ownerManages, [Ledger.canChangeMonthStartDay]). 다른 구성원은 보기만 한다.
  ///
  /// 이미 적은 항목의 날짜는 옮기지 않는다. 대신 [redateMonths](새 기준의 이번 달·다음 달)의 [templateIds] 반복 설정의 항목
  /// (고정 지출·고정 수입) 가운데 지급 전·받기 전이고 자동 완료한 적 없는 것([redatesFixed])의 예정일을 새 기준
  /// ([holidays]와 [startDay])으로 다시 정한다. 반복 설정은 그사이 상대가 매달 예정일을 고쳤을 수 있어 서버의 지금 값을
  /// 같은 트랜잭션에서 다시 읽고, 없어진 반복 설정과 그달에 없거나 휴지통에 있는 항목은 건너뛴다.
  ///
  /// 시작일과 예정일 다시 정하기는 **한 트랜잭션**이다. 실패하면 아무것도 바뀌지 않는다. 서버의 지금 시작일이 [startDay]와
  /// 같으면 가계부 문서는 쓰지 않고 예정일 다시 정하기만 한다.
  ///
  /// 다른 설정처럼 온라인에서만 된다. 연결이 없으면 `SettingsWriteException`
  /// (`SettingsWriteFailure.offline`), 가계부가 없어졌으면 `SettingsWriteFailure.notFound`로 실패한다(settings_repository.dart).
  /// 변경 기록은 남기지 않는다.
  Future<void> setMonthStartDay({
    required String ledgerId,
    required int startDay,
    required String uid,
    List<YearMonth> redateMonths = const [],
    List<String> templateIds = const [],
    Holidays holidays = const Holidays(),
  });

  /// 내가([uid]) [ledgerId] 가계부에서 나가고, 무슨 일이 일어났는지 돌려준다.
  ///
  /// 무엇을 할지는 트랜잭션에서 읽은 서버의 지금 가계부로 정한다([Ledger.leaveOutcomeOf]). 초대로 들어온 사람은 그냥 나가고,
  /// 관리자는 남은 사람에게 관리자를 넘기며, 혼자 쓰던 관리자는 구성원을 비운다(서버 함수가 가계부와 모든 내역을 지운다).
  /// 상대를 두고 나가는 관리자·편집자는 변경 기록을 같은 트랜잭션으로 남긴다(보기 전용은 규칙상 남길 수 없다).
  ///
  /// 다른 설정처럼 온라인에서만 된다. 연결이 없으면 `SettingsWriteException`(`SettingsWriteFailure.offline`),
  /// 이미 나갔거나 가계부가 없어졌으면 `SettingsWriteFailure.notFound`로 실패한다(settings_repository.dart).
  Future<LeaveOutcome> leave({required String ledgerId, required String uid});

  /// 목록을 아직 모으지 않은 가계부([Ledger.months]가 null)에 항목 있는 달 [months]를 처음 적는다.
  ///
  /// 그사이 상대가 더한 달은 지우지 않고 합친다. 서버에서 읽어 합치는 트랜잭션이라 온라인에서만 되고,
  /// 쓰기 권한이 있는 사람만 할 수 있다(규칙의 recordsMonths). 변경 기록은 남기지 않는다.
  Future<void> recordMonths({
    required String ledgerId,
    required Iterable<YearMonth> months,
  });
}
