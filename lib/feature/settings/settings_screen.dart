import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/theme_mode_notifier.dart';
import '../../domain/model/app_theme_mode.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/member.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/member_avatar.dart';
import '../../core/widget/sign_out.dart';
import '../../core/widget/sub_page.dart';
import '../../core/widget/tab_page.dart';
import 'app_info_section.dart';
import 'invite_sheet.dart';
import 'leave_ledger_notifier.dart';
import 'member_photo_notifier.dart';
import 'month_start_day_sheet.dart';
import 'profile_sheet.dart';
import 'member_role_label.dart';
import 'setting_list.dart';
import 'setting_sheet.dart';

/// 설정 탭 안의 화면(분류, 결제수단·카드, 휴지통, 변경 기록, 회원 탈퇴)을 연다. 화면 이동은 router.dart가 정해서 넘겨준다.
typedef OpenSettingPage = void Function(BuildContext context);

/// 설정 탭(design/app/07). 내 프로필, 함께 쓰는 사람의 이름표·역할과 초대, 가계부 관리(분류·결제수단·가계부 시작일),
/// 기록 관리(변경 기록·휴지통), 내 기기 설정(앱 테마), 앱 정보(개인정보처리방침), 가계부 나가기, 맨 아래에 '계정' 묶음(로그아웃·회원 탈퇴, [AccountSection]).
///
/// 묶음 제목은 카드 밖에 굵게 두고, 다른 화면으로 가는 줄은 이름 아래에 작은 설명을 단다([SettingLinkRow]).
/// 가계부 이름은 관리자만, 이름표 이름은 관리자·편집자가 시트에서 바꾼다. 분류와 결제수단은 목록 화면에서 고친다.
/// 휴지통 줄에는 보고 있는 달에 지운 항목이 있으면 그 건수를 보여준다(홈·내역 탭과 같은 그달 구독).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({
    required this.openCategories,
    required this.openPaymentMethods,
    required this.openTrash,
    required this.openActivity,
    required this.openDeleteAccount,
    super.key,
  });

  final OpenSettingPage openCategories;
  final OpenSettingPage openPaymentMethods;
  final OpenSettingPage openTrash;
  final OpenSettingPage openActivity;

  /// 회원 탈퇴 페이지를 연다.
  final OpenSettingPage openDeleteAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(currentLedgerProvider);
    final user = ref.watch(authUserProvider).value;
    if (ledger == null || user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final members = ref.watch(membersProvider).value ?? const [];
    return TabPage(
      header: const TabTitle('설정'),
      children: [
        _MembersSection(ledger: ledger, uid: user.uid, members: members),
        const SizedBox(height: 24),
        SettingGroup(
          title: '가계부 관리',
          children: [
            SettingLinkRow(
              key: const Key('open-categories'),
              icon: Icons.sell_outlined,
              title: '분류',
              onTap: () => openCategories(context),
            ),
            SettingLinkRow(
              key: const Key('open-payment-methods'),
              icon: Icons.account_balance_wallet_outlined,
              title: '결제수단',
              onTap: () => openPaymentMethods(context),
            ),
            _MonthStartRow(ledger: ledger, uid: user.uid),
          ],
        ),
        const SizedBox(height: 24),
        SettingGroup(
          title: '기록 관리',
          children: [
            SettingLinkRow(
              key: const Key('open-activity'),
              icon: Icons.history,
              title: '변경 기록',
              onTap: () => openActivity(context),
            ),
            SettingLinkRow(
              key: const Key('open-trash'),
              identifier: 'open-trash',
              icon: Icons.delete_outline,
              title: '휴지통',
              onTap: () => openTrash(context),
            ),
          ],
        ),
        const SizedBox(height: 24),
        // 이 기기에만 적용된다. 가계부 역할과 상관없이 고를 수 있다.
        const SettingGroup(title: '내 기기 설정', children: [ThemeModeRow()]),
        const SizedBox(height: 24),
        const AppInfoSection(),
        const SizedBox(height: 24),
        _LeaveLedgerCard(ledger: ledger, uid: user.uid, members: members),
        const SizedBox(height: 24),
        AccountSection(openDeleteAccount: () => openDeleteAccount(context)),
      ],
    );
  }
}

/// '가계부 시작일' 줄. 지금 시작일(달력대로·월급날 N일부터)를 보여 준다(2026-12-15).
///
/// 관리자는 눌러서 시트([MonthStartDaySheet])에서 바꾸고, 다른 사람은 보기만 한다(화살표 없음).
class _MonthStartRow extends StatelessWidget {
  const _MonthStartRow({required this.ledger, required this.uid});

  final Ledger ledger;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final label = monthStartDayLabel(ledger.monthStartDay);
    if (ledger.canChangeMonthStartDay(uid)) {
      return SettingLinkRow(
        key: const Key('open-month-start'),
        icon: Icons.date_range_outlined,
        title: '가계부 시작일',
        subtitle: label,
        onTap: () => showSettingSheet<void>(
          context,
          (_) => MonthStartDaySheet(startDay: ledger.monthStartDay),
        ),
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 보기만 하는 줄. 이름과 지금 값을 한 줄로 읽게 한다.
    return MergeSemantics(
      child: ConstrainedBox(
        key: const Key('month-start-view'),
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            spacing: 14,
            children: [
              Icon(
                Icons.date_range_outlined,
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      '가계부 시작일',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      keepAll('$label · 관리자만 바꿀 수 있어요'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 앱 테마 고르기의 선택지 이름.
String appThemeModeLabel(AppThemeMode mode) => switch (mode) {
  AppThemeMode.light => '라이트',
  AppThemeMode.dark => '다크',
  AppThemeMode.system => '시스템',
};

/// 앱 테마를 저장하지 못했을 때의 안내.
String themeModeFailureMessage(ThemeModeFailure failure) => switch (failure) {
  ThemeModeFailure.notSaved => '앱 테마를 저장하지 못했어요.\n다시 시도해 주세요.',
};

/// '앱 테마' 줄. 라이트·다크·시스템 가운데 하나를 바로 고른다. 고르면 앱 전체에 바로 반영되고 이 기기에 저장된다.
///
/// 폭이 좁거나 글자가 커서 세 선택지가 한 줄에 들어가지 않으면 위아래로 놓는다.
class ThemeModeRow extends ConsumerWidget {
  const ThemeModeRow({super.key});

  // 고르고 저장한다. 저장하지 못하면 앞의 값으로 돌아가고 스낵바로 알린다.
  // 기다리는 동안 스크롤해 이 줄이 목록에서 버려질 수 있으므로 알림은 미리 잡은 messenger로 띄운다.
  Future<void> _select(
    BuildContext context,
    WidgetRef ref,
    AppThemeMode mode,
  ) async {
    final notifier = ref.read(themeModeProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final failure = await notifier.select(mode);
    if (failure == null) return;
    messenger.showSnackBar(
      SnackBar(
        key: const Key('theme-mode-failure'),
        content: Text(keepAll(themeModeFailureMessage(failure))),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(themeModeProvider);
    final textScaler = MediaQuery.textScalerOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 14,
            children: [
              Icon(
                Icons.contrast,
                size: 22,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              Expanded(
                child: Text(
                  '앱 테마',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              // 선택지 이름(세 글자)과 안쪽 여백이 한 칸에 들어가는지 본다.
              final segmentWidth =
                  constraints.maxWidth / AppThemeMode.values.length;
              // SegmentedButton은 선택지 이름을 테마의 labelLarge로 그리므로 그 글자 크기로 잰다.
              final fontSize = theme.textTheme.labelLarge?.fontSize ?? 16;
              final needed = textScaler.scale(fontSize) * 3 + 30;
              return SegmentedButton<AppThemeMode>(
                key: const Key('theme-mode'),
                direction: segmentWidth < needed
                    ? Axis.vertical
                    : Axis.horizontal,
                // 선택 표식(✓)은 한 칸에 26쯤을 더 써서 폭 384 아래 휴대폰에서 세로로 꺾였다(2026-12-11).
                // 표식 대신 고른 칸의 글자를 굵게 해, 바탕색만으로 고른 것을 알리지 않는다.
                showSelectedIcon: false,
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                ),
                segments: [
                  for (final mode in AppThemeMode.values)
                    ButtonSegment(
                      value: mode,
                      label: Text(
                        appThemeModeLabel(mode),
                        key: Key('theme-mode-${mode.name}'),
                        style: TextStyle(
                          fontWeight: mode == state.mode
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                ],
                selected: {state.mode},
                onSelectionChanged: state.saving
                    ? null
                    : (selected) => _select(context, ref, selected.first),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 나가지 못했을 때의 안내.
String leaveLedgerFailureMessage(LeaveLedgerFailure failure) =>
    switch (failure) {
      LeaveLedgerFailure.offline =>
        '인터넷에 연결된 뒤에 다시 시도해 주세요.\n가계부 나가기는 연결돼 있을 때만 돼요.',
      LeaveLedgerFailure.failed => '가계부에서 나가지 못했어요.\n잠시 후 다시 시도해 주세요.',
    };

/// 나간 뒤의 알림. 설정 탭은 사라지고 가계부 시작 화면(남은 가계부가 있으면 그 가계부)에서 보인다.
String leaveLedgerDoneMessage(LeaveOutcome outcome) => switch (outcome) {
  LeaveOutcome.memberLeaves || LeaveOutcome.handsOver => '가계부에서 나왔어요.',
  LeaveOutcome.closes => '가계부를 지우고 나왔어요.',
};

/// '가계부 나가기' 줄. 누르면 무엇이 일어나는지 확인 창으로 묻고 나간다(`LeaveLedgerNotifier`).
///
/// 초대로 들어온 사람은 그냥 나가고, 관리자는 상대에게 관리자를 넘기며, 혼자 쓰던 관리자가 나가면 가계부와 모든 내역이 지워진다.
class _LeaveLedgerCard extends ConsumerWidget {
  const _LeaveLedgerCard({
    required this.ledger,
    required this.uid,
    required this.members,
  });

  final Ledger ledger;
  final String uid;
  final List<Member> members;

  // 나갈지 묻고, 나간다고 하면 나간다. 나가면 설정 탭이 사라지므로 알림은 미리 잡은 messenger로 띄운다.
  Future<void> _confirmLeave(
    BuildContext context,
    WidgetRef ref,
    LeaveOutcome outcome,
  ) async {
    final notifier = ref.read(leaveLedgerNotifierProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (_) => _LeaveLedgerDialog(
        outcome: outcome,
        // 관리자를 넘겨받을 사람은 관리자가 아닌 자리에 있다.
        heirName: memberIn(members, ledger.ownerSlot.other).name,
      ),
    );
    if (leave != true) return;
    final left = await notifier.leave();
    if (left == null) return;
    messenger.showSnackBar(
      SnackBar(
        key: const Key('leave-ledger-done'),
        content: Text(keepAll(leaveLedgerDoneMessage(left))),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outcome = ledger.leaveOutcomeOf(uid);
    final leaving = ref.watch(
      leaveLedgerNotifierProvider.select((s) => s.leaving),
    );
    final scheme = Theme.of(context).colorScheme;
    ref.listen(leaveLedgerNotifierProvider.select((s) => s.failure), (
      _,
      failure,
    ) {
      if (failure == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('leave-ledger-failure'),
          content: Text(keepAll(leaveLedgerFailureMessage(failure))),
        ),
      );
      ref.read(leaveLedgerNotifierProvider.notifier).failureShown();
    });
    if (outcome == null) return const SizedBox.shrink();
    return SettingCard(
      children: [
        SettingRow(
          key: const Key('leave-ledger'),
          // 계정 묶음의 로그아웃(Icons.logout)과 헷갈리지 않게 방에서 나가는 문 모양을 쓴다.
          leading: const SettingIconTile(
            Icons.meeting_room_outlined,
            danger: true,
          ),
          title: '가계부 나가기',
          titleColor: scheme.error,
          trailing: leaving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: leaving ? null : () => _confirmLeave(context, ref, outcome),
        ),
      ],
    );
  }
}

/// 가계부 나가기 확인 창. 나가면 무엇이 일어나는지([outcome]) 알린다.
class _LeaveLedgerDialog extends StatelessWidget {
  const _LeaveLedgerDialog({required this.outcome, required this.heirName});

  final LeaveOutcome outcome;

  /// 관리자가 나가면 관리자를 넘겨받을 사람의 이름표 이름.
  final String heirName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (title, message, confirm) = switch (outcome) {
      LeaveOutcome.memberLeaves => (
        '가계부에서 나갈까요?',
        '나가면 이 가계부를 더 볼 수 없어요.\n'
            '내가 적은 내역은 가계부에 남아요.\n'
            '다시 들어오려면 관리자에게 새 초대 코드를 받아 주세요.',
        '나가기',
      ),
      LeaveOutcome.handsOver => (
        '가계부에서 나갈까요?',
        "나가면 '$heirName'에게 관리자를 넘겨요.\n"
            '내가 적은 내역은 가계부에 남아요.\n'
            '다시 들어오려면 새 초대 코드를 받아 주세요.',
        '나가기',
      ),
      LeaveOutcome.closes => (
        '가계부를 지울까요?',
        '혼자 쓰는 가계부라 나가면 가계부와 모든 내역이 지워져요.\n'
            '지우면 되살릴 수 없어요.',
        '지우고 나가기',
      ),
    };
    return AlertDialog(
      title: Text(title),
      content: Text(keepAll(message), style: theme.textTheme.bodyMedium),
      actions: [
        TextButton(
          key: const Key('leave-ledger-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('취소'),
        ),
        TextButton(
          key: const Key('leave-ledger-confirm'),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirm),
        ),
      ],
    );
  }
}

/// 설정 맨 아래의 '계정' 묶음. 로그아웃과 회원 탈퇴를 바로 둔다. 가계부 없을 때의 설정 화면도 같이 쓴다.
///
/// 작은 '계정' 글자 단추가 빈 칸 제목처럼 보여 로그아웃·회원 탈퇴를 설정에 꺼내고, 계정 화면과 로그인 방법 줄은 없앴다
/// (2026-12-21 사용자 결정). 로그아웃은 바로 하고, 회원 탈퇴는 확인 항목·사유·동의를 거치는 페이지에서 한다.
class AccountSection extends ConsumerWidget {
  const AccountSection({required this.openDeleteAccount, super.key});

  /// 회원 탈퇴 페이지를 연다.
  final VoidCallback openDeleteAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 탈퇴하는 동안 탭 막대로 이 화면에 돌아와도 로그아웃·회원 탈퇴를 다시 시작하지 못하게 두 줄을 끈다.
    final deleting = ref.watch(deletingAccountProvider);
    return SettingGroup(
      title: '계정',
      children: [
        _ActionRow(
          key: const Key('sign-out'),
          icon: Icons.logout,
          title: '로그아웃',
          onTap: deleting ? null : () => signOutWithFeedback(context, ref),
        ),
        SettingLinkRow(
          key: const Key('open-delete-account'),
          icon: Icons.person_remove_outlined,
          title: '회원 탈퇴',
          onTap: deleting ? null : openDeleteAccount,
        ),
      ],
    );
  }
}

/// 누르면 그 자리에서 바로 하는 줄(다른 화면으로 가지 않아 화살표가 없다). 모양은 [SettingLinkRow]와 같다.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;

  /// null이면 누를 수 없다(탈퇴하는 동안).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 화면 읽기 도구가 한 줄의 버튼으로 읽게 한다. 누를 수 없으면 꺼진 단추로 읽는다.
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap == null ? false : null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                spacing: 14,
                children: [
                  Icon(
                    icon,
                    size: 22,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

/// 내 이름표와 상대 이름표, 초대 코드 만들기.
///
/// 내 자리를 누르면 '프로필 편집' 시트에서 사진과 이름을 함께 고친다. 보기 전용도 자기 자리는 고칠 수 있고,
/// 상대 자리는 그 사람 것이라 아무도 누르지 못한다(2026-12-08).
/// 누를 수 있는 줄에만 화살표가 붙어 한 묶음에 두면 두 줄의 오른쪽 끝이 어긋난다. 그래서 묶음을 나눈다(2026-12-09).
/// **아직 아무도 안 들어온 자리는 보여 주지 않는다.** 빈 이름표 대신 초대 코드 만들기만 둔다(2026-12-09).
/// 초대 코드는 자리가 남아 있어야 만들 수 있어서(`canInvite`), 상대 묶음과 이 단추는 같이 나오지 않는다.
class _MembersSection extends StatelessWidget {
  const _MembersSection({
    required this.ledger,
    required this.uid,
    required this.members,
  });

  final Ledger ledger;
  final String uid;
  final List<Member> members;

  @override
  Widget build(BuildContext context) {
    final mySlot = ledger.slotOf(uid);
    final others = [
      for (final slot in MemberSlot.values)
        if (slot != mySlot && ledger.uidOf(slot) != null) slot,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mySlot != null)
          SettingGroup(title: '내 프로필', children: [_row(context, mySlot)]),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 24),
          SettingGroup(
            // 내 자리를 뺀 나머지는 한 자리뿐이다(한 가계부에 두 명). 내가 구성원이 아닐 때만 두 자리가 남는다.
            title: others.length == 1 ? '함께 쓰는 사람' : '구성원',
            children: [for (final slot in others) _row(context, slot)],
          ),
        ],
        if (ledger.canInvite(uid)) ...[
          const SizedBox(height: 24),
          FilledButton.tonal(
            key: const Key('create-invite'),
            // 다른 설정 시트처럼 떠 있는 탭 막대까지 덮게 띄운다.
            onPressed: () => showSettingSheet<void>(
              context,
              (_) => InviteSheet(ledgerId: ledger.id, uid: uid),
            ),
            child: const Text('초대 코드 만들기'),
          ),
        ],
      ],
    );
  }

  /// [slot] 자리의 이름표 한 줄. 내 자리면 누를 수 있다.
  Widget _row(BuildContext context, MemberSlot slot) => _MemberRow(
    key: Key('member-${slot.name}'),
    member: memberIn(members, slot),
    role: switch (ledger.uidOf(slot)) {
      final memberUid? => ledger.roleOf(memberUid),
      null => null,
    },
    onTap: ledger.canEditOwnProfile(uid, slot)
        ? () => showSettingSheet<void>(
            context,
            (_) => ProfileSheet(
              args: MemberPhotoArgs(ledgerId: ledger.id, uid: uid, slot: slot),
              initialName: memberIn(members, slot).name,
            ),
          )
        : null,
  );
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.member,
    required this.role,
    required this.onTap,
    super.key,
  });

  final Member member;

  /// null이면 아직 들어오지 않은 자리다.
  final MemberRole? role;

  /// '프로필 편집' 시트를 연다. null이면 누를 수 없다(상대 자리).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final role = this.role;
    return SettingRow(
      inset: 16,
      leading: MemberAvatar(member: member, size: 40),
      title: member.name,
      trailing: SettingChip(role == null ? '초대 전' : memberRoleLabel(role)),
      onTap: onTap,
    );
  }
}
