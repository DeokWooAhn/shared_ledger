import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/model/invite.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/year_month.dart';
import '../../domain/usecase/ledger/create_ledger_use_case.dart';

/// 진행 중인 동작.
enum LedgerStartAction { create, join }

/// 스낵바로 알릴 일회성 실패.
enum LedgerStartFailure { create, join }

/// 가계부 시작 화면 상태.
@immutable
class LedgerStartState {
  const LedgerStartState({this.pending, this.codeProblem, this.failure});

  /// 진행 중인 동작. null이면 아무것도 진행 중이 아니다.
  final LedgerStartAction? pending;

  /// 초대 코드 입력란 아래에 보여 줄 문제.
  final InviteCodeProblem? codeProblem;

  /// 스낵바로 알릴 실패. 화면이 알린 뒤 [LedgerStartNotifier.failureShown]으로 끈다.
  final LedgerStartFailure? failure;

  bool get busy => pending != null;

  @override
  bool operator ==(Object other) =>
      other is LedgerStartState &&
      other.pending == pending &&
      other.codeProblem == codeProblem &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(pending, codeProblem, failure);
}

final ledgerStartNotifierProvider =
    NotifierProvider.autoDispose<LedgerStartNotifier, LedgerStartState>(
      LedgerStartNotifier.new,
    );

/// 가계부 시작(만들기·입장 화면)의 Notifier. 새로 만들거나 초대 코드로 참여한다.
///
/// 성공하면 가계부 목록이 바뀌고 화면 이동 규칙(router.dart)이 홈으로 옮긴다.
class LedgerStartNotifier extends Notifier<LedgerStartState> {
  @override
  LedgerStartState build() => const LedgerStartState();

  /// 나를 관리자로 하는 가계부를 처음 쓸 달 [firstMonth], 한 달의 시작일 [monthStartDay](1이면 달력대로,
  /// 2~28이면 월급날부터)와 함께 만든다. 이름 검사는 화면의 폼이 끝낸 뒤 부른다.
  /// 이름 정리와 이름표의 내 이름은 `CreateLedgerUseCase`가 정한다.
  /// 입장([join])처럼 이번 로그인에서 정한 닉네임을 먼저 쓰고, 없으면 로그인 계정의 표시 이름을 쓴다.
  Future<void> create(
    String name, {
    required YearMonth firstMonth,
    int monthStartDay = ledgerCalendarStartDay,
  }) async {
    final user = ref.read(authUserProvider).value;
    if (state.busy || user == null) return;
    state = LedgerStartState(
      pending: LedgerStartAction.create,
      codeProblem: state.codeProblem,
    );
    // 가계부 목록이 생성 결과보다 먼저 갱신되면 이미 홈으로 이동했을 수 있다.
    final link = ref.keepAlive();
    try {
      final result = await ref
          .read(ledgerUseCasesProvider)
          .createLedger(
            name: name,
            owner: user,
            firstMonth: firstMonth,
            memberName: ref.read(nicknameSessionProvider).nickname,
            monthStartDay: monthStartDay,
          );
      if (!ref.mounted) return;
      switch (result) {
        case LedgerCreated(:final id):
          if (ref.read(authUserProvider).value?.uid == user.uid) {
            ref.read(inviteSuggestionProvider.notifier).suggest(id);
          }
          state = LedgerStartState(codeProblem: state.codeProblem);
        case LedgerCreateRejected(:final problem):
          // 화면은 고를 수 있는 시작일만 보여서 보통은 오지 않는다. 오면 만들기 실패와 같게 알린다.
          debugPrint('가계부 만들기 거절: $problem');
          state = LedgerStartState(
            codeProblem: state.codeProblem,
            failure: LedgerStartFailure.create,
          );
      }
    } on Exception catch (e) {
      debugPrint('가계부 만들기 실패: $e');
      if (!ref.mounted) return;
      state = LedgerStartState(
        codeProblem: state.codeProblem,
        failure: LedgerStartFailure.create,
      );
    } finally {
      link.close();
    }
  }

  /// 입력한 초대 코드로 참여한다. 입력 문제와 참여 실패는 [LedgerStartState.codeProblem]으로,
  /// 예상하지 못한 오류는 [LedgerStartState.failure]로 알린다.
  ///
  /// 모양이 다른 코드는 서버에 묻지 않고 바로 알린다([inviteCodeProblemOf]).
  /// 들어가면 내 이름표를 이번 로그인에서 닉네임 화면에서 정한 이름으로 바꾼다(`JoinLedgerUseCase`).
  /// 표시 이름 변경이 로그인 사용자 흐름으로 아직 오지 않았을 수 있어 정한 이름을 먼저 쓰고, 없으면 로그인 계정의 표시 이름을 쓴다.
  ///
  /// 들어간 뒤에는 초대한 사람처럼 알림 권한을 묻고 이 기기를 등록한다(2026-12-24). 허락하지 않거나 등록하지 못해도 참여는 그대로다.
  Future<void> join(String input) async {
    final user = ref.read(authUserProvider).value;
    if (state.busy || user == null) return;
    final problem = inviteCodeProblemOf(input);
    if (problem != null) {
      state = LedgerStartState(codeProblem: problem);
      return;
    }
    state = const LedgerStartState(pending: LedgerStartAction.join);
    // 가계부 목록이 참여 결과보다 먼저 갱신되면 이미 홈으로 이동했을 수 있다. 알림까지 묻고 놓는다.
    final link = ref.keepAlive();
    try {
      final refused = await ref
          .read(ledgerUseCasesProvider)
          .joinLedger(
            input: input,
            uid: user.uid,
            memberName:
                ref.read(nicknameSessionProvider).nickname ?? user.displayName,
          );
      if (!ref.mounted) return;
      state = LedgerStartState(codeProblem: refused);
      if (refused == null) await _enablePush(user.uid);
    } on Exception catch (e) {
      debugPrint('가계부 참여 실패: $e');
      if (!ref.mounted) return;
      state = const LedgerStartState(failure: LedgerStartFailure.join);
    } finally {
      link.close();
    }
  }

  // 알림은 덤이다. 실패해도 알리지 않는다(이미 들어왔고, 알림 화면에서 다시 켤 수 있다).
  Future<void> _enablePush(String uid) async {
    // 그사이 로그아웃했거나 다른 계정으로 바뀌었으면 그 사람 이름으로 등록하지 않는다.
    if (ref.read(authUserProvider).value?.uid != uid) return;
    try {
      await ref.read(pushUseCasesProvider).enablePush(uid: uid);
    } on Exception catch (e) {
      debugPrint('알림 등록 실패: $e');
    }
  }

  /// 초대 코드를 고치면 이전 안내를 지운다.
  void codeEdited() {
    if (state.codeProblem == null) return;
    state = LedgerStartState(pending: state.pending, failure: state.failure);
  }

  /// 화면이 실패를 알린 뒤 부른다.
  void failureShown() => state = LedgerStartState(
    pending: state.pending,
    codeProblem: state.codeProblem,
  );
}
