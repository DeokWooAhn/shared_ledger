import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../domain/model/expense_template.dart';
import '../../domain/model/holidays.dart';
import '../../domain/model/ledger_entries.dart';
import '../../domain/model/member.dart';
import '../../domain/model/month_ledger.dart';
import '../../domain/model/payment_method.dart';
import '../../domain/model/year_month.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widget/back_circle_button.dart';
import '../../core/widget/keep_all.dart';
import '../../core/widget/month_header.dart';
import '../../core/widget/month_picker_sheet.dart';
import '../../domain/format/won.dart';
import 'calendar_colors.dart';
import 'calendar_days.dart';
import 'entries_notifier.dart';
import 'entry_form_notifier.dart';
import 'entry_row.dart';

/// 화면 폭이 이 폭 이상이면 달력과 고른 날 목록을 두 칸으로 놓는다.
const calendarTwoColumnMinWidth = 720.0;

/// 6주인 달의 한 주 높이. 날짜 판은 늘 6주 높이라 주가 적은 달은 한 주가 그만큼 높아진다.
/// (삼성 캘린더처럼 판 높이가 달마다 같아서 밀 때 아래 칸이 들썩이지 않는다.)
const calendarWeekMinHeight = 68.0;

// 날짜 판의 쪽 번호. 0년 1월부터 센 달 수다.
int _pageOf(YearMonth month) => month.year * 12 + month.month - 1;

YearMonth _monthOfPage(int page) => YearMonth(page ~/ 12, page % 12 + 1);

/// 고른 날의 제목. 예: '10월 18일 일요일'
String calendarDayTitle(DateTime date) =>
    '${date.month}월 ${date.day}일 ${weekdayName(date)}요일';

/// 달력 화면(design/app/08). 보고 있는 달의 항목을 날짜별로 보여주고, 고른 날의 항목을 아래(넓으면 옆)에 둔다.
///
/// 날짜 판은 손가락을 따라 밀리고 옆 달이 붙어 들어온다. 반 넘게 밀거나 빠르게 튕기면 그 달에 멈추고, 멈춘 달을 본다.
/// 항목을 누르면 고치는 화면, 항목이 없는 날은 빈 칸 안내를 누르면 그날로 새 항목(일상 지출)을 연다.
/// 홈·내역 탭이 오가지 않는 달(항목이 없는 달)이면 그달 가계부를 새로 만들지 먼저 묻는다. 만들면 고정 지출이 그달에 채워진다
/// (지난 달은 채우지 않는다).
/// 그런 달을 보다가 닫으면 두 탭은 달력을 열었던 달로 돌아간다.
/// 달을 옮기면 홈·내역 탭의 달도 같이 옮긴다. 공휴일은 일요일처럼 빨간색이다. 왼쪽 위 뒤로 단추로 닫는다.
/// 저장소를 부르는 동작이 없어 Notifier 없이 공급자만 읽고, 고른 날과 판 위치는 이 화면에서만 쓰는 상태라 위젯에 둔다.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({required this.openForm, super.key});

  final OpenEntryForm openForm;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  // 고른 날. 보는 달 밖이면(달을 옮긴 뒤) 쓰지 않고 그달의 처음 날을 고른다.
  DateTime? _picked;

  late final _pages = PageController(
    initialPage: _pageOf(ref.read(selectedMonthProvider)),
  );

  // 달력을 연 달. 홈·내역 탭이 오가지 않는 달을 보다가 닫으면 이 달로 돌아간다.
  late final YearMonth _openedMonth;

  // 머리말에 보이는 달. 판을 미는 도중 반을 넘으면 바로 바뀌고(삼성 달력처럼), 보는 달([selectedMonthProvider])은
  // 판이 멈춘 뒤에 바뀐다. 보는 달을 미는 도중에 바꾸면 뒤의 탭과 날짜 목록이 판이 움직이는 동안 다시 그려져 버벅인다.
  late final _shownMonth = ValueNotifier(ref.read(selectedMonthProvider));

  // 먼 달로 넘길 때 바로 옆 쪽으로 건너뛰는 중인지. 그 건너뛰기가 끝났다는 알림으로는 달을 바꾸지 않는다.
  var _jumping = false;

  @override
  void initState() {
    super.initState();
    _openedMonth = ref.read(selectedMonthProvider);
    _pages.addListener(_followPage);
  }

  // 닫을 때 보던 달이 홈·내역 탭이 오가지 않는 달이면, 두 탭이 그 빈 달에 남지 않게 연 달로 돌려놓는다.
  // 그달에 항목을 추가했으면 그 사이에 오가는 달이 돼서 그대로 둔다.
  void _leaveMonthWithoutLedger() {
    final months = ref.read(ledgerMonthsProvider);
    if (months == null || months.contains(ref.read(selectedMonthProvider))) {
      return;
    }
    ref.read(selectedMonthProvider.notifier).select(_openedMonth);
  }

  @override
  void dispose() {
    _stopWaitingToday();
    _pages.dispose();
    _shownMonth.dispose();
    super.dispose();
  }

  DateTime get _today {
    final now = ref.read(clockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  // 이번 달이면 오늘, 다른 달이면 그달 기간의 첫날(달력대로면 1일)이 처음 고른 날이다.
  // 고른 날이 그달 기간 안이면 그날이다.
  DateTime _selectedDay(YearMonth month) {
    final period = ref.read(ledgerPeriodProvider(month));
    bool inPeriod(DateTime day) =>
        !day.isBefore(period.first) && !day.isAfter(period.last);
    final picked = _picked;
    if (picked != null && inPeriod(picked)) return picked;
    final today = _today;
    return inPeriod(today) ? today : period.first;
  }

  void _pick(DateTime day) => setState(() => _picked = day);

  // '오늘'을 누른 뒤 공휴일을 기다리는 중이면 그 구독. 사용자가 그사이 달을 직접 옮기면 끊는다.
  ProviderSubscription<bool>? _waitingToday;

  void _stopWaitingToday() {
    _waitingToday?.close();
    _waitingToday = null;
  }

  // 앱을 켜 둔 채 날짜가 바뀌었을 수 있어서, 오늘과 같은 시각으로 이번 달을 다시 정한 뒤 그달로 간다.
  // 월급날 기준인데 공휴일을 아직 받지 못했으면 지금 값으로 먼저 가고, 받은 뒤 이번 달이 달라졌으면 그달로 한 번 더 간다
  // (받기 전 값은 하루 어긋날 수 있다). 그사이 달을 직접 옮겼으면 그 달에 둔다.
  void _goToday() {
    ref
      ..invalidate(todayHolidaysProvider)
      ..invalidate(thisLedgerMonthProvider);
    _pick(_today);
    _stopWaitingToday();
    unawaited(_showMonth(ref.read(thisLedgerMonthProvider)));
    if (ref.read(todayHolidaysReadyProvider)) return;
    _waitingToday = ref.listenManual(todayHolidaysReadyProvider, (_, ready) {
      if (!ready) return;
      _stopWaitingToday();
      if (mounted) unawaited(_showMonth(ref.read(thisLedgerMonthProvider)));
    });
  }

  Future<void> _pickMonth() async {
    _stopWaitingToday();
    final picked = await showMonthPicker(
      context,
      selected: _shownMonth.value,
      current: ref.read(thisLedgerMonthProvider),
    );
    if (picked != null && mounted) unawaited(_showMonth(picked));
  }

  // 판이 반을 넘으면 머리말의 달 이름을 바로 바꾼다. 반이 안 되게 밀다 놓으면 원래 달로 돌아온다.
  void _followPage() {
    final page = _pages.page?.round();
    if (page != null) _shownMonth.value = _monthOfPage(page);
  }

  // 손가락으로 판을 미는 중인지(놓은 뒤 미끄러지는 동안도 든다). 그동안은 보는 달이 바뀌어도 판을 옮기지 않는다.
  var _dragging = false;

  // 손가락으로 판을 밀기 시작하면 '오늘'의 공휴일 대기를 끊는다(사용자가 직접 옮기는 중이다).
  // 판이 멈추면(손으로 밀었든 달 이름·오늘로 넘겼든) 그 달을 본다.
  bool _settled(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _dragging = true;
        _stopWaitingToday();
      }
      return false;
    }
    if (notification is! ScrollEndNotification) return false;
    _dragging = false;
    final page = _pages.page?.round();
    if (_jumping || page == null) return false;
    final month = _monthOfPage(page);
    // '오늘'로 간 달이 아닌 곳에 멈췄으면 사용자가 직접 옮긴 것이라 공휴일을 받아도 따라가지 않는다.
    if (month != ref.read(thisLedgerMonthProvider)) _stopWaitingToday();
    if (month != ref.read(selectedMonthProvider)) {
      ref.read(selectedMonthProvider.notifier).select(month);
    }
    return false;
  }

  // 판이 밀려 가는 중인 쪽. 멈추면 null이다.
  int? _heading;

  bool get _pagesScrolling =>
      _pages.hasClients && _pages.position.isScrollingNotifier.value;

  // 마지막으로 시작한 이동의 번호. 앞 이동이 뒤 이동에 밀려 끝나도 뒤 이동의 [_heading]을 지우지 않게 한다.
  var _moveId = 0;

  // 판을 [month]로 밀어 넘긴다. 보는 달은 판이 멈춘 뒤에 바뀐다([_settled]). 먼 달은 바로 옆 쪽으로 건너뛴 뒤
  // 한 쪽만 밀어서, 사이의 달을 지나며 그달 항목을 읽지 않는다. 움직임 줄이기를 켰으면 바로 간다.
  // 다른 쪽으로 밀려 가는 중이면 그 이동을 이 이동으로 바꾼다(지나는 쪽이 [month]여도 멈추지 않고 간다).
  Future<void> _showMonth(YearMonth month) async {
    final current = _pages.hasClients ? _pages.page?.round() : null;
    final target = _pageOf(month);
    final heading = _heading;
    if (current == null) return;
    if (current == target && (heading == null || heading == target)) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(target);
      return;
    }
    if ((target - current).abs() > 1) {
      // 건너뛰기는 그 자리에서 끝났다는 알림을 보내서, 사이의 달을 보지 않게 그동안은 따르지 않는다.
      _jumping = true;
      _pages.jumpToPage(target > current ? target - 1 : target + 1);
      _jumping = false;
    }
    final id = ++_moveId;
    _heading = target;
    try {
      await _pages.animateToPage(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } finally {
      if (id == _moveId) _heading = null;
    }
  }

  // 달 이름 옆 이전·다음 단추. 사용자가 직접 옮기는 것이라 '오늘'의 공휴일 대기를 끊는다.
  void _step(YearMonth month) {
    _stopWaitingToday();
    unawaited(_showMonth(month));
  }

  @override
  Widget build(BuildContext context) {
    final month = ref.watch(selectedMonthProvider);
    // 손으로 미는 중에 보는 달이 바뀌면(공휴일을 받아 이번 달을 따라간 경우) 판을 빼앗지 않는다.
    // 놓아서 멈추면 [_settled]가 멈춘 달을 본다.
    // 미는 도중 화면 폭이 바뀌어 판이 다시 만들어지면 멈춤 알림 없이 끝나서, 판이 실제로 움직이는 중인지도 본다.
    ref.listen(selectedMonthProvider, (_, month) {
      if (_dragging && _pagesScrolling) return;
      _dragging = false;
      unawaited(_showMonth(month));
    });
    ref.listen(entriesNotifierProvider.select((s) => s.failure), (_, failure) {
      if (failure == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(keepAll(entriesFailureMessage(failure)))),
      );
      ref.read(entriesNotifierProvider.notifier).failureShown();
    });
    final ledger = ref.watch(monthLedgerProvider);
    final paymentMethods = ref.watch(paymentMethodsProvider);
    // 새 달 항목을 받는 동안에는 고른 날 목록 자리에 불러오는 중을 둔다. 판의 앞뒤 달은 미리 받아 두어서 보통은 바로 온다.
    // (이전 달 값은 쓰지 않는다. AsyncData일 때만 새 달 값이다.)
    final loaded = switch ((ledger, paymentMethods)) {
      (AsyncData(value: final ledger), AsyncData(value: final methods)) => (
        ledger,
        methods,
      ),
      _ => null,
    };
    final calendar = CalendarMonth.of(
      loaded?.$1 ?? const MonthLedger(),
      month,
      period: ref.watch(ledgerPeriodProvider(month)),
    );
    final current = ref.watch(thisLedgerMonthProvider);
    final selected = _selectedDay(month);
    final Widget body = ledger.hasError || paymentMethods.hasError
        ? const _CalendarFailed()
        : _CalendarBody(
            grid: _CalendarCard(
              pages: _pages,
              onSettled: _settled,
              undated: calendar.undatedCount,
              page: (month) => _MonthGrid(
                month: month,
                selected: _selectedDay(month),
                today: _today,
                onPick: _pick,
              ),
            ),
            panel: loaded == null
                ? const _CalendarLoading()
                : _DayPanel(
                    key: ValueKey(
                      'calendar-panel-${selected.month}-${selected.day}',
                    ),
                    day: calendar.dayOn(selected),
                    month: month,
                    methods: {
                      for (final method in loaded.$2) method.id: method,
                    },
                    openForm: widget.openForm,
                  ),
          );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _leaveMonthWithoutLedger();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              // 판을 미는 동안에는 머리말만 다시 그린다.
              ValueListenableBuilder(
                valueListenable: _shownMonth,
                builder: (context, shown, _) => _CalendarTopBar(
                  month: shown,
                  current: current,
                  onPrevious: () => _step(shown.previous),
                  onNext: () => _step(shown.next),
                  onPickMonth: _pickMonth,
                  today: _today,
                  onToday: _goToday,
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// 뒤로, 달 이름(밀어서 달 옮기기, 누르면 연·월 고르기), 오늘. 달 이름은 가운데에 둔다.
class _CalendarTopBar extends StatelessWidget {
  const _CalendarTopBar({
    required this.month,
    required this.current,
    required this.onPrevious,
    required this.onNext,
    required this.onPickMonth,
    required this.today,
    required this.onToday,
  });

  final YearMonth month;
  final YearMonth current;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onPickMonth;
  final DateTime today;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 양옆을 같은 폭으로 둬서 달 이름을 가운데에 둔다.
    const sideWidth = 64.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          SizedBox(
            width: sideWidth,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: const BackCircleButton(
                key: Key('calendar-back'),
                filled: false,
              ),
            ),
          ),
          Expanded(
            child: MonthSwipeTitle(
              month: month,
              label: monthLabel(month, current: current),
              onNext: onNext,
              onPrevious: onPrevious,
              onTap: onPickMonth,
              tapHint: '연·월 고르기',
              titleKey: const Key('calendar-month-title'),
              tapKey: const Key('calendar-month'),
              style: theme.textTheme.titleMedium?.copyWith(fontSize: 19),
            ),
          ),
          SizedBox(
            width: sideWidth,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _TodayButton(day: today.day, onPressed: onToday),
            ),
          ),
        ],
      ),
    );
  }
}

/// 오늘로 가는 단추. 삼성 달력처럼 오늘 날짜 숫자를 담은 작은 달력 모양이다.
/// 아이콘처럼 크기가 정해져 있어 글자 크기를 따르지 않고, 화면 읽기 도구는 '오늘'로 읽는다.
class _TodayButton extends StatelessWidget {
  const _TodayButton({required this.day, required this.onPressed});

  final int day;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return IconButton(
      key: const Key('calendar-today'),
      tooltip: '오늘',
      onPressed: onPressed,
      icon: ExcludeSemantics(
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 1.8),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            '$day',
            key: const Key('calendar-today-day'),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 11,
              height: 1,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// 달력과 고른 날 목록. 넓으면 두 칸, 좁으면 위아래로 놓는다.
class _CalendarBody extends StatelessWidget {
  const _CalendarBody({required this.grid, required this.panel});

  final Widget grid;

  /// 고른 날 목록. 그달 항목을 아직 받지 못했으면 불러오는 중이다.
  final Widget panel;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.fromLTRB(16, 0, 16, 24);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= calendarTwoColumnMinWidth) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: ListView(padding: padding, children: [grid]),
                  ),
                  Expanded(
                    flex: 2,
                    child: ListView(padding: padding, children: [panel]),
                  ),
                ],
              ),
            ),
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: padding,
              children: [grid, const SizedBox(height: 14), panel],
            ),
          ),
        );
      },
    );
  }
}

/// 요일 머리, 좌우로 넘기는 날짜 판, 범례, 날짜 없는 항목 안내. 요일 머리와 범례는 판을 밀어도 그대로 있다.
class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.pages,
    required this.onSettled,
    required this.undated,
    required this.page,
  });

  final PageController pages;

  /// 판이 움직이기 시작하거나 멈췄을 때. 멈추면 멈춘 달을 보게 한다.
  final NotificationListenerCallback<ScrollNotification> onSettled;

  /// 보고 있는 달의 날짜 없는 항목 수.
  final int undated;

  /// 한 달의 날짜 판.
  final Widget Function(YearMonth month) page;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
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
            ),
            // 판은 카드 폭 끝까지 밀리고, 날짜 칸의 여백은 쪽마다 둔다.
            SizedBox(
              height: calendarWeekMinHeight * 6,
              child: NotificationListener<ScrollNotification>(
                onNotification: onSettled,
                // 앞뒤 달 쪽을 미리 만들어 두어(그달 항목 구독도 같이) 미는 동안 옆 달 금액이 바로 보인다.
                child: PageView.builder(
                  key: const Key('calendar-swipe'),
                  controller: pages,
                  allowImplicitScrolling: true,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: page(_monthOfPage(index)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const _Legend(),
            if (undated > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  keepAll('날짜 없는 항목 $undated건은 내역 탭에서 볼 수 있어요.'),
                  key: const Key('calendar-undated'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: context.appColors.textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 한 달의 날짜 칸. 쪽마다 그달 항목과 그해 공휴일을 따로 읽어서, 판을 미는 동안 옆 달도 금액·공휴일이 보인다.
/// 아직 받지 못했으면 날짜만(공휴일은 일요일만 빨갛게) 그린다.
///
/// 칸은 그달 가계부의 기간이다([ledgerPeriodProvider]). 월급날 기준이라 두 달에 걸치면 달이 바뀌는 날에 `12/1`처럼 달을 적는다.
class _MonthGrid extends ConsumerWidget {
  const _MonthGrid({
    required this.month,
    required this.selected,
    required this.today,
    required this.onPick,
  });

  final YearMonth month;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger =
        ref.watch(monthLedgerOfProvider(month)).value ?? const MonthLedger();
    final period = ref.watch(ledgerPeriodProvider(month));
    final holidays = Holidays.merge([
      for (final year in {period.first.year, period.last.year})
        ref.watch(holidaysOfYearProvider(year)).value ?? const Holidays(),
    ]);
    final calendar = CalendarMonth.of(ledger, month, period: period);
    final dates = calendar.dates;
    // 일요일이 첫 칸이다. DateTime.weekday는 월요일이 1, 일요일이 7이다.
    final leading = period.first.weekday % 7;
    final weeks = (leading + dates.length + 6) ~/ 7;
    // 두 달에 걸친 기간(월급날 기준)이면 첫날과 달이 바뀌는 날에 달을 적는다. 첫날 '25'를 그달 25일로 읽지 않게 한다.
    final spansMonths = period.first.month != period.last.month;
    return Column(
      children: [
        for (var week = 0; week < weeks; week++)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < 7; column++)
                  Expanded(
                    child: switch (week * 7 + column - leading) {
                      final index when index >= 0 && index < dates.length =>
                        _DayCell(
                          key: ValueKey(_dayKey(dates[index], month)),
                          day: calendar.dayOn(dates[index]),
                          holiday: holidays.nameOf(dates[index]),
                          selected: selected == dates[index],
                          today: today == dates[index],
                          showMonth:
                              spansMonths &&
                              (index == 0 || dates[index].day == 1),
                          onTap: () => onPick(dates[index]),
                        ),
                      _ => const SizedBox.shrink(),
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

// 날짜 칸의 키. 그달 날은 'calendar-day-25'이고, 기간이 전달에 걸친 날은 'calendar-day-11-25'다.
String _dayKey(DateTime date, YearMonth month) =>
    date.year == month.year && date.month == month.month
    ? 'calendar-day-${date.day}'
    : 'calendar-day-${date.month}-${date.day}';

/// 날짜 한 칸: 날짜 숫자, 들어온 돈·나간 돈, 예정 표시. 공휴일은 일요일처럼 빨간 숫자다.
///
/// 칸은 주 높이를 다 채우고, 내용이 칸보다 크면(6주인 달에 금액·예정이 다 있는 날) 통째로 줄여 다 보여준다.
class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.holiday,
    required this.selected,
    required this.today,
    required this.onTap,
    this.showMonth = false,
    super.key,
  });

  final CalendarDay day;

  /// 숫자에 달도 적는다(`11/25`, `12/1`). 두 달에 걸친 기간의 첫날과 달이 바뀌는 날이다.
  final bool showMonth;

  /// 그날이 공휴일이면 그 이름.
  final String? holiday;
  final bool selected;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.appColors;
    final date = day.date;
    final holiday = this.holiday;
    final numberColor = selected
        ? scheme.onPrimary
        : today
        ? colors.accentText
        : holiday != null
        ? scheme.error
        : weekdayColor(context, date.weekday % 7, fallback: scheme.onSurface);
    Widget amount(String text, Color color, FontWeight weight) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(fontSize: 10, fontWeight: weight, color: color),
      ),
    );
    final label = [
      '${date.month}월 ${date.day}일 ${weekdayName(date)}요일',
      ?holiday,
      if (today) '오늘',
      if (day.income > 0) '들어온 돈 ${won(day.income)}',
      if (day.spending > 0) '지출과 신용카드 대금 ${won(day.spending)}',
      if (day.entries.any((e) => e.amount == null) ||
          day.scheduled.any((e) => e.amount == null))
        '금액 미정',
      if (day.scheduled.isNotEmpty) '예정 ${day.scheduled.length}건',
    ].join(', ');
    // 칸 안의 숫자·금액 대신 한 문장으로 읽는다. excludeSemantics가 InkWell의 누르기 동작도 숨기므로
    // 누르기는 Semantics.onTap으로 다시 단다.
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
          child: LayoutBuilder(
            builder: (context, constraints) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: constraints.maxWidth,
                child: Column(
                  spacing: 2,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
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
                          showMonth
                              ? '${date.month}/${date.day}'
                              : '${date.day}',
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: selected || today
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: numberColor,
                          ),
                        ),
                      ),
                    ),
                    if (day.income > 0)
                      amount(
                        calendarAmount(day.income),
                        colors.positiveText,
                        FontWeight.w600,
                      ),
                    if (day.spending > 0)
                      amount(
                        calendarAmount(-day.spending),
                        scheme.onSurfaceVariant,
                        FontWeight.w500,
                      ),
                    if (day.scheduled.isNotEmpty) const _PlanTag(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 지급 전 고정 지출의 예정일 표시. 테두리만 있는 작은 '예정'.
class _PlanTag extends StatelessWidget {
  const _PlanTag();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.warningText),
      ),
      child: Text(
        '예정',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: colors.warningText,
        ),
      ),
    );
  }
}

/// 칸에 쓰는 색의 뜻. 글자로도 적어서 색만으로 구분하지 않는다.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.appColors;
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    Widget item(String label, BoxDecoration dot) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Container(width: 7, height: 7, decoration: dot),
        Text(label, style: style),
      ],
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 14,
      runSpacing: 4,
      children: [
        item(
          '들어온 돈',
          BoxDecoration(shape: BoxShape.circle, color: colors.positiveText),
        ),
        item(
          '지출·신용카드 대금',
          BoxDecoration(shape: BoxShape.circle, color: scheme.onSurfaceVariant),
        ),
        item(
          '예정',
          BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: colors.warningText, width: 1.5),
          ),
        ),
      ],
    );
  }
}

/// 고른 날의 항목 목록. 항목이 없는 날은 안내 전체가 그날로 항목을 추가하는 단추다.
class _DayPanel extends ConsumerWidget {
  const _DayPanel({
    required this.day,
    required this.month,
    required this.methods,
    required this.openForm,
    super.key,
  });

  final CalendarDay day;
  final YearMonth month;
  final Map<String, PaymentMethod> methods;
  final OpenEntryForm openForm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.appColors;
    final members = ref.watch(membersProvider).value ?? const [];
    final canWrite = ref.watch(myRoleProvider)?.canWrite ?? false;
    // 홈·내역 탭이 오가지 않는 달이면 그달 가계부가 없는 것이라, 항목을 넣기 전에 만들지 묻는다.
    final months = ref.watch(ledgerMonthsProvider);
    final hasLedger = months == null || months.contains(month);
    // 지난 달 가계부를 만들 때는 고정 지출을 채우지 않아서 알리지도 않는다.
    final templateCount =
        fillsTemplatesOnAdd(
          month,
          thisMonth: ref.watch(thisLedgerMonthProvider),
        )
        ? ref.watch(templatesProvider).value?.length ?? 0
        : 0;
    final date = day.date;
    final holiday = ref
        .watch(holidaysOfYearProvider(date.year))
        .value
        ?.nameOf(date);
    final rows = <LedgerEntry>[...day.entries, ...day.scheduled];
    final unsent =
        ref.watch(monthLedgerOfProvider(month)).value?.unsentIds ?? const {};
    final counts = [
      if (day.entries.isNotEmpty) '항목 ${day.entries.length}건',
      if (day.scheduled.isNotEmpty) '예정 ${day.scheduled.length}건',
    ].join(' · ');
    final String? total;
    // 합산할 금액이 하나도 없으면 실제로 쓴 0원과 구분한다.
    final counted = day.entries.isEmpty ? day.scheduled : day.entries;
    if (counted.isNotEmpty && counted.every((e) => e.amount == null)) {
      total = '금액 미정';
    } else if (day.entries.isNotEmpty) {
      total = day.net > 0 ? '+${won(day.net)}' : won(day.net);
    } else if (day.scheduled.isNotEmpty) {
      final scheduled = day.scheduledTotal;
      total = '${scheduled > 0 ? '+' : ''}${won(scheduled)} 예정';
    } else {
      total = null;
    }
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: scheme.outlineVariant,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          calendarDayTitle(date),
                          key: const Key('calendar-day-title'),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (holiday != null || counts.isNotEmpty)
                        Wrap(
                          spacing: 6,
                          children: [
                            if (holiday != null)
                              Text(
                                holiday,
                                key: const Key('calendar-day-holiday'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.error,
                                ),
                              ),
                            if (counts.isNotEmpty)
                              Text(
                                counts,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (total != null)
                  Expanded(
                    child: Text(
                      total,
                      textAlign: TextAlign.end,
                      key: const Key('calendar-day-total'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: day.entries.isEmpty ? colors.textMuted : null,
                      ),
                    ),
                  ),
              ],
            ),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _EmptyDay(
                  onAdd: canWrite
                      ? () => unawaited(
                          _addOn(
                            context,
                            openForm,
                            month,
                            date,
                            addMonth: hasLedger
                                ? null
                                : () => ref
                                      .read(entriesNotifierProvider.notifier)
                                      .addMonth(month),
                            templateCount: templateCount,
                          ),
                        )
                      : null,
                ),
              )
            else
              for (final (index, entry) in rows.indexed) ...[
                if (index > 0) divider,
                EntryRow(
                  key: ValueKey('calendar-entry-${entry.id}'),
                  entry: entry,
                  month: month,
                  member: memberIn(members, entryMemberSlot(entry.memberId)),
                  methods: methods,
                  showKind: true,
                  unsent: unsent.contains(entry.id),
                  onTap: canWrite
                      ? () => editEntryWithUndo(context, openForm, entry, month)
                      : null,
                ),
              ],
            if (canWrite && day.scheduled.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  keepAll(_scheduledHint(day.scheduled)),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// 예정 항목을 눌러 할 수 있는 일. 고정 지출은 지급 완료, 고정 수입은 받음 완료로 바꾼다.
String _scheduledHint(List<LedgerEntry> scheduled) {
  final incomes = scheduled.whereType<FixedIncome>().length;
  final done = incomes == 0
      ? '지급 완료로'
      : incomes == scheduled.length
      ? '받음 완료로'
      : '지급 완료나 받음 완료로';
  return '예정 항목을 누르면 $done 바꿀 수 있어요.';
}

// 그날로 일상 지출을 연다. [addMonth]가 있으면(그달 가계부가 없음) 새로 만들지 먼저 묻고, 만든다고 하면 그달 가계부를
// 만든 뒤(고정 지출이 채워진다) 연다. 취소하거나 만들지 못하면(실패는 Notifier가 알린다) 열지 않는다.
Future<void> _addOn(
  BuildContext context,
  OpenEntryForm openForm,
  YearMonth month,
  DateTime date, {
  required Future<bool> Function()? addMonth,
  required int templateCount,
}) async {
  if (addMonth != null) {
    final add = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _AddMonthDialog(month: month, templateCount: templateCount),
    );
    if (add != true || !await addMonth() || !context.mounted) return;
  }
  await openForm(
    context,
    EntryFormArgs.add(kind: EntryKind.extra, month: month, date: date),
  );
}

/// 그달 가계부가 없을 때 새로 만들지 묻는다. 만든다고 하면 true. 고정 지출이 있으면 몇 개가 채워지는지 알린다.
class _AddMonthDialog extends StatelessWidget {
  const _AddMonthDialog({required this.month, required this.templateCount});

  final YearMonth month;
  final int templateCount;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('add-month-dialog'),
      title: Text(keepAll('${yearMonthLabel(month)}에는 가계부가 없어요')),
      content: Text(
        keepAll(
          templateCount > 0
              ? '추가하면 이 달 가계부가 생기고, 고정 지출 $templateCount개도 함께 들어가요.\n추가할까요?'
              : '추가하면 이 달 가계부가 생겨서 홈·내역 탭에서도 볼 수 있어요.\n추가할까요?',
        ),
      ),
      actions: [
        TextButton(
          key: const Key('add-month-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('취소'),
        ),
        TextButton(
          key: const Key('add-month-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('추가'),
        ),
      ],
    );
  }
}

/// 항목이 없는 날의 안내. 적을 수 있으면 안내 전체가 그날로 새 항목(일상 지출)을 여는 단추다.
class _EmptyDay extends StatelessWidget {
  const _EmptyDay({required this.onAdd});

  /// null이면 누를 수 없다(보기 전용).
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: onAdd != null,
      hint: onAdd == null ? null : '이 날로 항목 추가',
      child: InkWell(
        key: const Key('calendar-day-empty'),
        onTap: onAdd,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            spacing: 10,
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: scheme.primaryContainer,
                child: Icon(
                  Icons.edit_calendar_outlined,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              Text(
                keepAll('이 날 적은 항목이 없어요'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalendarLoading extends StatelessWidget {
  const _CalendarLoading();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      key: Key('calendar-loading'),
      padding: EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _CalendarFailed extends StatelessWidget {
  const _CalendarFailed();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        key: const Key('calendar-failed'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: Text(
            keepAll('이 달 항목을 불러오지 못했어요.\n잠시 후 다시 열어 주세요.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ),
      ),
    );
  }
}
