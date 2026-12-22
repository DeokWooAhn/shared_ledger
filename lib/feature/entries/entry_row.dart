import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/ledger_period.dart';
import '../../domain/model/member.dart';
import '../../domain/model/month_ledger.dart';
import '../../domain/model/payment_method.dart';
import '../../domain/model/year_month.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/entry_kind_label.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/member_avatar.dart';
import '../../domain/format/won.dart';
import 'entries_notifier.dart';
import 'entry_form_notifier.dart';

// 내역 탭과 달력이 같이 쓰는 항목 한 줄, 표시, 고치기 흐름.

/// 입력 화면을 열고, 닫힐 때의 결과를 돌려준다. 화면 이동은 router.dart가 정해서 넘겨준다.
typedef OpenEntryForm =
    Future<EntryFormOutcome?> Function(
      BuildContext context,
      EntryFormArgs args,
    );

/// 목록에 보이는 짧은 날짜. 예: '10/25'
String entryShortDate(DateTime date) => '${date.month}/${date.day}';

/// 지급 전 고정 지출(받기 전 고정 수입)의 예정일. 항목의 달 [month]의 마지막 날이면 '말일', 아니면 짧은 날짜다.
/// 쉬는 날이라 지난달로 앞당겨진 예정일은 그 달의 말일이어도 날짜로 보인다. 예: '말일', '10/25', '12/31'
///
/// 가계부의 기간이 두 달에 걸치면(월급날 기준, [spansMonths]) 어느 달의 말일인지 헷갈려서 늘 날짜로 보인다(2026-12-15).
String entryDueDate(
  DateTime dueOn, {
  required YearMonth month,
  bool spansMonths = false,
}) =>
    !spansMonths &&
        YearMonth.of(dueOn) == month &&
        DateTime(dueOn.year, dueOn.month, dueOn.day + 1).month != dueOn.month
    ? '말일'
    : entryShortDate(dueOn);

String entriesFailureMessage(EntriesFailure failure) => switch (failure) {
  EntriesFailure.restoreOffline => '연결되지 않아 꺼내지 못했어요.\n항목은 휴지통에 남아 있어요.',
  EntriesFailure.restoreGone => '그사이 휴지통에서 꺼냈거나 지운 항목이에요.',
  EntriesFailure.restore => '꺼내지 못했어요.\n잠시 후 다시 시도해 주세요.',
  EntriesFailure.addMonthOffline =>
    '연결되지 않아 이 달 가계부를 만들지 못했어요.\n연결된 뒤에 다시 해 주세요.',
  EntriesFailure.addMonth => '이 달 가계부를 만들지 못했어요.\n잠시 후 다시 시도해 주세요.',
};

/// 항목의 자리. 모르는 자리 값(규칙이 owner·partner 말고는 막는다)은 관리자로 그린다.
MemberSlot entryMemberSlot(String memberId) =>
    MemberSlot.values.asNameMap()[memberId] ?? MemberSlot.owner;

/// 고치기 화면을 열고, 휴지통에 넣거나 고정 지출·고정 수입을 그만하고 돌아오면 '되돌리기'를 띄운다.
///
/// 되돌리기 실패는 [entriesNotifierProvider]의 실패로 오니, 부르는 화면이 그 실패를 듣고 알린다.
/// 되돌리기는 부른 화면이 닫힌 뒤에도(내역 탭에서 연 달력을 닫음) 누를 수 있어서, 스낵바가 떠 있는 동안
/// autoDispose Notifier를 살려 두고 누를 때 되살린다.
Future<void> editEntryWithUndo(
  BuildContext context,
  OpenEntryForm openForm,
  LedgerEntry entry,
  YearMonth month,
) async {
  // await 뒤에는 context가 사라졌을 수 있어서 미리 잡아 둔다.
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final uid = container.read(authUserProvider).asData?.value?.uid;
  final ledgerId = container.read(currentLedgerProvider)?.id;
  // 화면이나 스낵바가 떠 있는 사이에 계정·가계부·권한이 바뀔 수 있다.
  bool canUndo() =>
      messenger.mounted &&
      uid != null &&
      ledgerId != null &&
      container.read(authUserProvider).asData?.value?.uid == uid &&
      container.read(currentLedgerProvider)?.id == ledgerId &&
      (container.read(myRoleProvider)?.canWrite ?? false);

  final outcome = await openForm(
    context,
    EntryFormArgs.edit(entry: entry, month: month),
  );
  final (message, undo) = switch (outcome) {
    EntryTrashed() => (
      '휴지통에 넣었어요.',
      () => container
          .read(entriesNotifierProvider.notifier)
          .restore(entry, month),
    ),
    FixedEntryStopped(:final template, :final months) => (
      months.isEmpty
          ? '${entryKindLabel(template.kind)}을 그만했어요.\n완료한 내역은 그대로 남아요.'
          : '${entryKindLabel(template.kind)}을 그만했어요.\n미완료 항목 ${months.length}건을 휴지통에 넣었어요.',
      () => container
          .read(entriesNotifierProvider.notifier)
          .resumeFixed(template, months),
    ),
    InstallmentStopped(:final ledgerId, :final installment, :final months) => (
      '할부를 그만했어요.\n이 달부터 남은 회차를 휴지통에 넣었어요.',
      () => container
          .read(entriesNotifierProvider.notifier)
          .resumeInstallment(ledgerId, installment, months),
    ),
    EntrySaved() || null => (null, null),
  };
  if (message == null || undo == null || !canUndo()) return;
  final keepController = container.listen(entriesNotifierProvider, (_, _) {});
  final snackBar = messenger.showSnackBar(
    SnackBar(
      key: const Key('trashed-snack-bar'),
      content: Text(keepAll(message)),
      // 동작이 있는 스낵바는 기본으로 계속 떠 있다. 되돌리기는 잠깐만 보여준다.
      persist: false,
      duration: const Duration(seconds: 5),
      action: SnackBarAction(
        key: const Key('restore-entry'),
        label: '되돌리기',
        onPressed: () {
          if (canUndo()) {
            unawaited(undo());
          } else if (messenger.mounted) {
            messenger.showSnackBar(
              SnackBar(content: Text(keepAll('가계부나 권한이 바뀌어 되돌릴 수 없어요.'))),
            );
          }
        },
      ),
    ),
  );
  unawaited(snackBar.closed.whenComplete(keepController.close));
}

/// 항목 한 줄: 누구 몫인지, 제목과 결제수단·날짜, 금액과 지급 전·받기 전·전송 대기 표시.
///
/// [showKind]면 제목 아래 줄 앞에 종류를 붙인다(종류가 섞인 달력의 날 목록).
class EntryRow extends ConsumerWidget {
  const EntryRow({
    required this.entry,
    required this.month,
    required this.member,
    required this.methods,
    required this.onTap,
    this.showKind = false,
    this.unsent = false,
    super.key,
  });

  final LedgerEntry entry;

  /// [entry]가 들어 있는 가계부의 달. 예정일이 이 달의 말일인지 가를 때 쓴다([entryDueDate]).
  final YearMonth month;
  final Member member;
  final Map<String, PaymentMethod> methods;

  /// null이면 읽기 전용 상세를 연다.
  final VoidCallback? onTap;
  final bool showKind;

  /// 연결이 끊긴 채 더해 아직 서버에 올라가지 않았다([MonthLedger.unsentIds]). 상대에게는 아직 보이지 않는다.
  final bool unsent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final info = _EntryInfo(
      entry,
      month,
      methods,
      spansMonths: !isCalendarStartDay(ref.watch(monthStartDayProvider)),
    );
    final meta = info.meta(showKind: showKind);
    return InkWell(
      onTap:
          onTap ??
          () => unawaited(_showEntryDetail(context, ref, entry, month)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            spacing: 12,
            children: [
              MemberAvatar(member: member, size: 36),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      info.title,
                      semanticsIdentifier: 'entry-title-${entry.id}',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 13,
                          color: colors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .48,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 4,
                  children: [
                    Text(
                      info.amount,
                      textAlign: TextAlign.end,
                      semanticsIdentifier: 'entry-amount-${entry.id}',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: info.amountColor(context),
                          )
                          .tabularFigures,
                    ),
                    if (info.pending case final pending?) StatusPill(pending),
                    if (info.autoSettled)
                      Text(
                        '자동 완료 이력',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    if (unsent) UnsentPill(key: ValueKey('unsent-${entry.id}')),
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

/// 목록과 보기 전용 상세에서 같은 날짜·상태·금액을 보여준다.
class _EntryInfo {
  const _EntryInfo(
    this.entry,
    this.month,
    this.methods, {
    required this.spansMonths,
  });

  final LedgerEntry entry;
  final YearMonth month;
  final Map<String, PaymentMethod> methods;
  final bool spansMonths;

  String get amount => switch (entry.amount) {
    final value? => won(value),
    null => '금액 미정',
  };

  Color? amountColor(BuildContext context) => switch (entry) {
    Income() || FixedIncome() => context.appColors.positiveText,
    PlannedExpense(amount: null) => context.appColors.warningText,
    PlannedExpense() || ExtraExpense() || CardBill() => null,
  };

  String? get pending => switch (entry) {
    PlannedExpense(isPaid: false) => '지급 전',
    FixedIncome(isReceived: false) => '받기 전',
    PlannedExpense() ||
    FixedIncome() ||
    ExtraExpense() ||
    Income() ||
    CardBill() => null,
  };

  bool get autoSettled => switch (entry) {
    PlannedExpense(:final autoSettled) ||
    FixedIncome(:final autoSettled) => autoSettled,
    Income() || ExtraExpense() || CardBill() => false,
  };

  String _methodName(String id) => methods[id]?.name ?? '결제수단 없음';

  String get title => switch (entry) {
    Income(:final title) ||
    FixedIncome(:final title) ||
    PlannedExpense(:final title) ||
    ExtraExpense(:final title) => title,
    CardBill(:final cardId) => methods[cardId]?.name ?? '신용카드 없음',
  };

  // 제목 아래 한 줄: (종류,) 결제수단, 날짜(지급 전·받기 전이면 고정 지출·고정 수입의 예정일), 메모.
  // [spansMonths]면 가계부의 기간이 두 달에 걸친다(월급날 기준).
  String meta({bool showKind = false, bool showMemo = true}) {
    final entry = this.entry;
    final date = entry.date;
    final day = date == null ? null : entryShortDate(date);
    final parts = switch (entry) {
      Income() => [if (day != null) '$day 입금'],
      FixedIncome(:final dueOn) => [
        if (day != null)
          '$day 입금'
        else if (dueOn != null)
          '${entryDueDate(dueOn, month: month, spansMonths: spansMonths)} 예정',
      ],
      PlannedExpense(:final paymentMethodId, :final dueOn) => [
        _methodName(paymentMethodId),
        if (day != null)
          methods[paymentMethodId]?.kind == PaymentKind.card
              ? '$day 결제'
              : '$day 지급'
        else if (dueOn != null)
          '${entryDueDate(dueOn, month: month, spansMonths: spansMonths)} 예정',
      ],
      ExtraExpense(:final paymentMethodId) => [
        _methodName(paymentMethodId),
        ?day,
      ],
      CardBill() => [if (day != null) '$day 출금'],
    };
    return [
      if (showKind) entryKindLabel(entry.kind),
      ...parts,
      if (showMemo) ?entry.memo,
    ].join(' · ');
  }
}

Future<void> _showEntryDetail(
  BuildContext context,
  WidgetRef ref,
  LedgerEntry entry,
  YearMonth month,
) async {
  final uid = ref.read(authUserProvider).value?.uid;
  final ledgerId = ref.read(currentLedgerProvider)?.id;
  if (uid == null || ledgerId == null) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _EntryDetailSheet(
      uid: uid,
      ledgerId: ledgerId,
      month: month,
      kind: entry.kind,
      id: entry.id,
    ),
  );
}

/// 시트가 열린 사이 다른 사람이 고치거나 휴지통에 넣을 수 있어 id로 다시 찾는다.
class _EntryDetailSheet extends ConsumerWidget {
  const _EntryDetailSheet({
    required this.uid,
    required this.ledgerId,
    required this.month,
    required this.kind,
    required this.id,
  });

  final String uid;
  final String ledgerId;
  final YearMonth month;
  final EntryKind kind;
  final String id;

  LedgerEntry? _currentEntry(WidgetRef ref) {
    if (ref.watch(authUserProvider).value?.uid != uid ||
        ref.watch(currentLedgerProvider)?.id != ledgerId ||
        ref.watch(myRoleProvider) == null) {
      return null;
    }
    final ledger = ref.watch(monthLedgerOfProvider(month)).asData?.value;
    if (ledger == null) return null;
    final entries = switch (kind) {
      EntryKind.income => ledger.incomes,
      EntryKind.fixedIncome => ledger.fixedIncomes,
      EntryKind.planned => ledger.plannedExpenses,
      EntryKind.extra => ledger.extraExpenses,
      EntryKind.cardBill => ledger.cardBills,
    };
    return entries.where((e) => e.id == id).firstOrNull;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final entry = _currentEntry(ref);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const Key('entry-detail'),
        padding: const EdgeInsets.fromLTRB(24, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('내역 상세', style: theme.textTheme.titleMedium),
                ),
                const CloseButton(),
              ],
            ),
            if (entry == null)
              Text(keepAll('이 항목을 더 이상 볼 수 없어요.'))
            else
              ..._details(context, ref, entry),
          ],
        ),
      ),
    );
  }

  List<Widget> _details(
    BuildContext context,
    WidgetRef ref,
    LedgerEntry entry,
  ) {
    final theme = Theme.of(context);
    final members = ref.watch(membersProvider).value ?? const [];
    final member = memberIn(members, entryMemberSlot(entry.memberId));
    final methods = ref.watch(paymentMethodsProvider).value ?? const [];
    final info = _EntryInfo(entry, month, {
      for (final m in methods) m.id: m,
    }, spansMonths: !isCalendarStartDay(ref.watch(monthStartDayProvider)));
    final meta = info.meta(showMemo: false);
    return [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(entryKindLabel(kind)),
          if (info.pending case final pending?) StatusPill(pending),
        ],
      ),
      Text(
        info.title,
        key: const Key('entry-detail-title'),
        style: theme.textTheme.titleLarge,
      ),
      Text(
        info.amount,
        style: theme.textTheme.headlineSmall
            ?.copyWith(
              fontWeight: FontWeight.w700,
              color: info.amountColor(context),
            )
            .tabularFigures,
      ),
      Row(
        spacing: 8,
        children: [
          MemberAvatar(member: member, size: 32),
          Expanded(child: Text(member.name)),
        ],
      ),
      if (meta.isNotEmpty) Text(meta),
      if (info.autoSettled)
        Text(keepAll('자동 완료 이력이 있어요.\n실제 입출금이나 결제 내역을 확인해 주세요.')),
      if (entry.memo case final memo?) ...[
        const Divider(),
        Text('메모', style: theme.textTheme.titleSmall),
        Text(memo, key: const Key('entry-detail-memo')),
      ],
    ];
  }
}

/// 미완료 상태 표시('지급 전', '받기 전'). 글자로 뜻을 전하므로 색만으로 구분하지 않는다.
class StatusPill extends StatelessWidget {
  const StatusPill(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.warningSoft,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: colors.warningText,
        ),
      ),
    );
  }
}

/// 아직 서버에 올라가지 않은 항목의 표시('전송 대기'). 연결되어 서버가 받으면 사라진다.
///
/// 할 일이 남았다는 '지급 전'·'받기 전'과 섞이지 않게 색을 채우지 않고, 테두리와 흐린 글자로 그린다.
class UnsentPill extends StatelessWidget {
  const UnsentPill({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outline),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          Icon(Icons.cloud_upload_outlined, size: 12, color: colors.textMuted),
          Flexible(
            child: Text(
              '전송 대기',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
