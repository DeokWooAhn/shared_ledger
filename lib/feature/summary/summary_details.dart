import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/month_header.dart';
import '../../core/widget/summary_parts.dart';
import '../../domain/budget/summary_entries.dart';
import '../../domain/format/won.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/year_month.dart';

/// 내역과 같은 거래 한 줄. 누르면 권한에 맞게 수정 또는 읽기 화면을 연다.
typedef SummaryRowBuilder = Widget Function(LedgerEntry entry, YearMonth month);

/// 금액이나 확인할 일의 이름과 집계 기준.
extension SummaryDescription on SummaryPart {
  String get title => switch (this) {
    SummaryPart.cash => '남는 현금',
    SummaryPart.cashIn => '들어온 돈',
    SummaryPart.cashOut => '나간 돈',
    SummaryPart.spending => '지출',
    SummaryPart.saving => '저축',
    SummaryPart.cardUsage => '신용카드 사용분',
    SummaryPart.cardBills => '신용카드 대금',
    SummaryPart.unpriced => '금액 미정',
    SummaryPart.unpaid => '지급 전 고정 지출',
    SummaryPart.unreceived => '받기 전 수입',
  };

  String get description => switch (this) {
    SummaryPart.cash =>
      '이 달에 들어온 돈에서 나간 돈을 뺐어요.\n이전 잔액은 포함하지 않아 통장 잔액과 다를 수 있어요.',
    SummaryPart.cashIn => '받은 고정 수입과 추가 수입을 합했어요.',
    SummaryPart.cashOut => '신용카드 외 수단으로 지급한 지출과 출금된 신용카드 대금을 합했어요.',
    SummaryPart.spending =>
      '저축을 뺀 고정 지출과 일상 지출의 합이에요.\n지급 전 금액도 포함해요.\n신용카드 대금은 다시 더하지 않아요.',
    SummaryPart.saving => '저축 분류의 고정 지출이에요.\n아직 지급하지 않은 예정 금액도 포함해요.',
    SummaryPart.cardUsage =>
      '지급 전 고정 지출을 포함한 신용카드 사용액이에요.\n실제 출금은 신용카드 대금에 한 번만 적어 주세요.',
    SummaryPart.cardBills => '통장에서 출금된 대금이에요.\n이미 기록한 신용카드 사용분을 지출로 다시 적지 마세요.',
    SummaryPart.unpriced =>
      '금액이 정해지지 않은 고정 지출이에요.\n금액을 적을 때까지 합계에서는 0원으로 계산해요.',
    SummaryPart.unpaid => '금액을 정했지만 지급 전인 고정 지출이에요.\n실제 지급 여부를 확인해 주세요.',
    SummaryPart.unreceived => '아직 받지 않은 고정 수입이에요.\n실제 입금 여부를 확인해 주세요.',
  };
}

/// 이 시트에서만 적용하는 필터. 내역 탭의 선택은 바꾸지 않는다.
class SummaryDetails extends ConsumerWidget {
  const SummaryDetails({
    required this.part,
    required this.ledgerId,
    required this.uid,
    required this.month,
    required this.buildRow,
    super.key,
  });

  final SummaryPart part;
  final String ledgerId;
  final String uid;
  final YearMonth month;
  final SummaryRowBuilder buildRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(currentLedgerProvider)?.id != ledgerId ||
        ref.watch(authUserProvider).asData?.value?.uid != uid ||
        ref.watch(myRoleProvider) == null ||
        ref.watch(selectedMonthProvider) != month) {
      return const SafeArea(child: Center(child: CloseButton()));
    }
    final summary = ref.watch(monthSummaryProvider);
    final entries = summary.asData?.value.entries;
    final text = Theme.of(context).textTheme;
    final groups = part == SummaryPart.cash
        ? [SummaryPart.cashIn, SummaryPart.cashOut]
        : [part];
    return SafeArea(
      top: false,
      child: CustomScrollView(
        key: Key('details-${part.name}'),
        shrinkWrap: true,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          keepAll('${yearMonthLabel(month)} · ${part.title}'),
                          style: text.titleMedium,
                        ),
                      ),
                      const CloseButton(),
                    ],
                  ),
                  if (summary is AsyncLoading)
                    const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: '이 달 요약을 불러오는 중',
                      ),
                    )
                  else if (summary is AsyncError)
                    Text(
                      keepAll('이 달 요약을 불러오지 못했어요.\n잠시 후 다시 열어 주세요.'),
                      style: text.bodyMedium,
                    )
                  else if (entries != null) ...[
                    if (part == SummaryPart.unpriced)
                      Text(
                        '${entries.of(part).length}건',
                        style: text.headlineSmall,
                      )
                    else
                      AmountText(
                        entries.total(part),
                        textKey: const Key('details-total'),
                        style: text.headlineSmall,
                      ),
                    Text(keepAll(part.description), style: text.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
          if (entries != null)
            for (final group in groups) ...[
              if (part == SummaryPart.cash)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: Text(
                      keepAll('${group.title} · ${won(entries.total(group))}'),
                      style: text.titleSmall,
                    ),
                  ),
                ),
              _list(entries.of(group)),
            ],
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }

  Widget _list(List<LedgerEntry> rows) {
    if (rows.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(keepAll('해당하는 내역이 없어요.')),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (_, index) => buildRow(rows[index], month),
      ),
    );
  }
}
