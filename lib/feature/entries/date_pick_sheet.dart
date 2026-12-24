import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/month_header.dart';
import '../../domain/model/holidays.dart';
import '../../domain/model/year_month.dart';
import 'calendar_colors.dart';

/// 날짜를 고르는 시트를 띄우고 고른 날을 돌려준다. 고르지 않고 닫으면 null.
///
/// [initial]이 고른 날로 보이는 달에서 열고, [first]부터 [last]까지의 날만 누를 수 있다(시각은 보지 않는다).
/// [ledgerMonth]를 주면 [first]·[last] 대신 그달 가계부의 기간을 지켜봐서, 연 동안 가계부 시작일이 바뀌면 고를 수 있는 날도 바뀐다.
/// 이때 기간 밖의 날을 누르면 고를 수 있는 기간과 그날을 적을 달을 토스트로 알린다(2026-12-24).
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

  // 스낵바는 이 시트 뒤에 가려져서, 시트보다 위에 그리는 토스트를 따로 띄운다.
  final _toast = OverlayPortalController();

  // 토스트로 알리는 날. 문구 대신 날을 두고 그릴 때 문구를 만들어, 떠 있는 동안 기간이 바뀌면 문구도 바뀐다.
  DateTime? _toastDate;
  Timer? _toastTimer;

  void _showToast(DateTime date) {
    _toastTimer?.cancel();
    setState(() => _toastDate = date);
    _toast.show();
    _toastTimer = Timer(_toastDuration, _toast.hide);
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  // [date]가 든 가계부 달. [ledgerMonth]에서 시작해 기간이 [date]를 담을 때까지 옆 달로 간다.
  YearMonth _ledgerMonthOf(DateTime date, YearMonth ledgerMonth) {
    var month = ledgerMonth;
    while (date.isBefore(ref.watch(ledgerPeriodProvider(month)).first)) {
      month = month.previous;
    }
    while (date.isAfter(ref.watch(ledgerPeriodProvider(month)).last)) {
      month = month.next;
    }
    return month;
  }

  // [date]를 고를 수 없는 이유. 가계부 달 없이 연 시트면 알릴 달이 없어 null이다.
  String? _blockedReason(DateTime date) {
    final ledgerMonth = widget.ledgerMonth;
    if (ledgerMonth == null) return null;
    final current = ref.watch(thisLedgerMonthProvider);
    final period = ref.watch(ledgerPeriodProvider(ledgerMonth));
    final target = _ledgerMonthOf(date, ledgerMonth);
    return '${monthLabel(ledgerMonth, current: current)} 가계부는 ${ledgerPeriodLabel(period)}만 고를 수 있어요.\n'
        '${date.month}월 ${date.day}일은 ${monthLabel(target, current: current)} 가계부에 적어 주세요.';
  }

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
    // 기간이 바뀌어 고를 수 있게 된 날이면 알릴 것이 없다.
    final toastDate = _toastDate;
    final toastText = toastDate == null || inRange(toastDate)
        ? null
        : _blockedReason(toastDate);
    return OverlayPortal(
      controller: _toast,
      overlayChildBuilder: (_) =>
          toastText == null ? const SizedBox.shrink() : _Toast(text: toastText),
      child: SafeArea(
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
                              final day when day >= 1 && day <= length => _cell(
                                DateTime(month.year, month.month, day),
                                holidays: holidays,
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
      ),
    );
  }

  Widget _cell(
    DateTime date, {
    required Holidays holidays,
    required bool enabled,
  }) {
    final reason = enabled ? null : _blockedReason(date);
    return _DateCell(
      date: date,
      holiday: holidays.nameOf(date),
      selected: widget.initial == date,
      today: widget.today == date,
      enabled: enabled,
      blockedReason: reason,
      onBlockedTap: reason == null ? null : () => _showToast(date),
    );
  }
}

// 날짜 칸 높이. 누를 수 있는 것은 48 이상이다.
const _cellHeight = 48.0;

// 토스트를 보여 주는 시간. 스낵바의 기본값과 같다.
const _toastDuration = Duration(seconds: 4);

/// 날짜 시트 위, 화면 아래쪽에 잠깐 뜨는 안내. 색은 스낵바와 같다. 밑의 날짜 칸을 누를 수 있게 터치를 받지 않는다.
class _Toast extends StatelessWidget {
  const _Toast({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return IgnorePointer(
      child: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Semantics(
            liveRegion: true,
            child: Material(
              key: const Key('date-pick-toast'),
              color: scheme.inverseSurface,
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Text(
                  keepAll(text),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onInverseSurface,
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

/// 날짜 한 칸. 숫자 색은 고른 날 > 오늘 > 공휴일·일요일(빨강) > 토요일(파랑) > 나머지 순이다(내역 달력과 같다).
/// 누르면 그 날을 돌려주며 시트를 닫는다. 고를 수 없는 날은 흐리게 그리고, 누르면 [onBlockedTap]을 부른다.
class _DateCell extends StatelessWidget {
  const _DateCell({
    required this.date,
    required this.holiday,
    required this.selected,
    required this.today,
    required this.enabled,
    required this.blockedReason,
    required this.onBlockedTap,
  });

  final DateTime date;

  /// 그날이 공휴일이면 그 이름.
  final String? holiday;
  final bool selected;
  final bool today;
  final bool enabled;

  /// 고를 수 없는 이유. 화면 읽기 도구는 누르지 않아도 칸에서 바로 읽는다.
  final String? blockedReason;
  final VoidCallback? onBlockedTap;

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
      hint: blockedReason,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap ?? onBlockedTap,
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
