import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/model/member.dart';
import '../../domain/model/name_problem.dart';

/// 스낵바로 알릴 일회성 실패.
enum NicknameFailure { save }

/// 닉네임 화면 상태.
@immutable
class NicknameState {
  const NicknameState({this.saving = false, this.problem, this.failure});

  /// 저장하는 중인지. 그동안 저장 단추를 막는다.
  final bool saving;

  /// 입력란 아래에 보여 줄 문제.
  final NameProblem? problem;

  /// 스낵바로 알릴 실패. 화면이 알린 뒤 [NicknameNotifier.failureShown]으로 끈다.
  final NicknameFailure? failure;

  @override
  bool operator ==(Object other) =>
      other is NicknameState &&
      other.saving == saving &&
      other.problem == problem &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(saving, problem, failure);
}

final nicknameNotifierProvider =
    NotifierProvider.autoDispose<NicknameNotifier, NicknameState>(
      NicknameNotifier.new,
    );

/// 닉네임 화면의 Notifier. 정한 이름을 로그인 계정의 표시 이름으로 저장한다.
///
/// 저장하면 정한 이름을 이번 로그인의 기록(`nicknameSessionProvider`)에 적고, 화면 이동 규칙(router.dart)이
/// 가계부 시작 화면(초대 링크로 왔으면 입장 화면)으로 옮긴다.
class NicknameNotifier extends Notifier<NicknameState> {
  @override
  NicknameState build() => const NicknameState();

  /// [name]을 닉네임으로 저장한다. 입력 문제는 [NicknameState.problem]으로,
  /// 저장하지 못하면 [NicknameState.failure]로 알린다.
  Future<void> save(String name) async {
    if (state.saving) return;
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

  /// 이름을 고치면 이전 안내를 지운다.
  void nameEdited() {
    if (state.problem == null) return;
    state = NicknameState(saving: state.saving, failure: state.failure);
  }

  /// 화면이 실패를 알린 뒤 부른다.
  void failureShown() =>
      state = NicknameState(saving: state.saving, problem: state.problem);
}
