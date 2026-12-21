import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/model/deletion_feedback.dart';
import '../../domain/repository/auth_repository.dart';
import '../../domain/repository/settings_repository.dart';
import '../../domain/usecase/auth/delete_account_use_case.dart';

/// 탈퇴하지 못한 이유. 스낵바로 한 번 알린다.
enum DeleteAccountFailure {
  /// 다시 로그인할 때 다른 계정을 골랐다.
  wrongAccount,

  /// 가계부에서 나가기는 온라인에서만 된다.
  offline,
  failed,
}

/// 회원 탈퇴 화면 상태. 문구는 넣지 않는다.
@immutable
class DeleteAccountState {
  const DeleteAccountState({
    this.reason,
    this.detail = '',
    this.agreed = false,
    this.deleting = false,
    this.failure,
  });

  /// 고른 탈퇴 사유. 아직 고르지 않았으면 null.
  final DeletionReason? reason;

  /// 기타 칸에 적은 글(앞뒤 공백을 빼지 않은 그대로). 기타가 아니면 남기지 않는다.
  final String detail;

  /// "내용을 모두 확인했고 탈퇴에 동의해요"를 체크했는지.
  final bool agreed;

  /// 다시 로그인하고 가계부에서 나가 계정을 지우는 중이다.
  final bool deleting;

  /// 화면이 알린 뒤 [DeleteAccountNotifier.failureShown]으로 끈다.
  final DeleteAccountFailure? failure;

  /// 고른 사유와 기타 칸의 문제. 없으면 null.
  DeletionFeedbackProblem? get problem =>
      deletionFeedbackProblemOf(reason, detail);

  /// 탈퇴하기를 누를 수 있는지. 사유가 올바르고 동의했으며 지우는 중이 아니어야 한다.
  bool get canSubmit => !deleting && agreed && problem == null;

  DeleteAccountState _copyWith({
    DeletionReason? reason,
    String? detail,
    bool? agreed,
    bool? deleting,
  }) => DeleteAccountState(
    reason: reason ?? this.reason,
    detail: detail ?? this.detail,
    agreed: agreed ?? this.agreed,
    deleting: deleting ?? this.deleting,
    failure: failure,
  );

  @override
  bool operator ==(Object other) =>
      other is DeleteAccountState &&
      other.reason == reason &&
      other.detail == detail &&
      other.agreed == agreed &&
      other.deleting == deleting &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(reason, detail, agreed, deleting, failure);
}

final deleteAccountNotifierProvider =
    NotifierProvider.autoDispose<DeleteAccountNotifier, DeleteAccountState>(
      DeleteAccountNotifier.new,
    );

/// 회원 탈퇴 화면의 Notifier. 사유와 동의를 받아 탈퇴한다(`DeleteAccountUseCase`).
///
/// 탈퇴하면 로그아웃 상태가 되어 화면 이동 규칙(router.dart)이 로그인 화면으로 옮기고, 이 Notifier도 해제된다.
/// 그래서 탈퇴한 결과는 상태가 아니라 [deleteAccount]의 돌려준 값으로 알린다.
class DeleteAccountNotifier extends Notifier<DeleteAccountState> {
  @override
  DeleteAccountState build() => const DeleteAccountState();

  /// 탈퇴 사유를 고른다. 지우는 중에는 바꾸지 않는다.
  void selectReason(DeletionReason reason) {
    if (state.deleting) return;
    state = state._copyWith(reason: reason);
  }

  /// 기타 칸에 적은 글을 받는다. 지우는 중에는 바꾸지 않는다.
  void setDetail(String detail) {
    if (state.deleting) return;
    state = state._copyWith(detail: detail);
  }

  /// 동의 체크를 켜거나 끈다. 지우는 중에는 바꾸지 않는다.
  void setAgreed(bool agreed) {
    if (state.deleting) return;
    state = state._copyWith(agreed: agreed);
  }

  /// 고른 사유를 남기고, 다시 로그인한 뒤 내 가계부 모두에서 나가 계정을 지운다. 지웠으면 true.
  ///
  /// 사유가 올바르지 않거나 동의하지 않았거나 지우는 중이면 아무것도 하지 않고 false다.
  /// 다시 로그인을 취소하면 아무것도 바꾸지 않고 false다. 실패하면 [DeleteAccountState.failure]로 알리고 false다.
  /// 어느 경우든 고른 사유·적은 글·동의는 그대로 둔다.
  Future<bool> deleteAccount() async {
    final uid = ref.read(authUserProvider).value?.uid;
    final ledgers = ref.read(myLedgersProvider).value;
    final reason = state.reason;
    if (!state.canSubmit || reason == null || uid == null || ledgers == null) {
      return false;
    }
    final feedback = deletionFeedbackOf(reason, state.detail);
    state = DeleteAccountState(
      reason: reason,
      detail: state.detail,
      agreed: state.agreed,
      deleting: true,
    );
    // 가계부에서 다 나가도 계정을 지울 때까지 시작 화면으로 옮기지 않게 한다. 실패를 알린 뒤에 끈다.
    // 지우면 이 Notifier가 먼저 해제될 수 있어서 미리 잡아 둔다(로그인한 사람이 바뀌면 저절로 꺼진다).
    final deletingAccount = ref.read(deletingAccountProvider.notifier)..start();
    try {
      final result = await ref
          .read(authUseCasesProvider)
          .deleteAccount(
            uid: uid,
            ledgerIds: [for (final l in ledgers) l.id],
            feedback: feedback,
          );
      if (ref.mounted) state = state._copyWith(deleting: false);
      // 사유 문제는 화면이 먼저 막아서(canSubmit) 여기까지 오지 않는다. 오면 아무것도 바꾸지 않은 것이다.
      return switch (result) {
        AccountDeleted() => true,
        ReauthCancelled() || FeedbackRejected() => false,
      };
    } on AccountDeletionException catch (e) {
      if (!ref.mounted) return false;
      _fail(switch (e.reason) {
        AccountDeletionFailure.wrongAccount =>
          DeleteAccountFailure.wrongAccount,
      });
    } on SettingsWriteException catch (e) {
      if (!ref.mounted) return false;
      _fail(switch (e.reason) {
        SettingsWriteFailure.offline => DeleteAccountFailure.offline,
        SettingsWriteFailure.notFound => DeleteAccountFailure.failed,
      });
    } on Exception catch (e) {
      debugPrint('탈퇴 실패: $e');
      if (!ref.mounted) return false;
      _fail(DeleteAccountFailure.failed);
    } finally {
      deletingAccount.end();
    }
    return false;
  }

  /// 화면이 실패를 알린 뒤 실패 표시를 끈다. 고른 것과 탈퇴 중인지는 그대로 둔다.
  void failureShown() => state = DeleteAccountState(
    reason: state.reason,
    detail: state.detail,
    agreed: state.agreed,
    deleting: state.deleting,
  );

  // 지우기를 멈추고 실패를 알린다. 고른 것은 그대로 둔다.
  void _fail(DeleteAccountFailure failure) => state = DeleteAccountState(
    reason: state.reason,
    detail: state.detail,
    agreed: state.agreed,
    failure: failure,
  );
}
