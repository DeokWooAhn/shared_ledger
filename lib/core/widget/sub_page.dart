import 'package:flutter/material.dart';

import 'back_circle_button.dart';
import 'keep_all.dart';

// 탭에서 들어가는 하위 화면(설정의 목록들, 홈의 알림 내역)이 같이 쓰는 머리말·카드·안내. 디자인은 design/app/07.

/// 탭에서 들어가는 화면의 머리말. 뒤로 가기 단추 오른쪽에 제목을 한 줄로 두고, 설명은 그 아래에 둔다.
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

  /// 뒤로 단추의 설명. 설정 탭 밖(가계부 시작의 설정 화면, 홈의 알림 내역)에서 열면 바꾼다.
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

/// 제목이 있는 묶음 카드. 줄 사이에 구분선을 넣는다.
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
