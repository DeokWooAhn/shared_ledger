import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/model/member.dart';
import '../../domain/model/name_problem.dart';
import '../../domain/repository/auth_repository.dart';

/// 스낵바로 알릴 일회성 실패.
enum NicknameFailure {
  save,

  /// 회원가입을 취소하려고 다시 로그인할 때 처음 로그인한 계정이 아닌 다른 계정을 골랐다.
  cancelWrongAccount,

  /// 회원가입을 취소하지 못했다(계정을 지우지 못했다).
  cancel,
}

/// 닉네임 화면 상태.
@immutable
class NicknameState {
  const NicknameState({
    this.saving = false,
    this.cancelling = false,
    this.problem,
    this.failure,
  });

  /// 저장하는 중인지. 그동안 저장 단추를 막는다.
  final bool saving;

  /// 회원가입을 취소하는(계정을 지우는) 중인지. 그동안 입력란·저장·뒤로 단추를 막는다.
  final bool cancelling;

  /// 입력란 아래에 보여 줄 문제.
  final NameProblem? problem;

  /// 스낵바로 알릴 실패. 화면이 알린 뒤 [NicknameNotifier.failureShown]으로 끈다.
  final NicknameFailure? failure;

  /// 저장하거나 회원가입을 취소하는 중이다.
  bool get busy => saving || cancelling;

  @override
  bool operator ==(Object other) =>
      other is NicknameState &&
      other.saving == saving &&
      other.cancelling == cancelling &&
      other.problem == problem &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(saving, cancelling, problem, failure);
}

final nicknameNotifierProvider =
    NotifierProvider.autoDispose<NicknameNotifier, NicknameState>(
      NicknameNotifier.new,
    );

/// 닉네임 화면의 Notifier. 정한 이름을 로그인 계정의 표시 이름으로 저장하거나, 회원가입을 취소한다.
///
/// 저장하면 정한 이름을 이번 로그인의 기록(`nicknameSessionProvider`)에 적고, 화면 이동 규칙(router.dart)이
/// 가계부 시작 화면(초대 링크로 왔으면 입장 화면)으로 옮긴다.
/// 회원가입을 취소하면 계정을 지워 로그아웃 상태가 되고, 화면 이동 규칙이 로그인 화면으로 옮긴다.
class NicknameNotifier extends Notifier<NicknameState> {
  @override
  NicknameState build() => const NicknameState();

  /// [name]을 닉네임으로 저장한다. 입력 문제는 [NicknameState.problem]으로,
  /// 저장하지 못하면 [NicknameState.failure]로 알린다.
  Future<void> save(String name) async {
    if (state.busy) return;
    final problem = nameProblemOf(name, maxLength: memberNameMaxLength);
    if (problem != null) {
      state = NicknameState(problem: problem);
      return;
    }
    state = const NicknameState(saving: true);
    try {
      final refused = await ref
          .read(authUseCasesProvider)
          .updateDisplayName(name);
      if (!ref.mounted) return;
      state = NicknameState(problem: refused);
      if (refused == null) {
        ref.read(nicknameSessionProvider.notifier).chosen(name);
      }
    } on Exception catch (e) {
      debugPrint('닉네임 저장 실패: $e');
      if (!ref.mounted) return;
      state = const NicknameState(failure: NicknameFailure.save);
    }
  }

  /// 회원가입을 취소한다. 방금 만든 계정을 지워 로그아웃 상태로 만든다(`CancelSignUpUseCase`).
  ///
  /// 지우면 화면 이동 규칙이 로그인 화면으로 옮기고 이 Notifier도 해제된다. 이번 실행의 로그인이 없거나 오래됐으면
  /// 한 번 더 로그인한 뒤 지우고, 그 로그인을 취소하면 조용히 원래대로 둔다. 실패하면 [NicknameState.failure]로 알린다.
  /// 저장·취소하는 중이거나, 로그인하지 않았거나, 내 가계부가 있거나 아직 모르면 아무것도 하지 않는다
  /// (가계부가 있는 사람의 계정을 이 길로 지우지 않는다).
  Future<void> cancelSignUp() async {
    if (state.busy) return;
    final uid = ref.read(authUserProvider).value?.uid;
    final ledgers = ref.read(myLedgersProvider).value;
    if (uid == null || ledgers == null || ledgers.isNotEmpty) return;
    state = const NicknameState(cancelling: true);
    try {
      await ref.read(authUseCasesProvider).cancelSignUp(uid: uid);
      if (!ref.mounted) return;
      state = const NicknameState();
    } on AccountDeletionException catch (e) {
      if (!ref.mounted) return;
      state = NicknameState(
        failure: switch (e.reason) {
          AccountDeletionFailure.wrongAccount =>
            NicknameFailure.cancelWrongAccount,
        },
      );
    } on Exception catch (e) {
      debugPrint('회원가입 취소 실패: ${e.runtimeType}');
      if (!ref.mounted) return;
      state = const NicknameState(failure: NicknameFailure.cancel);
    }
  }

  /// 이름을 고치면 이전 안내를 지운다.
  void nameEdited() {
    if (state.problem == null) return;
    state = NicknameState(
      saving: state.saving,
      cancelling: state.cancelling,
      failure: state.failure,
    );
  }

  /// 화면이 실패를 알린 뒤 부른다.
  void failureShown() => state = NicknameState(
    saving: state.saving,
    cancelling: state.cancelling,
    problem: state.problem,
  );
}
