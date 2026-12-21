import 'package:flutter/material.dart';

import '../../core/widget/back_circle_button.dart';
import '../../core/widget/keep_all.dart';

// 설정 탭과 분류·결제수단 목록 화면이 같이 쓰는 카드·줄. 디자인은 design/app/07.

/// 설정 탭에서 들어가는 화면의 머리말. 뒤로 가기 단추 오른쪽에 제목을 한 줄로 두고, 설명은 그 아래에 둔다.
///
/// 뒤로 단추 아래에 큰 제목을 두면 위 빈 공간이 커 보여 한 줄로 합쳤다(2026-12-21 사용자 결정).
/// 제목이 길거나 글자가 크면 줄을 바꾼다.
class SubPageTitle extends StatelessWidget {
  const SubPageTitle(
    this.title, {
    this.description,
    this.backTooltip = '설정으로 돌아가기',
    super.key,
  });

  final String title;
  final String? description;

  /// 뒤로 단추의 설명. 설정 탭 밖(가계부 시작의 설정 화면)에서 열면 바꾼다.
  final String backTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = this.description;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            spacing: 8,
            children: [
              BackCircleButton(
                key: const Key('sub-page-back'),
                tooltip: backTooltip,
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    key: const Key('sub-page-title'),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (description != null) ...[
          const SizedBox(height: 6),
          Text(
            keepAll(description),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// 제목이 있는 설정 묶음 카드. 줄 사이에 구분선을 넣는다.
class SettingCard extends StatelessWidget {
  const SettingCard({
    required this.children,
    this.title,
    this.footer = const [],
    super.key,
  });

  final String? title;
  final List<Widget> children;

  /// 줄 아래에 구분선 없이 붙일 것(단추·안내).
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = this.title;
    final divider = Divider(height: 1, color: theme.colorScheme.outline);
    return Card(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, title == null ? 4 : 16, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Semantics(
                header: true,
                child: Text(title, style: theme.textTheme.labelMedium),
              ),
              const SizedBox(height: 4),
            ],
            for (final (index, child) in children.indexed) ...[
              if (index > 0) divider,
              child,
            ],
            ...footer,
          ],
        ),
      ),
    );
  }
}

/// 설정 탭의 묶음. 카드 밖 위에 굵은 제목을 두고, 카드 안의 줄 사이에 구분선을 넣는다.
///
/// 누른 자리의 물결이 카드 끝까지 퍼지도록 양옆 여백은 줄 안에 둔다([SettingLinkRow], [SettingRow.inset]).
class SettingGroup extends StatelessWidget {
  const SettingGroup({
    required this.title,
    required this.children,
    this.footer = const [],
    super.key,
  });

  final String title;
  final List<Widget> children;

  /// 줄 아래에 구분선 없이 붙일 것(단추·안내). 양옆 여백은 묶음이 준다.
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final divider = Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: theme.colorScheme.outline,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(fontSize: 15),
            ),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0) divider,
                child,
              ],
              if (footer.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: footer,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 설정 탭에서 다른 화면으로 가는 줄. 선 아이콘, 굵은 이름과 그 아래 작은 설명, 오른쪽 화살표.
class SettingLinkRow extends StatelessWidget {
  const SettingLinkRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.identifier,
    super.key,
  });

  final IconData icon;
  final String title;

  /// 이름 아래 작게 보일 설명. 예: '4개', '현금·계좌이체 · 공용 카드'
  final String? subtitle;

  /// null이면 누를 수 없다(탈퇴하는 동안의 회원 탈퇴 줄).
  final VoidCallback? onTap;

  /// 실제 기기의 접근성 계층에서 이동 단추를 찾을 식별자.
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtitle = this.subtitle;
    // 화면 읽기 도구가 이름과 설명을 한 줄의 버튼으로 읽게 한다. 누를 수 없으면 꺼진 단추로 읽는다.
    return MergeSemantics(
      child: Semantics(
        identifier: identifier,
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
                  // 홈 카드 제목의 아이콘과 같은 보조 글자색. 아이콘이 글자보다 앞서 보이지 않게 한다.
                  Icon(icon, size: 22, color: scheme.onSurfaceVariant),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            keepAll(subtitle),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 설정 한 줄: 아이콘 칸, 이름, 오른쪽 값, 누를 수 있으면 화살표.
class SettingRow extends StatelessWidget {
  const SettingRow({
    required this.title,
    this.leading,
    this.value,
    this.trailing,
    this.badge,
    this.titleColor,
    this.onTap,
    this.inset = 0,
    super.key,
  });

  final String title;
  final Widget? leading;

  /// 오른쪽에 흐리게 보일 값. 예: '4개', 'Google'
  final String? value;

  /// 오른쪽 화살표 앞에 둘 것(역할 표시 등).
  final Widget? trailing;

  /// 이름 옆에 붙일 작은 표시(저축 등).
  final Widget? badge;
  final Color? titleColor;

  /// null이면 누를 수 없고 화살표도 없다(보기 전용).
  final VoidCallback? onTap;

  /// 줄 안쪽 양옆 여백. 여백 없는 카드([SettingGroup])에 둘 때 줘서 물결이 카드 끝까지 퍼지게 한다.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final leading = this.leading;
    final value = this.value;
    final trailing = this.trailing;
    final badge = this.badge;
    // 화면 읽기 도구가 이름·값·표시를 한 줄로, 누를 수 있으면 버튼으로 읽게 한다.
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: inset, vertical: 8),
              child: Row(
                spacing: 14,
                children: [
                  ?leading,
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: titleColor,
                          ),
                        ),
                        ?badge,
                      ],
                    ),
                  ),
                  if (value != null)
                    Text(
                      value,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ?trailing,
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right,
                      color: theme.colorScheme.onSurfaceVariant,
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

/// 설정 줄 왼쪽의 둥근 사각 아이콘 칸.
class SettingIconTile extends StatelessWidget {
  const SettingIconTile(this.icon, {this.danger = false, super.key});

  final IconData icon;

  /// 위험한 동작(탈퇴 등)이면 오류 색으로 칠한다.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: danger ? scheme.errorContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon,
        size: 20,
        color: danger ? scheme.onErrorContainer : scheme.onSurfaceVariant,
      ),
    );
  }
}

/// 이름 옆 작은 표시. 예: 역할(관리자), 저축
class SettingChip extends StatelessWidget {
  const SettingChip(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          text,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// 보기 전용 구성원에게 목록 위에 보여 주는 안내.
class ViewOnlyNotice extends StatelessWidget {
  const ViewOnlyNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      key: const Key('view-only-notice'),
      spacing: 8,
      children: [
        Icon(
          Icons.visibility_outlined,
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        Expanded(
          child: Text(
            keepAll('보기 전용이라 바꿀 수 없어요.'),
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// 목록을 받는 중.
class SettingListLoading extends StatelessWidget {
  const SettingListLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      key: Key('setting-list-loading'),
      padding: EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

/// 목록을 받지 못했을 때나 목록이 비었을 때의 안내 카드.
class SettingListMessage extends StatelessWidget {
  const SettingListMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        child: Text(
          keepAll(message),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ),
    );
  }
}
