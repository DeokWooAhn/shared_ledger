import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/budget/budget_summary.dart';
import '../../domain/budget/month_summary.dart';
import '../../core/providers/providers.dart';
import '../../domain/model/year_month.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/no_months_notice.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/month_header.dart';
import '../../core/widget/summary_parts.dart';
import '../../core/widget/tab_page.dart';

import '../../core/widget/member_avatar.dart';
import '../../domain/budget/summary_entries.dart';
import '../../domain/model/activity.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/member.dart';
import 'summary_details.dart';

/// 홈 탭. 같은 달의 요약과 확인할 일, 가계부의 최근 변경 한 건을 보여 준다.
class SummaryScreen extends ConsumerWidget {
  const SummaryScreen({
    required this.openMonths,
    required this.openInvite,
    required this.openActivity,
    required this.activityLabel,
    required this.onAdd,
    required this.buildRow,
    super.key,
  });

  final void Function(BuildContext context) openMonths;
  final void Function(BuildContext context, String ledgerId, String uid)
  openInvite;
  final void Function(BuildContext context) openActivity;
  final String Function(ActivityAction?) activityLabel;
  final void Function(BuildContext context, EntryKind kind, YearMonth month)
  onAdd;
  final SummaryRowBuilder buildRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(currentLedgerProvider);
    final uid = ref.watch(authUserProvider).asData?.value?.uid;
    final role = ref.watch(myRoleProvider);
    if (ledger == null || uid == null || role == null) {
      return const _SummaryLoading();
    }
    final summary = ref.watch(monthSummaryProvider);
    final months = ref.watch(ledgerMonthsProvider);
    final month = ref.watch(selectedMonthProvider);
    final canWrite =
        role.canWrite && (months == null || months.contains(month));
    final members = ref.watch(membersProvider).asData?.value ?? const [];
    final canInvite = ledger.canInvite(uid);
    final suggest = ref.watch(inviteSuggestionProvider) == ledger.id;
    void dismiss() => ref.read(inviteSuggestionProvider.notifier).dismiss();
    void invite() {
      dismiss();
      openInvite(context, ledger.id, uid);
    }

    void show(SummaryPart part) => unawaited(
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (_) => SummaryDetails(
          part: part,
          ledgerId: ledger.id,
          uid: uid,
          month: month,
          buildRow: buildRow,
        ),
      ),
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final slot in slotsMineFirst(ref.watch(mySlotProvider)))
          if (ledger.uidOf(slot) != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: MemberAvatar(member: memberIn(members, slot), size: 30),
            ),
        if (canInvite)
          IconButton(
            key: const Key('home-invite'),
            tooltip: '함께 쓸 사람 초대',
            onPressed: invite,
            icon: const Icon(Icons.person_add_alt_outlined),
          ),
        IconButton(
          key: const Key('home-activity'),
          tooltip: '변경 기록',
          onPressed: () => openActivity(context),
          icon: const Icon(Icons.notifications_none_rounded),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final bodyWidth = constraints.maxWidth - tabPageSidePadding * 2;
        final twoColumns = bodyWidth >= summaryTwoColumnMinWidth;
        return TabPage(
          header: MonthHeader(openMonths: openMonths, trailing: actions),
          maxWidth: twoColumns ? summaryTwoColumnMaxWidth : tabPageMaxWidth,
          children: [
            if (suggest && canInvite) ...[
              _Prompt(
                key: const Key('invite-suggestion'),
                title: '함께 쓸 사람을 초대할까요?',
                actions: [
                  TextButton(
                    key: const Key('invite-later'),
                    onPressed: dismiss,
                    child: Text(keepAll('나중에 하기')),
                  ),
                  FilledButton(onPressed: invite, child: const Text('초대하기')),
                ],
              ),
              const SizedBox(height: 16),
            ],
            if (months?.isEmpty ?? false)
              const NoMonthsNotice()
            else
              switch (summary) {
                AsyncData(:final value) => _SummaryBody(
                  summary: value,
                  month: month,
                  twoColumns: twoColumns,
                  show: show,
                  onAdd: canWrite
                      ? (kind) => onAdd(context, kind, month)
                      : null,
                ),
                AsyncError() => const _SummaryFailed(),
                AsyncLoading() => const _SummaryLoading(),
              },
            if (TickerMode.valuesOf(context).enabled)
              _RecentActivity(
                label: activityLabel,
                onTap: () => openActivity(context),
              ),
          ],
        );
      },
    );
  }
}

class _RecentActivity extends ConsumerWidget {
  const _RecentActivity({required this.label, required this.onTap});

  final String Function(ActivityAction?) label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref
        .watch(recentActivityProvider)
        .asData
        ?.value
        .firstOrNull;
    if (activity == null) return const SizedBox.shrink();
    final slot = ref.watch(currentLedgerProvider)?.slotOf(activity.actorUid);
    final members = ref.watch(membersProvider).asData?.value ?? const [];
    final actor = slot == null ? '이전 구성원' : memberIn(members, slot).name;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: ListTile(
          key: const Key('home-recent'),
          onTap: onTap,
          title: Text(
            keepAll('최근 변경 · $actor · ${label(activity.action)}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            activity.summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
        ),
      ),
    );
  }
}

class _Prompt extends StatelessWidget {
  const _Prompt({required this.title, required this.actions, super.key});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(keepAll(title), style: Theme.of(context).textTheme.titleMedium),
          Wrap(spacing: 12, runSpacing: 8, children: actions),
        ],
      ),
    ),
  );
}

class _SummaryBody extends StatelessWidget {
  const _SummaryBody({
    required this.summary,
    required this.month,
    required this.twoColumns,
    required this.show,
    required this.onAdd,
  });

  final MonthSummary summary;
  final YearMonth month;
  final bool twoColumns;
  final ValueChanged<SummaryPart> show;
  final ValueChanged<EntryKind>? onAdd;

  @override
  Widget build(BuildContext context) {
    final totals = summary.totals;
    final cash = _CashCard(
      totals: totals,
      unreceivedIncomes: summary.unreceivedFixedIncomeCount,
      show: show,
    );
    final metrics = _MetricTiles(
      totals: totals,
      onSpending: () => show(SummaryPart.spending),
      onSaving: () => show(SummaryPart.saving),
    );
    final other = <Widget>[
      if (summary.isEmpty)
        _Prompt(
          title: '아직 이 달에 적은 항목이 없어요.',
          actions: [
            if (onAdd case final add?) ...[
              OutlinedButton(
                key: const Key('first-income'),
                onPressed: () => add(EntryKind.income),
                child: Text(keepAll('첫 수입 등록')),
              ),
              FilledButton(
                key: const Key('first-expense'),
                onPressed: () => add(EntryKind.extra),
                child: Text(keepAll('첫 지출 등록')),
              ),
            ],
          ],
        ),
      if (summary.entries.pendingCount > 0)
        _PendingRow(entries: summary.entries, show: show),
      if (summary.showsCards)
        _CardSection(
          summary: summary,
          month: month,
          onUsage: () => show(SummaryPart.cardUsage),
          onBills: () => show(SummaryPart.cardBills),
        ),
    ];
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: children,
    );
    if (twoColumns && other.isNotEmpty) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          Expanded(child: column([cash, metrics])),
          Expanded(child: column(other)),
        ],
      );
    }
    return column([cash, metrics, ...other]);
  }
}

/// 금액은 오른쪽 끝에 맞추고, 제목과 함께 들어가지 않으면 아래 줄을 전부 쓴다.
class _AmountPair extends StatelessWidget {
  const _AmountPair({
    required this.label,
    required this.amount,
    required this.style,
  });
  final Widget label;
  final int? amount;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.spaceBetween,
    overflowAlignment: OverflowBarAlignment.end,
    spacing: 8,
    overflowSpacing: 4,
    children: [
      label,
      if (amount case final value?) AmountText(value, style: style),
    ],
  );
}

/// 금액이 없는 항목은 지급 여부와 무관하게 맨 먼저 한 번만 보여 준다.
class _PendingRow extends StatelessWidget {
  const _PendingRow({required this.entries, required this.show});
  final SummaryEntries entries;
  final ValueChanged<SummaryPart> show;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('pending-row'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Text(
              keepAll('함께 확인할 일 ${entries.pendingCount}건'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final part in SummaryEntries.pending)
              if (entries.of(part) case final items when items.isNotEmpty)
                _item(context, part, items),
          ],
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context,
    SummaryPart part,
    List<LedgerEntry> items,
  ) {
    final text = Theme.of(context).textTheme;
    final colors = context.appColors;
    final unknown = part == SummaryPart.unpriced;
    final name = switch (items.first) {
      PlannedExpense(:final title) || FixedIncome(:final title) => title,
      Income() || ExtraExpense() || CardBill() => '',
    };
    return _TapArea(
      tapKey: Key('home-${part.name}'),
      onTap: () => show(part),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          spacing: 10,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: unknown
                  ? colors.warningSoft
                  : Theme.of(context).colorScheme.primaryContainer,
              child: Icon(
                unknown ? Icons.schedule : Icons.event_outlined,
                size: 20,
                color: unknown ? colors.warningText : colors.accentText,
              ),
            ),
            Expanded(
              child: _AmountPair(
                amount: unknown ? null : entries.total(part),
                style: text.titleSmall,
                label: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      keepAll('${part.title} ${items.length}건'),
                      style: text.titleSmall,
                    ),
                    Text(
                      items.length > 1 ? '$name 외 ${items.length - 1}건' : name,
                      style: text.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }
}

/// 남는 현금과 현금 유입·유출. 라이트·다크 모두 진한 코발트 카드다.
/// 받기 전 고정 수입이 있으면 현금 유입에서 빠져 있다고 아래에 알린다.
/// 잔액과 두 소계를 따로 누를 수 있다.
class _CashCard extends StatelessWidget {
  const _CashCard({
    required this.totals,
    required this.unreceivedIncomes,
    required this.show,
  });

  final BudgetSummary totals;
  final int unreceivedIncomes;
  final ValueChanged<SummaryPart> show;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = Theme.of(context).textTheme;
    return HeroCard(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TapArea(
              tapKey: const Key('home-cash'),
              onTap: () => show(SummaryPart.cash),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 2,
                    children: [
                      Text(
                        '남는 현금',
                        style: text.bodyMedium?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: colors.heroSub,
                        ),
                      ),
                      Icon(Icons.info_outline, size: 16, color: colors.heroSub),
                    ],
                  ),
                  const SizedBox(height: 4),
                  AmountText(
                    totals.remainingCash,
                    textKey: const Key('remaining-cash'),
                    identifier: 'remaining-cash',
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      color: colors.accentOnDark,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(height: 1, color: colors.onHero.withValues(alpha: 0.15)),
            const SizedBox(height: 16),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: _TapArea(
                    tapKey: const Key('home-cashIn'),
                    onTap: () => show(SummaryPart.cashIn),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: _CashFlow(
                        icon: Icons.south_west,
                        label: '들어온 돈',
                        amount: totals.cashIn,
                        amountKey: const Key('cash-in'),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _TapArea(
                    tapKey: const Key('home-cashOut'),
                    onTap: () => show(SummaryPart.cashOut),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: _CashFlow(
                        icon: Icons.north_east,
                        label: '나간 돈',
                        amount: totals.cashOut,
                        amountKey: const Key('cash-out'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (unreceivedIncomes > 0) ...[
              const SizedBox(height: 12),
              Text(
                keepAll('받기 전 고정 수입 $unreceivedIncomes건은 들어온 돈에서 빠져 있어요'),
                key: const Key('unreceived-incomes'),
                style: text.labelSmall?.copyWith(color: colors.heroSub),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 카드 안에서 누를 수 있는 자리. 화면 읽기 도구에는 단추로 알린다.
class _TapArea extends StatelessWidget {
  const _TapArea({
    required this.tapKey,
    required this.onTap,
    required this.child,
  });

  final Key tapKey;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        key: tapKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: child,
      ),
    );
  }
}

class _CashFlow extends StatelessWidget {
  const _CashFlow({
    required this.icon,
    required this.label,
    required this.amount,
    required this.amountKey,
  });

  final IconData icon;
  final String label;
  final int amount;
  final Key amountKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Row(
          spacing: 4,
          children: [
            Icon(icon, size: 14, color: colors.heroSub),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.heroSub,
                ),
              ),
            ),
          ],
        ),
        AmountText(
          amount,
          textKey: amountKey,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: colors.onHero,
          ),
        ),
      ],
    );
  }
}

/// 이번 달 지출과 저축 두 칸. 글자 길이가 달라도 두 칸 높이를 맞춘다.
class _MetricTiles extends StatelessWidget {
  const _MetricTiles({
    required this.totals,
    required this.onSpending,
    required this.onSaving,
  });

  final BudgetSummary totals;
  final VoidCallback onSpending;
  final VoidCallback onSaving;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Expanded(
            child: _MetricTile(
              tapKey: const Key('home-spending'),
              onTap: onSpending,
              icon: Icons.receipt_long_outlined,
              label: '총지출',
              amount: totals.spending,
              amountKey: const Key('spending'),
              caption: '저축 포함',
            ),
          ),
          Expanded(
            child: _MetricTile(
              tapKey: const Key('home-saving'),
              onTap: onSaving,
              icon: Icons.savings_outlined,
              label: '저축',
              amount: totals.saving,
              amountKey: const Key('saving'),
              caption: '예정 금액 포함',
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.tapKey,
    required this.onTap,
    required this.icon,
    required this.label,
    required this.amount,
    required this.amountKey,
    required this.caption,
  });

  final IconData icon;
  final String label;
  final int amount;
  final Key amountKey;
  final String caption;
  final Key tapKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      child: _TapArea(
        tapKey: tapKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                spacing: 6,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: icon == Icons.savings_outlined
                        ? context.appColors.positiveText
                        : context.appColors.accentText,
                  ),
                  Expanded(
                    child: Text(
                      keepAll(label),
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              AmountText(
                amount,
                textKey: amountKey,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                keepAll(caption),
                style: theme.textTheme.labelSmall?.copyWith(fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 카드: 이번 달 사용분(다음 달 청구 예정)과 카드별 소계, 저번 달 사용분(이번 달 카드 지출).
/// 사용액과 출금액은 각각 근거가 되는 내역을 연다.
class _CardSection extends StatelessWidget {
  const _CardSection({
    required this.summary,
    required this.month,
    required this.onUsage,
    required this.onBills,
  });

  final MonthSummary summary;
  final YearMonth month;
  final VoidCallback onUsage;
  final VoidCallback onBills;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = summary.totals;
    final lineStyle = theme.textTheme.bodySmall;
    return Card(
      key: const Key('card-section'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            const SectionTitle(icon: Icons.credit_card, title: '신용카드'),
            _CardUsageRow(
              key: const Key('card-usage'),
              onTap: onUsage,
              month: month.next,
              title: '이번 달 사용분',
              // 왼쪽 배지의 달이 사용한 달이 아니라 출금 달임을 옆 글로 밝힌다.
              caption: '${month.next.month}월 출금 예정',
              amount: totals.cardUsage,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
              ),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 48,
                  bottom: summary.cards.isEmpty ? 0 : 8,
                ),
                child: Column(
                  children: [
                    for (final (:card, :amount) in summary.cards)
                      Padding(
                        key: ValueKey('card-${card.id}'),
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: _AmountPair(
                          amount: amount,
                          style: lineStyle?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          label: Text(
                            card.name,
                            overflow: TextOverflow.ellipsis,
                            style: lineStyle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            _CardUsageRow(
              key: const Key('card-bills'),
              onTap: onBills,
              month: month,
              title: '저번 달 사용분',
              caption: '${month.month}월 출금 · 신용카드 대금 ${summary.cardBillCount}건',
              amount: totals.cardBillTotal,
            ),
          ],
        ),
      ),
    );
  }
}

/// 카드 영역의 한 줄. 왼쪽 네모에 청구·출금 달을 적는다. 누르면 그 줄에 맞는 상세를 연다.
class _CardUsageRow extends StatelessWidget {
  const _CardUsageRow({
    required this.onTap,
    required this.month,
    required this.title,
    required this.caption,
    required this.amount,
    super.key,
  });

  final YearMonth month;
  final String title;
  final String caption;
  final int amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            spacing: 12,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${month.month}월',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _AmountPair(
                  amount: amount,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  label: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        keepAll(title),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(keepAll(caption), style: theme.textTheme.labelSmall),
                    ],
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryLoading extends StatelessWidget {
  const _SummaryLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      key: Key('summary-loading'),
      padding: EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _SummaryFailed extends StatelessWidget {
  const _SummaryFailed();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('summary-failed'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
        child: Text(
          keepAll('이 달 요약을 불러오지 못했어요.\n잠시 후 다시 열어 주세요.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ),
    );
  }
}
