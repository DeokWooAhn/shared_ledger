import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/date_labels.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/sub_page.dart';
import '../../core/widget/tab_page.dart';
import '../../domain/model/app_notification.dart';
import '../../domain/model/member.dart';
import 'notifications_notifier.dart';

/// 알림 줄의 문구. 서버가 보내는 푸시 문구(`functions/src/push.ts`)와 같게 둔다.
/// 상대는 보낼 때의 닉네임으로 부르고, 남아 있지 않으면 '상대'다.
String notificationMessage(AppNotification item) => switch (item.type) {
  NotificationType.memberJoined =>
    '${partnerSubject(item.memberName)} 가계부에 들어왔어요.',
  NotificationType.memberLeft =>
    '${partnerSubject(item.memberName)} 가계부에서 나갔어요.',
  NotificationType.becameOwner =>
    '${partnerSubject(item.memberName)} 나가서 관리자가 됐어요.',
  NotificationType.plannedDue => '내일 나갈 고정 지출이 ${item.count}건 있어요.',
  NotificationType.partnerEntries =>
    '${partnerSubject(item.memberName)} 내역 ${item.count}건을 추가했어요.',
};

IconData _iconOf(NotificationType type) => switch (type) {
  NotificationType.memberJoined => Icons.person_add_alt_outlined,
  NotificationType.memberLeft => Icons.person_remove_outlined,
  NotificationType.becameOwner => Icons.manage_accounts_outlined,
  NotificationType.plannedDue => Icons.event_outlined,
  NotificationType.partnerEntries => Icons.receipt_long_outlined,
};

/// 알림 화면. 홈 머리말의 알림 단추로 들어온다(탭 막대는 그대로 보인다).
///
/// 지금 가계부에서 내가 받은 알림을 최근 것부터 날짜별로 묶어 보여 준다. 최근 [notificationPageSize]건만 받고 '더 보기'는 없다.
/// 이 기기의 알림이 꺼져 있으면 맨 위에서 켜게 하고, 허락했는데 등록하지 못했으면 다시 시도하게 한다.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // 휴대폰 설정에서 알림을 켜거나 끄고 돌아오면 안내도 바로 바뀌게 한다.
    _lifecycle = AppLifecycleListener(
      onResume: () =>
          ref.read(notificationsNotifierProvider.notifier).refreshPermission(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notificationsNotifierProvider);
    final notifier = ref.read(notificationsNotifierProvider.notifier);
    ref.listen(notificationsNotifierProvider.select((s) => s.failure), (
      _,
      failure,
    ) {
      if (failure == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('notifications-failure'),
          content: Text(
            keepAll(switch (failure) {
              NotificationsFailure.enablePush =>
                '알림을 켜지 못했어요.\n잠시 후 다시 시도해 주세요.',
            }),
          ),
        ),
      );
      notifier.failureShown();
    });
    return TabPage(
      header: const SubPageTitle(
        '알림',
        description: '90일이 지난 알림은 지워져요.',
        backTooltip: '홈으로 돌아가기',
      ),
      children: [
        ...switch (state.prompt) {
          PushPrompt.none => const <Widget>[],
          PushPrompt.enable => [
            _PushPromptCard(
              message: '이 기기의 알림이 꺼져 있어요.\n켜 두면 새 소식을 바로 알려 드려요.',
              onEnable: notifier.enablePush,
              enabling: state.enabling,
            ),
            const SizedBox(height: 14),
          ],
          PushPrompt.retryRegister => [
            _PushPromptCard(
              message: '알림을 받을 준비를 마치지 못했어요.\n연결을 확인하고 다시 시도해 주세요.',
              enableLabel: '다시 시도',
              onEnable: notifier.enablePush,
              enabling: state.enabling,
            ),
            const SizedBox(height: 14),
          ],
          PushPrompt.openSettings => const [
            _PushPromptCard(
              message: '이 기기의 알림이 꺼져 있어요.\n휴대폰 설정에서 이 앱의 알림을 켜 주세요.',
            ),
            SizedBox(height: 14),
          ],
        },
        switch (state.load) {
          NotificationsLoad.loading => const SettingListLoading(),
          NotificationsLoad.failed => const SettingListMessage(
            '알림을 불러오지 못했어요.\n잠시 후 다시 열어 주세요.',
          ),
          NotificationsLoad.ready when state.items.isEmpty =>
            const SettingListMessage('아직 받은 알림이 없어요.\n상대가 들어오거나 나가면 여기에 남아요.'),
          NotificationsLoad.ready => _NotificationDays(items: state.items),
        },
      ],
    );
  }
}

/// 이 기기가 알림을 받지 못한다는 안내. [onEnable]이 있으면 [enableLabel] 단추를 둔다.
class _PushPromptCard extends StatelessWidget {
  const _PushPromptCard({
    required this.message,
    this.onEnable,
    this.enableLabel = '알림 켜기',
    this.enabling = false,
  });

  final String message;
  final VoidCallback? onEnable;
  final String enableLabel;
  final bool enabling;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onEnable = this.onEnable;
    return Card(
      key: const Key('push-prompt'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                Icon(
                  Icons.notifications_off_outlined,
                  size: 22,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                Expanded(
                  child: Text(
                    keepAll(message),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            if (onEnable != null)
              FilledButton(
                key: const Key('enable-push'),
                onPressed: enabling ? null : onEnable,
                child: Text(enableLabel),
              ),
          ],
        ),
      ),
    );
  }
}

/// 날짜별로 묶은 알림. 목록이 새것부터라 묶음도 새것부터다.
class _NotificationDays extends ConsumerWidget {
  const _NotificationDays({required this.items});

  final List<AppNotification> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(clockProvider)();
    final groups = <String, List<AppNotification>>{};
    for (final item in items) {
      final title = activityDayLabel(item.at.toLocal(), today: today);
      (groups[title] ??= []).add(item);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        for (final MapEntry(key: title, value: items) in groups.entries)
          SettingCard(
            key: ValueKey('notification-day-$title'),
            title: title,
            children: [
              for (final item in items)
                _NotificationRow(
                  key: ValueKey('notification-${item.id}'),
                  item: item,
                ),
            ],
          ),
      ],
    );
  }
}

/// 알림 한 줄: 종류 아이콘, 문구, 시각.
class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.item, super.key});

  final AppNotification item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          spacing: 12,
          children: [
            Icon(
              _iconOf(item.type),
              size: 22,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            Expanded(
              child: Text(
                keepAll(notificationMessage(item)),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(
              activityTimeLabel(item.at.toLocal()),
              style: theme.textTheme.labelSmall?.copyWith(
                color: context.appColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
