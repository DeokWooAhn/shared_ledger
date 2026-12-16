import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/month_header.dart';
import '../../domain/model/holidays.dart';
import '../../domain/model/year_month.dart';
import 'calendar_colors.dart';

/// 날짜를 고르는 시트를 띄우고 고른 날을 돌려준다. 고르지 않고 닫으면 null.
///
/// [initial]이 고른 날로 보이는 달에서 열고, [first]부터 [last]까지의 날만 누를 수 있다(시각은 보지 않는다).
/// [ledgerMonth]를 주면 [first]·[last] 대신 그달 가계부의 기간을 지켜봐서, 연 동안 가계부 시작일이 바뀌면 고를 수 있는 날도 바뀐다.
/// [today]는 오늘 표시, [title]은 시트 제목(예: '받은 날')이다. 일요일·공휴일은 내역 달력처럼 빨갛다.
/// 공휴일 이름은 화면에 적지 않고 화면 읽기 도구만 칸마다 읽는다(2026-12-14).
Future<DateTime?> showDatePickSheet(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  required DateTime today,
  required String title,
  YearMonth? ledgerMonth,
}) => showModalBottomSheet<DateTime>(
  context: context,
  showDragHandle: true,
  // 6주인 달은 기본 높이(화면의 9/16)를 넘을 수 있어서, 내용만큼 키우고 넘치면 스크롤한다.
  isScrollControlled: true,
  builder: (_) => _DatePickSheet(
    initial: _dateOnly(initial),
    first: _dateOnly(first),
    last: _dateOnly(last),
    today: _dateOnly(today),
    title: title,
    ledgerMonth: ledgerMonth,
  ),
);

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// 날짜 고르기 시트. 달 이름과 이전·다음 달 단추, 요일 머리, 한 달 날짜 칸을 놓는다. 칸을 누르면 그 날을 돌려주며 닫힌다.
///
/// 보고 있는 달은 이 시트에서만 쓰는 상태라 위젯이 갖는다. 공휴일은 그해 공휴일 공급자로 읽고, 못 읽었으면 일요일만 빨갛다.
class _DatePickSheet extends ConsumerStatefulWidget {
  const _DatePickSheet({
    required this.initial,
    required this.first,
    required this.last,
    required this.today,
    required this.title,
    required this.ledgerMonth,
  });

  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final DateTime today;
  final String title;
  final YearMonth? ledgerMonth;

  @override
  ConsumerState<_DatePickSheet> createState() => _DatePickSheetState();
}

class _DatePickSheetState extends ConsumerState<_DatePickSheet> {
  late YearMonth _month = YearMonth.of(widget.initial);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final month = _month;
    final holidays =
        ref.watch(holidaysOfYearProvider(month.year)).value ?? const Holidays();
    final (:first, :last) = switch (widget.ledgerMonth) {
      final ledgerMonth? => ref.watch(ledgerPeriodProvider(ledgerMonth)),
      null => (first: widget.first, last: widget.last),
    };
    bool inRange(DateTime date) => !date.isBefore(first) && !date.isAfter(last);
    final canGoBack = month.compareTo(YearMonth.of(first)) > 0;
    final canGoForward = month.compareTo(YearMonth.of(last)) < 0;
    // 일요일이 첫 칸이다. DateTime.weekday는 월요일이 1, 일요일이 7이다.
    final leading = DateTime(month.year, month.month).weekday % 7;
    final length = DateTime(month.year, month.month + 1, 0).day;
    final weeks = (leading + length + 6) ~/ 7;
    final initial = widget.initial;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Semantics(
                    header: true,
                    child: Text(
                      widget.title,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      key: const Key('date-pick-prev'),
                      tooltip: '이전 달',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: canGoBack
                          ? () => setState(() => _month = month.previous)
                          : null,
                    ),
                    Expanded(
                      child: Text(
                        yearMonthLabel(month),
                        key: const Key('date-pick-month'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      key: const Key('date-pick-next'),
                      tooltip: '다음 달',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: canGoForward
                          ? () => setState(() => _month = month.next)
                          : null,
                    ),
                  ],
                ),
                ExcludeSemantics(
                  child: Row(
                    children: [
                      for (final (index, name) in weekdayNames.indexed)
                        Expanded(
                          child: Text(
                            name,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: weekdayColor(context, index),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                for (var week = 0; week < weeks; week++)
                  Row(
                    children: [
                      for (var column = 0; column < 7; column++)
                        Expanded(
                          child: switch (week * 7 + column - leading + 1) {
                            final day when day >= 1 && day <= length =>
                              _DateCell(
                                date: DateTime(month.year, month.month, day),
                                holiday: holidays.nameOf(
                                  DateTime(month.year, month.month, day),
                                ),
                                selected:
                                    initial ==
                                    DateTime(month.year, month.month, day),
                                today:
                                    widget.today ==
                                    DateTime(month.year, month.month, day),
                                enabled: inRange(
                                  DateTime(month.year, month.month, day),
                                ),
                              ),
                            _ => const SizedBox(height: _cellHeight),
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// 날짜 칸 높이. 누를 수 있는 것은 48 이상이다.
const _cellHeight = 48.0;

/// 날짜 한 칸. 숫자 색은 고른 날 > 오늘 > 공휴일·일요일(빨강) > 토요일(파랑) > 나머지 순이다(내역 달력과 같다).
/// 고를 수 없는 날은 흐리게 그리고 누를 수 없다. 누르면 그 날을 돌려주며 시트를 닫는다.
class _DateCell extends StatelessWidget {
  const _DateCell({
    required this.date,
    required this.holiday,
    required this.selected,
    required this.today,
    required this.enabled,
  });

  final DateTime date;

  /// 그날이 공휴일이면 그 이름.
  final String? holiday;
  final bool selected;
  final bool today;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.appColors;
    final holiday = this.holiday;
    final color = selected
        ? scheme.onPrimary
        : today
        ? colors.accentText
        : holiday != null
        ? scheme.error
        : weekdayColor(context, date.weekday % 7, fallback: scheme.onSurface);
    final label = [
      '${date.month}월 ${date.day}일 ${weekdayName(date)}요일',
      ?holiday,
      if (today) '오늘',
    ].join(' ');
    final VoidCallback? onTap = enabled
        ? () => Navigator.of(context).pop(date)
        : null;
    // 칸 안의 숫자 대신 한 문장으로 읽는다. excludeSemantics가 InkWell의 누르기 동작도 숨기므로
    // 누르기는 Semantics.onTap으로 다시 단다.
    return Semantics(
      key: Key('date-pick-${holidayKey(date)}'),
      label: label,
      button: true,
      enabled: enabled,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        borderRadius: BorderRadius.circular(_cellHeight / 2),
        child: SizedBox(
          height: _cellHeight,
          child: Center(
            child: Opacity(
              // 고를 수 없는 날은 흐리게 둔다.
              opacity: enabled ? 1 : 0.38,
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? scheme.primary : null,
                  border: today && !selected
                      ? Border.all(color: scheme.primary, width: 1.5)
                      : null,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected || today
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
