import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import '../../core/widget/sub_page.dart';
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
/// 위에서부터 지워지는 것과 남는 것, 탈퇴 사유(펼침 목록에서 하나 고르기, 기타면 직접 적기),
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
          SettingGroup(
            title: '탈퇴 사유',
            footer: [
              if (state.reason == DeletionReason.other)
                // 힌트는 글을 적으면 사라지므로 이름표를 따로 붙인다(화면 읽기 도구가 칸의 용도를 읽는다).
                LabeledField(
                  label: '기타 사유',
                  child: TextField(
                    key: const Key('delete-reason-detail'),
                    controller: _detail,
                    enabled: !deleting,
                    minLines: 3,
                    maxLines: 6,
                    keyboardType: TextInputType.multiline,
                    decoration: InputDecoration(
                      hintText: '탈퇴 사유를 알려 주세요',
                      // maxLength의 글자 수(보이는 글자 단위) 대신 검사·보안 규칙과 같은 단위로 센다.
                      // 이모지는 한 개가 두 자다. 넘으면 자르지 않고 아래 안내와 꺼진 단추로 알린다.
                      counterText:
                          '${deletionDetailLengthOf(state.detail)}/$deletionDetailMaxLength',
                      errorText:
                          state.problem == DeletionFeedbackProblem.detailTooLong
                          ? keepAll('$deletionDetailMaxLength자까지 적을 수 있어요.')
                          : null,
                    ),
                    onChanged: notifier.setDetail,
                    // 휴대폰에서는 바깥을 눌러도 키보드가 그대로라, 입력란 밖을 누르면 내린다.
                    onTapOutside: (_) => FocusScope.of(context).unfocus(),
                  ),
                ),
              if (state.reason == DeletionReason.other)
                // 적은 글은 계정과 따로 남고 탈퇴 뒤에는 지울 수 없어서, 개인 정보를 적지 않게 알린다.
                // 입력란의 도움말 자리는 글자 수와 나눠 써서 큰 글자에서 잘리므로 따로 둔다.
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  child: Text(
                    keepAll('이름이나 연락처는 적지 말아 주세요.\n적은 내용은 누가 썼는지 모르게 따로 보관돼요.'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: _ReasonPicker(
                  reason: state.reason,
                  onSelected: deleting ? null : notifier.selectReason,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // 사유 묶음(SettingGroup)과 같은 여백 없는 카드에 둔다.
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

/// 탈퇴 사유를 펼침 목록(스피너)에서 하나 고르는 칸. 일곱 가지를 한 줄씩 늘어놓으면 페이지가 길어서 접어 둔다
/// (2026-12-21 사용자 결정). [onSelected]가 null이면 누를 수 없다.
///
/// `DropdownButton`은 가장 가까운 화면(탭 안쪽)에 목록을 띄워 떠 있는 탭 막대 아래로 깔리므로,
/// 앱 맨 위에 띄우는 팝업 메뉴로 연다.
class _ReasonPicker extends StatelessWidget {
  const _ReasonPicker({required this.reason, required this.onSelected});

  final DeletionReason? reason;
  final ValueChanged<DeletionReason>? onSelected;

  @override
  Widget build(BuildContext context) {
    final reason = this.reason;
    final onSelected = this.onSelected;
    final itemStyle = Theme.of(context).textTheme.bodyLarge;
    const radius = BorderRadius.all(Radius.circular(12));
    return LayoutBuilder(
      // 팝업 메뉴 단추는 단추로 읽히지 않아 아래 안내 문구와 합쳐 읽히므로, 따로 된 단추로 묶는다.
      builder: (context, constraints) => Semantics(
        button: true,
        container: true,
        enabled: onSelected != null,
        child: PopupMenuButton<DeletionReason>(
          key: const Key('delete-reason'),
          tooltip: '탈퇴 사유 고르기',
          enabled: onSelected != null,
          useRootNavigator: true,
          position: PopupMenuPosition.under,
          initialValue: reason,
          // 목록을 칸과 같은 폭으로 연다.
          constraints: BoxConstraints.tightFor(width: constraints.maxWidth),
          // 입력란과 같은 둥근 모서리로 열고 누른 자국도 맞춘다.
          shape: const RoundedRectangleBorder(borderRadius: radius),
          borderRadius: radius,
          onSelected: onSelected,
          itemBuilder: (context) => [
            for (final item in DeletionReason.values)
              PopupMenuItem(
                key: Key('delete-reason-${item.name}'),
                value: item,
                // 큰 글자에서 두 줄로 넘어간 항목이 다음 항목과 붙어 보이지 않게 위아래 여백을 둔다.
                // 보통 글자에서는 항목 최소 높이(48)가 더 커서 그대로다.
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Text(
                  keepAll(deletionReasonLabel(item)),
                  style: itemStyle,
                ),
              ),
          ],
          child: InputDecorator(
            isEmpty: reason == null,
            decoration: InputDecoration(
              enabled: onSelected != null,
              // 고른 뒤에도 안내를 넘기면 큰 글자에서 여러 줄 안내 높이만큼 칸이 커진다.
              hintText: reason == null ? '사유를 골라 주세요' : null,
              suffixIcon: const Icon(Icons.arrow_drop_down),
            ),
            child: reason == null
                ? null
                : Text(keepAll(deletionReasonLabel(reason))),
          ),
        ),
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
