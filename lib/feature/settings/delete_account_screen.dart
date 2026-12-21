import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import '../../core/widget/tab_page.dart';
import '../../domain/model/deletion_feedback.dart';
import 'delete_account_notifier.dart';
import 'setting_list.dart';

/// 탈퇴 사유 고르기의 선택지 이름.
String deletionReasonLabel(DeletionReason reason) => switch (reason) {
  DeletionReason.rarelyUsed => '자주 쓰지 않아요',
  DeletionReason.partnerStopped => '함께 쓰던 사람이 쓰지 않아요',
  DeletionReason.hardToUse => '쓰기 불편해요',
  DeletionReason.missingFeature => '필요한 기능이 없어요',
  DeletionReason.switchedApp => '다른 가계부로 옮겨요',
  DeletionReason.tooManyErrors => '오류가 잦아요',
  DeletionReason.other => '기타',
};

/// 탈퇴하지 못했을 때의 안내.
String deleteAccountFailureMessage(DeleteAccountFailure failure) =>
    switch (failure) {
      DeleteAccountFailure.wrongAccount =>
        '지금 계정과 다른 계정으로 로그인했어요.\n탈퇴할 계정으로 다시 시도해 주세요.',
      DeleteAccountFailure.offline =>
        '인터넷에 연결된 뒤에 다시 시도해 주세요.\n탈퇴는 연결돼 있을 때만 돼요.',
      DeleteAccountFailure.failed => '탈퇴하지 못했어요.\n잠시 후 다시 시도해 주세요.',
    };

/// 탈퇴 전 확인 항목: 지워지는 것과 남는 것. 나가기 UseCase·보안 규칙으로 확인되는 것만 적는다.
const _deletionNotices = [
  '계정이 지워지고 되살릴 수 없어요.',
  '혼자 쓰는 가계부는 모든 내역과 함께 지워져요.',
  '함께 쓰는 가계부는 상대가 이어서 쓰고, 내가 적은 내역도 남아요.',
  '내가 관리자였다면 상대가 관리자가 돼요.',
  '같은 계정으로 다시 가입해도 지운 내용은 돌아오지 않아요.',
];

/// 회원 탈퇴 페이지(2026-12-21). 설정의 '계정' 묶음 → '회원 탈퇴'로 들어온다(탭 막대는 그대로 보인다).
/// 가계부가 없으면 가계부 시작 화면의 톱니바퀴 → 설정 → '회원 탈퇴'로 들어온다.
///
/// 위에서부터 지워지는 것과 남는 것, 탈퇴하는 이유(하나 고르기, 기타면 직접 적기), 한 번 더 로그인한다는 안내,
/// 맨 아래 동의 체크와 탈퇴하기 단추를 둔다. 사유가 올바르고 동의해야 누를 수 있고, 확인 창은 더 띄우지 않는다.
/// 누르면 한 번 더 로그인한 뒤 사유를 익명으로 남기고 내 가계부에서 모두 나가 계정을 지운다(`DeleteAccountNotifier`).
/// 지우면 로그인 화면으로 간다. 지우는 동안에는 고른 것을 바꾸거나 뒤로 갈 수 없다.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({this.backTooltip = '설정으로 돌아가기', super.key});

  /// 뒤로 단추의 설명.
  final String backTooltip;

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _detail = TextEditingController();

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  // 탈퇴한다. 지우면 이 화면이 사라지므로 알림은 미리 잡은 messenger로 띄운다.
  Future<void> _delete() async {
    final notifier = ref.read(deleteAccountNotifierProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    if (!await notifier.deleteAccount()) return;
    messenger.showSnackBar(
      SnackBar(
        key: const Key('account-deleted'),
        content: Text(keepAll('탈퇴했어요.\n그동안 고마웠어요.')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(deleteAccountNotifierProvider);
    final notifier = ref.read(deleteAccountNotifierProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    ref.listen(deleteAccountNotifierProvider.select((s) => s.failure), (
      _,
      failure,
    ) {
      if (failure == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('account-failure'),
          content: Text(keepAll(deleteAccountFailureMessage(failure))),
        ),
      );
      notifier.failureShown();
    });
    final deleting = state.deleting;
    return PopScope(
      // 지우는 동안에는 뒤로 가지 않는다.
      canPop: !deleting,
      child: TabPage(
        dismissKeyboardOnDrag: true,
        header: SubPageTitle('회원 탈퇴', backTooltip: widget.backTooltip),
        children: [
          Text(
            keepAll('탈퇴하기 전에 아래 내용을 꼭 확인해 주세요.'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          const _NoticeCard(),
          // 인앱 결제를 붙이면 여기에 결제 안내를 넣는다(2026-12-21 사용자 결정).
          const SizedBox(height: 24),
          RadioGroup<DeletionReason>(
            groupValue: state.reason,
            onChanged: (reason) {
              if (reason != null) notifier.selectReason(reason);
            },
            child: SettingGroup(
              title: '탈퇴하는 이유',
              footer: [
                if (state.reason == DeletionReason.other)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    // 힌트는 글을 적으면 사라지므로 이름표를 따로 붙인다(화면 읽기 도구가 칸의 용도를 읽는다).
                    child: LabeledField(
                      label: '기타 이유',
                      child: TextField(
                        key: const Key('delete-reason-detail'),
                        controller: _detail,
                        enabled: !deleting,
                        minLines: 3,
                        maxLines: 6,
                        keyboardType: TextInputType.multiline,
                        decoration: InputDecoration(
                          hintText: '탈퇴하는 이유를 알려 주세요',
                          // maxLength의 글자 수(보이는 글자 단위) 대신 검사·보안 규칙과 같은 단위로 센다.
                          // 이모지는 한 개가 두 자다. 넘으면 자르지 않고 아래 안내와 꺼진 단추로 알린다.
                          counterText:
                              '${deletionDetailLengthOf(state.detail)}/$deletionDetailMaxLength',
                          errorText:
                              state.problem ==
                                  DeletionFeedbackProblem.detailTooLong
                              ? keepAll('$deletionDetailMaxLength자까지 적을 수 있어요.')
                              : null,
                        ),
                        onChanged: notifier.setDetail,
                        // 휴대폰에서는 바깥을 눌러도 키보드가 그대로라, 입력란 밖을 누르면 내린다.
                        onTapOutside: (_) => FocusScope.of(context).unfocus(),
                      ),
                    ),
                  ),
                if (state.reason == DeletionReason.other)
                  // 적은 글은 계정과 따로 남고 탈퇴 뒤에는 지울 수 없어서, 개인 정보를 적지 않게 알린다.
                  // 입력란의 도움말 자리는 글자 수와 나눠 써서 큰 글자에서 잘리므로 따로 둔다.
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 8),
                    child: Text(
                      keepAll(
                        '이름이나 연락처는 적지 말아 주세요. 적은 내용은 누가 썼는지 모르게 따로 보관돼요.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
              children: [
                for (final reason in DeletionReason.values)
                  RadioListTile<DeletionReason>(
                    key: Key('delete-reason-${reason.name}'),
                    value: reason,
                    enabled: !deleting,
                    title: Text(
                      keepAll(deletionReasonLabel(reason)),
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            keepAll('탈퇴하기를 누르면 확인을 위해 한 번 더 로그인해요.'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          // 사유 묶음(SettingGroup)과 같은 여백 없는 카드·같은 글자로 두어 체크 상자와 글이 위 라디오와 나란히 선다.
          Card(
            clipBehavior: Clip.antiAlias,
            child: CheckboxListTile(
              key: const Key('delete-agree'),
              controlAffinity: ListTileControlAffinity.leading,
              value: state.agreed,
              onChanged: deleting
                  ? null
                  : (agreed) => notifier.setAgreed(agreed ?? false),
              title: Text(
                keepAll('위 내용을 모두 확인했고 탈퇴에 동의해요.'),
                style: theme.textTheme.bodyLarge,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('delete-account-confirm'),
            // 되돌릴 수 없는 동작이라 오류 색으로 칠한다.
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: state.canSubmit ? _delete : null,
            child: deleting
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('탈퇴하기'),
          ),
        ],
      ),
    );
  }
}

/// 탈퇴하면 지워지는 것과 남는 것.
class _NoticeCard extends StatelessWidget {
  const _NoticeCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      key: const Key('delete-account-notices'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Semantics(
              header: true,
              child: Text(
                '지워지는 것과 남는 것',
                style: theme.textTheme.titleMedium?.copyWith(fontSize: 15),
              ),
            ),
            for (final notice in _deletionNotices)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  // 글머리표. 화면 읽기 도구는 문장만 읽는다.
                  ExcludeSemantics(
                    child: Text(
                      '•',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      keepAll(notice),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
