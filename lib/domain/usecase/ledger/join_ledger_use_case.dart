import '../../model/invite.dart';
import '../../repository/ledger_repository.dart';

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
class JoinLedgerUseCase {
  const JoinLedgerUseCase(
    this._ledgers, {
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? Future<void>.delayed;

  final LedgerRepository _ledgers;
  final Future<void> Function(Duration) _wait;

  Future<InviteCodeProblem?> call({
    required String input,
    required String uid,
  }) async {
    final problem = inviteCodeProblemOf(input);
    if (problem != null) return problem;
    final code = normalizeInviteCode(input);
    for (var attempt = 0; ; attempt++) {
      try {
        await _ledgers.joinWithInvite(code: code, uid: uid);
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
}
