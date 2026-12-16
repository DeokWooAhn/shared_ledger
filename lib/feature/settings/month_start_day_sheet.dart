import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widget/form_parts.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/labeled_field.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/ledger_period.dart';
import 'month_start_day_notifier.dart';
import 'setting_sheet.dart';

/// 가계부 시작일의 짧은 이름. 예: '달력대로', '월급날 25일부터'
String monthStartDayLabel(int startDay) =>
    isCalendarStartDay(startDay) ? '달력대로' : '월급날 $startDay일부터';

/// 가계부 시작일을 바꾸지 못했을 때의 안내.
String monthStartDayFailureMessage(MonthStartDayFailure failure) =>
    switch (failure) {
      MonthStartDayFailure.offline =>
        '인터넷에 연결된 뒤에 다시 시도해 주세요.\n설정은 연결돼 있을 때만 바꿀 수 있어요.',
      MonthStartDayFailure.gone => '그사이 가계부가 없어져서 바꾸지 못했어요.',
      MonthStartDayFailure.redate =>
        '고정 항목의 예정일을 다시 정하지 못해 가계부 시작일을 바꾸지 않았어요.\n'
            '연결된 뒤에 다시 저장해 주세요.',
      MonthStartDayFailure.save => '저장하지 못했어요.\n잠시 후 다시 시도해 주세요.',
    };

/// 월급날부터를 처음 고를 때 보여 줄 월급날.
const _defaultPayday = 25;

/// 가계부 시작일 시트. 달력대로(1일~말일)와 월급날부터(2~28일)를 고르고 저장한다. 관리자만 연다.
///
/// 고르는 중인 값은 저장 전에는 가계부에 넣지 않아서 위젯이 갖는다. 저장하면 닫힌다.
class MonthStartDaySheet extends ConsumerStatefulWidget {
  const MonthStartDaySheet({required this.startDay, super.key});

  /// 지금 가계부의 한 달의 시작일.
  final int startDay;

  @override
  ConsumerState<MonthStartDaySheet> createState() => _MonthStartDaySheetState();
}

class _MonthStartDaySheetState extends ConsumerState<MonthStartDaySheet> {
  late var _startDay = isCalendarStartDay(widget.startDay)
      ? ledgerCalendarStartDay
      : widget.startDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(monthStartDayNotifierProvider);
    ref.listen(monthStartDayNotifierProvider.select((s) => s.done), (_, done) {
      if (done) Navigator.of(context).pop();
    });
    final failure = state.failure;
    final calendar = isCalendarStartDay(_startDay);
    final enabled = !state.busy;
    return SettingSheet(
      title: '가계부 시작일',
      children: [
        ChoiceGroup(
          label: '한 달',
          children: [
            ChoicePill(
              key: const Key('month-start-calendar'),
              label: '달력대로',
              selected: calendar,
              onSelected: enabled
                  ? () => setState(() => _startDay = ledgerCalendarStartDay)
                  : null,
            ),
            ChoicePill(
              key: const Key('month-start-payday'),
              label: '월급날부터',
              selected: !calendar,
              // 이미 골랐으면 누를 때 바꾸지 않는다. null로 두면 고른 칩이 꺼진 모양으로 흐리게 보인다.
              onSelected: enabled
                  ? () {
                      if (calendar) setState(() => _startDay = _defaultPayday);
                    }
                  : null,
            ),
          ],
        ),
        if (!calendar)
          LabeledField(
            label: '월급날',
            child: DropdownButtonFormField<int>(
              key: const Key('month-start-day'),
              initialValue: _startDay,
              items: [
                for (var day = 2; day <= ledgerMonthStartDayMax; day++)
                  DropdownMenuItem(value: day, child: Text('매달 $day일')),
              ],
              onChanged: enabled
                  ? (day) {
                      if (day != null) setState(() => _startDay = day);
                    }
                  : null,
            ),
          ),
        Text(
          keepAll(
            calendar
                ? '1일부터 말일까지를 한 달로 봐요.'
                : '월급날부터 다음 월급날 전날까지를 한 달로 봐요. '
                      '월급날이 쉬는 날이면 그 전 영업일부터예요.',
          ),
          style: theme.textTheme.bodySmall,
        ),
        Text(
          keepAll('이미 적은 날짜는 그대로예요. 이번 달·다음 달 고정 항목의 예정일은 새 기준으로 다시 정해요.'),
          key: const Key('month-start-notice'),
          style: theme.textTheme.labelSmall?.copyWith(
            color: context.appColors.textMuted,
          ),
        ),
        if (failure != null)
          Semantics(
            liveRegion: true,
            child: Text(
              keepAll(monthStartDayFailureMessage(failure)),
              key: const Key('month-start-failure'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        FilledButton(
          key: const Key('month-start-save'),
          onPressed: enabled
              ? () => ref
                    .read(monthStartDayNotifierProvider.notifier)
                    .save(_startDay)
              : null,
          child: const Text('저장'),
        ),
      ],
    );
  }
}
