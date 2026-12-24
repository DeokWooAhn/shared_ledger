import '../../model/deletion_feedback.dart';
import '../../repository/auth_repository.dart';
import '../../repository/deletion_feedback_repository.dart';
import '../../repository/ledger_repository.dart';
import '../../repository/notifications_repository.dart';
import '../../repository/push_repository.dart';
import '../../repository/settings_repository.dart';

/// 탈퇴한 결과. 실패는 예외로 던지고, 여기에는 끝까지 간 경우와 시작하지 않은 경우만 담는다.
sealed class DeleteAccountResult {
  const DeleteAccountResult();
}

/// 계정을 지웠다.
final class AccountDeleted extends DeleteAccountResult {
  const AccountDeleted();
}

/// 다시 로그인을 취소해 아무것도 바꾸지 않았다.
final class ReauthCancelled extends DeleteAccountResult {
  const ReauthCancelled();
}

/// 탈퇴 사유에 [problem]이 있어 다시 로그인도 하지 않았다. 화면이 먼저 막으므로 보통은 오지 않는다.
final class FeedbackRejected extends DeleteAccountResult {
  const FeedbackRejected(this.problem);

  final DeletionFeedbackProblem problem;

  @override
  bool operator ==(Object other) =>
      other is FeedbackRejected && other.problem == problem;

  @override
  int get hashCode => problem.hashCode;
}

/// 탈퇴하고 결과([DeleteAccountResult])를 돌려준다.
///
/// 0. 탈퇴 사유 [feedback]을 검사한다([deletionFeedbackProblemOf]). 문제가 있으면 아무것도 하지 않고 [FeedbackRejected]다.
///    남길 값은 [deletionFeedbackOf]로 다시 만든다(기타가 아니면 글을 버리고, 기타면 앞뒤 공백을 뺀다).
///    다시 로그인을 취소하면 아무것도 바꾸지 않고 [ReauthCancelled]다.
/// 1. 지금 로그인 방법으로 한 번 더 로그인해 본인인지 확인한다(Firebase가 최근 로그인을 요구한다).
/// 2. 내 가계부([ledgerIds]) 모두에서 나간다(`LeaveLedgerUseCase`와 같다). 함께 쓰는 가계부는 상대가 이어 쓰고
///    (관리자였으면 상대가 관리자가 된다), 혼자 쓰던 가계부는 모든 내역과 함께 지워진다. 그사이 이미 나간 가계부는 건너뛴다.
/// 3. 내 알림 토큰 목록과 알림 내역을 지우고 이 기기 토큰을 없앤다. 기기 토큰은 못 없애도 넘어간다(로그아웃과 같다).
/// 4. 탈퇴 사유를 익명으로 남긴다. 앞 단계가 실패해 다시 시도할 때 두 번 쌓이지 않게 계정을 지우기 바로 전에 남기고,
///    남기지 못해도(`DeletionFeedbackWriteException`) 탈퇴는 이어 간다(사유는 부가 정보다).
/// 5. 지우기 바로 전에 내 가계부 목록을 한 번 더 읽어, 그사이 같은 계정으로 다른 기기에서 만들거나 들어간 가계부에서도 나간다.
///    시작할 때 받은 [ledgerIds]만 보고 지우면 그 가계부에는 지워진 계정이 유일한 관리자로 남아 아무도 쓸 수 없다.
///    그런 가계부가 있었으면 그 알림이 3 뒤에 생겼을 수 있어, 나간 뒤 알림 내역을 한 번 더 지운다. 없었으면 다시 지우지 않는다
///    (사유를 남긴 뒤 실패할 수 있는 단계가 늘면 다시 시도할 때 사유가 두 번 쌓인다).
/// 6. 계정을 지운다. 성공하면 로그아웃 상태가 되어 화면 이동 규칙(router.dart)이 로그인 화면으로 옮긴다.
///
/// 다른 계정으로 다시 로그인하면 `AccountDeletionException`, 가계부에서 나가지 못하면 `SettingsWriteException`을 던진다.
/// 토큰 목록이나 알림 내역을 지우지 못하면 저장소의 실패를 그대로 던진다.
/// 어느 단계에서 실패해도 계정은 남아 있어 다시 시도할 수 있다.
class DeleteAccountUseCase {
  const DeleteAccountUseCase(
    this._auth,
    this._ledgers,
    this._push,
    this._feedback,
    this._notifications,
  );

  final AuthRepository _auth;
  final LedgerRepository _ledgers;
  final PushRepository _push;
  final DeletionFeedbackRepository _feedback;
  final NotificationsRepository _notifications;

  Future<DeleteAccountResult> call({
    required String uid,
    required Iterable<String> ledgerIds,
    required DeletionFeedback feedback,
  }) async {
    final detail = feedback.detail ?? '';
    final problem = deletionFeedbackProblemOf(feedback.reason, detail);
    if (problem != null) return FeedbackRejected(problem);
    // 기타가 아닌데 글이 있거나 글 앞뒤에 공백이 있으면 규칙이 받지 않으니, 남길 모양으로 다시 만든다.
    final normalized = deletionFeedbackOf(feedback.reason, detail);
    if (!await _auth.reauthenticate()) return const ReauthCancelled();
    await _leaveAll(uid, ledgerIds);
    // 계정을 지우면 내 문서를 지울 권한도 없어지니 그 전에 지운다. 토큰 문서를 지워도 하위 컬렉션인 알림 내역은 남아 따로 지운다.
    await _push.deleteTokens(uid);
    await _notifications.deleteAll(uid);
    await _push.forgetDevice();
    await _saveFeedback(normalized);
    final left = await _ledgers.watchMyLedgers(uid).first;
    if (left.isNotEmpty) {
      await _leaveAll(uid, [for (final ledger in left) ledger.id]);
      // 이 가계부의 알림은 앞에서 지운 뒤에 생겼을 수 있다. 나간 뒤에는 새로 생기지 않으니 나간 다음에 지운다.
      await _notifications.deleteAll(uid);
    }
    await _auth.deleteAccount();
    return const AccountDeleted();
  }

  // [ledgerIds]에서 모두 나간다.
  Future<void> _leaveAll(String uid, Iterable<String> ledgerIds) async {
    for (final ledgerId in ledgerIds) {
      try {
        await _ledgers.leave(ledgerId: ledgerId, uid: uid);
      } on SettingsWriteException catch (e) {
        // 그사이 다른 기기에서 나갔거나 가계부가 지워졌으면 나갈 것이 없다.
        if (e.reason != SettingsWriteFailure.notFound) rethrow;
      }
    }
  }

  // 사유를 남기고, 남겼으면 true. 남기지 못해도 탈퇴는 이어 가므로 그 실패만 false로 바꾼다.
  Future<bool> _saveFeedback(DeletionFeedback feedback) async {
    try {
      await _feedback.save(feedback);
      return true;
    } on DeletionFeedbackWriteException {
      return false;
    }
  }
}
