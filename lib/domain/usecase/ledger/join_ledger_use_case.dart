import '../../model/invite.dart';
import '../../model/member.dart';
import '../../model/name_problem.dart';
import '../../model/product_event.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/product_events_repository.dart';
import '../../repository/settings_repository.dart';

/// 서버에 닿지 못해 참여가 실패했을 때([JoinFailure.offline]) 다시 시도하기 전에 기다리는 시간.
/// 초대 링크로 앱이 막 켜지면 연결이 붙기까지 1~2초 걸린다.
const joinRetryDelays = [
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
];

/// 입력한 초대 코드로 [uid]가 가계부에 들어간다. 들어갔으면 null, 들어가지 못했으면 그 이유를 돌려준다.
///
/// 코드는 정리해서(공백·하이픈 빼고 대문자) 보낸다. 비었거나 모양이 다르면 서버에 묻지 않는다([inviteCodeProblemOf]).
/// 코드가 없거나 지났거나 자리가 없는 것([JoinFailure])도 문제로 바꿔 돌려준다.
/// 서버에 아직 닿지 않았으면 [joinRetryDelays]만큼 기다렸다가 다시 시도하고, 그래도 안 되면
/// 그 실패를 그대로 던진다. 예상하지 못한 오류도 그대로 던진다.
///
/// 들어간 뒤에는 내가 앉은 자리([LedgerRepository.mySlotIn])의 이름표를 [memberName](닉네임 화면에서 정한 이름)으로 바꾼다.
/// 이름표 이름처럼 [memberNameMaxLength]자로 자르고([suggestedNickname]), 비었거나 쓸 수 없는 이름이면 바꾸지 않는다(상대가 정한 '상대' 그대로).
/// 자리를 읽는 사이 설정 탭에서 내 이름표를 먼저 고쳤으면 그 이름을 덮지 않는다([SettingsRepository.nameJoinedSlot]).
/// 참여는 이미 끝났으므로 자리를 읽지 못하거나(null) 자리 찾기·이름표 쓰기가 어떤 [Exception]으로 실패해도 들어간 것으로 돌려준다.
class JoinLedgerUseCase {
  const JoinLedgerUseCase(
    this._ledgers,
    this._settings,
    this._events, {
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? Future<void>.delayed;

  final LedgerRepository _ledgers;
  final SettingsRepository _settings;
  final ProductEventsRepository _events;
  final Future<void> Function(Duration) _wait;

  Future<InviteCodeProblem?> call({
    required String input,
    required String uid,
    String? memberName,
  }) async {
    final problem = inviteCodeProblemOf(input);
    if (problem != null) return problem;
    final code = normalizeInviteCode(input);
    for (var attempt = 0; ; attempt++) {
      try {
        final ledgerId = await _ledgers.joinWithInvite(code: code, uid: uid);
        _events.log(const LedgerJoined());
        // 여기부터는 참여가 끝난 뒤다. 이름표 단계의 실패로 참여를 실패라고 알리지 않는다.
        try {
          await _renameMySlot(
            ledgerId: ledgerId,
            memberName: memberName,
            uid: uid,
          );
        } on Exception {
          // 참여는 이미 끝났고 이름표는 설정 탭에서 다시 바꿀 수 있다. 자리 찾기와 이름 바꾸기의 실패
          // (연결 없음, 권한 거부 같은 Firestore 오류)는 domain이 타입을 모르므로 Exception 전체를 넘어간다.
          // Error(프로그래머 오류)는 잡지 않는다.
        }
        return null;
      } on JoinLedgerException catch (e) {
        switch (e.reason) {
          case JoinFailure.notFound:
            return InviteCodeProblem.notFound;
          case JoinFailure.expired:
            return InviteCodeProblem.expired;
          case JoinFailure.unavailable:
            return InviteCodeProblem.unavailable;
          case JoinFailure.offline:
            if (attempt >= joinRetryDelays.length) rethrow;
            await _wait(joinRetryDelays[attempt]);
        }
      }
    }
  }

  Future<void> _renameMySlot({
    required String ledgerId,
    required String? memberName,
    required String uid,
  }) async {
    final name = suggestedNickname(memberName);
    if (nameProblemOf(name, maxLength: memberNameMaxLength) != null) return;
    // 자리를 읽지 못했으면(null) 이름표를 건드리지 않는다. 이름은 설정 탭에서 바꿀 수 있다.
    final slot = await _ledgers.mySlotIn(ledgerId: ledgerId, uid: uid);
    if (slot == null) return;
    await _settings.nameJoinedSlot(
      ledgerId: ledgerId,
      slot: slot,
      name: name,
      uid: uid,
    );
  }
}
