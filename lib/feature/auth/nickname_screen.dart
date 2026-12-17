import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import '../../domain/model/member.dart';
import '../../domain/model/name_problem.dart';
import 'nickname_notifier.dart';

/// 닉네임 입력란 아래에 보여 줄 문구.
String nicknameProblemMessage(NameProblem problem) => switch (problem) {
  NameProblem.missing => '닉네임을 입력해 주세요.',
  NameProblem.tooLong => '닉네임은 $memberNameMaxLength자까지 쓸 수 있어요.',
  // 닉네임은 다른 이름과 겹쳐도 된다. 검사가 이 문제를 돌려주지 않지만 경우를 빠뜨리지 않으려고 둔다.
  NameProblem.taken => '같은 이름이 이미 있어요.',
};

String nicknameFailureMessage(NicknameFailure failure) => switch (failure) {
  NicknameFailure.save => '닉네임을 저장하지 못했어요.\n잠시 후 다시 시도해 주세요.',
  NicknameFailure.cancelWrongAccount => '처음 로그인한 계정으로 다시 로그인해 주세요.',
  NicknameFailure.cancel => '회원가입을 취소하지 못했어요.\n잠시 후 다시 시도해 주세요.',
};

/// 닉네임 설정 화면. 로그인했는데 가계부가 없으면 가계부 시작 전에 여기서 내 이름을 정한다.
///
/// 로그인 이름(10자로 자른 것)을 미리 채운다. 정한 이름은 새 가계부나 초대로 들어간 가계부의 내 이름표가 된다.
/// 저장하면 화면 이동 규칙(router.dart)이 가계부 시작 화면으로 옮긴다.
/// 로그아웃·탈퇴 단추는 두지 않는다. 이탈하는 길이라 첫 화면에 드러내지 않는다. 대신 뒤로 가면(왼쪽 위 단추,
/// Android 뒤로가기) 회원가입을 취소할지 묻고, 취소하면 방금 만든 계정을 지워 로그인 화면으로 간다(2026-12-17, 사용자 결정).
class NicknameScreen extends ConsumerStatefulWidget {
  const NicknameScreen({super.key});

  @override
  ConsumerState<NicknameScreen> createState() => _NicknameScreenState();
}

class _NicknameScreenState extends ConsumerState<NicknameScreen> {
  // 입력란 내용은 화면에만 필요한 상태라 위젯이 갖는다.
  late final _name = TextEditingController(
    text: suggestedNickname(ref.read(authUserProvider).value?.displayName),
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => ref.read(nicknameNotifierProvider.notifier).save(_name.text);

  // 회원가입을 취소할지 묻고, 취소한다고 하면 계정을 지운다. 지우면 router가 로그인 화면으로 옮긴다.
  Future<void> _confirmCancel() async {
    final notifier = ref.read(nicknameNotifierProvider.notifier);
    if (ref.read(nicknameNotifierProvider).busy) return;
    final cancel = await showDialog<bool>(
      context: context,
      builder: (_) => const _CancelSignUpDialog(),
    );
    if (cancel != true || !mounted) return;
    await notifier.cancelSignUp();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(nicknameNotifierProvider);
    final notifier = ref.read(nicknameNotifierProvider.notifier);
    ref.listen(nicknameNotifierProvider.select((s) => s.failure), (_, failure) {
      if (failure == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(keepAll(nicknameFailureMessage(failure)))),
      );
      notifier.failureShown();
    });
    final problem = state.problem;
    // 닉네임 화면은 뒤 스택이 없는 첫 화면이라 Android 뒤로가기는 앱을 닫는다. 대신 회원가입 취소를 묻는다.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_confirmCancel());
      },
      child: Scaffold(
        backgroundColor: theme.colorScheme.surfaceContainerLowest,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: state.cancelling
                        ? const SizedBox.square(
                            key: Key('nickname-cancelling'),
                            dimension: 48,
                            child: Center(child: _Progress()),
                          )
                        : IconButton(
                            key: const Key('nickname-back'),
                            tooltip: '회원가입 취소',
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            color: theme.colorScheme.onSurfaceVariant,
                            onPressed: state.busy ? null : _confirmCancel,
                            icon: const Icon(Icons.arrow_back),
                          ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    header: true,
                    child: Text(
                      keepAll('상대에게 보일 이름을 정해요'),
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    keepAll('나중에 설정에서 바꿀 수 있어요.'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  LabeledField(
                    label: '닉네임',
                    child: TextField(
                      key: const Key('nickname-field'),
                      controller: _name,
                      enabled: !state.busy,
                      maxLength: memberNameMaxLength,
                      decoration: InputDecoration(
                        counterText: '',
                        errorText: problem == null
                            ? null
                            : keepAll(nicknameProblemMessage(problem)),
                      ),
                      textInputAction: TextInputAction.done,
                      onChanged: (_) => notifier.nameEdited(),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                  const SizedBox(height: 28),
                  FilledButton(
                    key: const Key('nickname-save'),
                    onPressed: state.busy ? null : _save,
                    child: const Text('저장'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 회원가입 취소 확인 창. 계정 화면의 탈퇴 확인 창과 같은 모양이다.
class _CancelSignUpDialog extends StatelessWidget {
  const _CancelSignUpDialog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(keepAll('회원가입을 취소할까요?')),
      content: Text(
        keepAll('지금 로그인한 계정이 지워지고 로그인 화면으로 돌아가요.'),
        style: theme.textTheme.bodyMedium,
      ),
      actions: [
        TextButton(
          key: const Key('nickname-cancel-dismiss'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('계속 가입하기'),
        ),
        TextButton(
          key: const Key('nickname-cancel-confirm'),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('가입 취소'),
        ),
      ],
    );
  }
}

/// 뒤로 단추 자리의 작은 진행 표시.
class _Progress extends StatelessWidget {
  const _Progress();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
