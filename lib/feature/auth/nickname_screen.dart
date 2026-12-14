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
};

/// 닉네임 설정 화면. 로그인했는데 가계부가 없으면 가계부 시작 전에 여기서 내 이름을 정한다.
///
/// 로그인 이름(10자로 자른 것)을 미리 채운다. 정한 이름은 새 가계부나 초대로 들어간 가계부의 내 이름표가 된다.
/// 저장하면 화면 이동 규칙(router.dart)이 가계부 시작 화면으로 옮긴다.
/// 닉네임을 정하지 않고도 계정 화면([openAccount])에서 로그아웃하거나 탈퇴할 수 있다.
class NicknameScreen extends ConsumerStatefulWidget {
  const NicknameScreen({required this.openAccount, super.key});

  /// 계정 화면(로그인 방법·로그아웃·탈퇴)을 연다. 뒤로 가면 이 화면으로 돌아온다.
  final void Function(BuildContext context) openAccount;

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
    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLowest,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
              children: [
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
                    enabled: !state.saving,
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
                  onPressed: state.saving ? null : _save,
                  child: const Text('저장'),
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    key: const Key('nickname-account'),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () => widget.openAccount(context),
                    child: const Text('로그아웃·탈퇴하기'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
