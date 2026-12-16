import '../../domain/model/ledger_entries.dart';
import '../../domain/model/ledger_period.dart';
import '../../domain/model/month_ledger.dart';
import '../../domain/model/year_month.dart';
import '../../domain/format/won.dart';

/// 달력 한 칸(하루)에 모인 항목. 목록은 읽기 전용으로 감싸서, 받은 쪽이 고쳐 달력 데이터를 바꿀 수 없다.
class CalendarDay {
  CalendarDay({
    required this.date,
    List<LedgerEntry> entries = const [],
    List<LedgerEntry> scheduled = const [],
  }) : entries = List.unmodifiable(entries),
       scheduled = List.unmodifiable(scheduled);

  final DateTime date;

  /// 그날 받은·지급한·쓴·출금한 항목. 추가 수입, 고정 수입, 고정 지출, 추가 지출, 카드 지출 순이고 같은 종류는 제목 순이다.
  final List<LedgerEntry> entries;

  /// 그날이 예정일인 받기 전 고정 수입과 지급 전 고정 지출. 고정 수입이 먼저이고 같은 종류는 제목 순이다.
  final List<LedgerEntry> scheduled;

  /// 들어온 돈(추가 수입·고정 수입) 합계.
  int get income => _sum(entries.where(_isIncome));

  /// 나간 돈(고정 지출·추가 지출·카드 지출) 합계. 금액 미정은 0원으로 친다.
  int get spending => _sum(entries.where((e) => !_isIncome(e)));

  /// 그날 합계. 들어온 돈에서 나간 돈을 뺀다.
  int get net => income - spending;

  /// 예정 금액 합계. 들어올 고정 수입에서 나갈 고정 지출을 뺀다. 금액 미정은 0원으로 친다.
  int get scheduledTotal =>
      _sum(scheduled.where(_isIncome)) -
      _sum(scheduled.where((e) => !_isIncome(e)));

  bool get isEmpty => entries.isEmpty && scheduled.isEmpty;
}

/// 한 달 달력. 날짜가 있는 항목은 그 날짜에, 받기 전 고정 수입과 지급 전 고정 지출은 예정일에 놓는다.
///
/// 칸은 그달 가계부의 기간([period])이다. 달력대로면 그달 1일~말일이고, 월급날 기준이면 전달 25일~그달 24일처럼
/// 두 달에 걸친다(2026-12-15). 칸은 날짜로 찾는다.
///
/// 날짜가 없는 항목(받은 날 없는 추가 수입, 쓴 날 없는 추가 지출, 출금일 없는 카드 지출, 예정일도 없는 고정 지출·고정 수입)과
/// 기간 밖의 날짜로 저장된 항목은 달력에 놓지 않고 [undatedCount]로만 센다.
class CalendarMonth {
  CalendarMonth._(this.month, this.period, this._days, this.undatedCount);

  /// [period]를 주지 않으면 [month]의 1일~말일이다.
  factory CalendarMonth.of(
    MonthLedger ledger,
    YearMonth month, {
    LedgerPeriod? period,
  }) {
    final range =
        period ??
        (
          first: DateTime(month.year, month.month),
          last: DateTime(month.year, month.month + 1, 0),
        );
    final entries = <DateTime, List<LedgerEntry>>{};
    final scheduled = <DateTime, List<LedgerEntry>>{};
    var undated = 0;
    DateTime? dayIn(DateTime? date) {
      if (date == null) return null;
      final day = DateTime(date.year, date.month, date.day);
      return day.isBefore(range.first) || day.isAfter(range.last) ? null : day;
    }

    for (final LedgerEntry entry in [
      ...ledger.incomes,
      ...ledger.fixedIncomes,
      ...ledger.plannedExpenses,
      ...ledger.extraExpenses,
      ...ledger.cardBills,
    ]) {
      if (dayIn(entry.date) case final day?) {
        (entries[day] ??= []).add(entry);
        continue;
      }
      final dueOn = switch (entry) {
        PlannedExpense(isPaid: false, :final dueOn) ||
        FixedIncome(isReceived: false, :final dueOn) => dueOn,
        _ => null,
      };
      if (dayIn(dueOn) case final day?) {
        (scheduled[day] ??= []).add(entry);
        continue;
      }
      undated++;
    }

    final days = <DateTime, CalendarDay>{
      for (final day in {...entries.keys, ...scheduled.keys})
        day: CalendarDay(
          date: day,
          entries: (entries[day] ?? [])..sort(_byKindThenTitle),
          scheduled: (scheduled[day] ?? [])..sort(_byKindThenTitle),
        ),
    };
    return CalendarMonth._(month, range, days, undated);
  }

  final YearMonth month;

  /// 달력에 보이는 기간. 두 날 모두 든다.
  final LedgerPeriod period;
  final Map<DateTime, CalendarDay> _days;

  /// 달력에 놓지 못한 항목 수.
  final int undatedCount;

  /// 기간의 날 수. 달력대로면 그달의 날 수(28~31)다.
  int get length => dates.length;

  /// 기간의 날짜. 오래된 날부터다.
  List<DateTime> get dates => List.unmodifiable([
    for (
      var date = period.first;
      !date.isAfter(period.last);
      date = DateTime(date.year, date.month, date.day + 1)
    )
      date,
  ]);

  /// [date]가 기간 안인지. 시각은 보지 않는다.
  bool contains(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return !day.isBefore(period.first) && !day.isAfter(period.last);
  }

  /// [date]의 칸. 시각은 보지 않는다. 항목이 없는 날이면 빈 칸이다.
  CalendarDay dayOn(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return _days[day] ?? CalendarDay(date: day);
  }

  /// 그달 [day]일의 칸([dayOn]). 항목이 없는 날이면 빈 칸이다.
  CalendarDay dayOf(int day) => dayOn(DateTime(month.year, month.month, day));
}

/// 달력 칸에 들어가는 짧은 금액. 부호를 붙이고, 1만 원 이상은 만 원 단위로 소수 한 자리까지 쓴다.
/// 예: `+270만`, `-25.8만`, `-9,800`
String calendarAmount(int amount) {
  final sign = amount > 0
      ? '+'
      : amount < 0
      ? '-'
      : '';
  final abs = amount.abs();
  if (abs < 10000) return '$sign${wonDigits(abs)}';
  // 천 원 단위에서 반올림한 '만 원의 십분의 일' 수.
  final tenths = (abs + 500) ~/ 1000;
  final (whole, fraction) = (tenths ~/ 10, tenths % 10);
  return '$sign${wonDigits(whole)}${fraction == 0 ? '' : '.$fraction'}만';
}

int _sum(Iterable<LedgerEntry> entries) =>
    entries.fold(0, (sum, e) => sum + (e.amount ?? 0));

bool _isIncome(LedgerEntry entry) => entry is Income || entry is FixedIncome;

int _byKindThenTitle(LedgerEntry a, LedgerEntry b) {
  final byKind = a.kind.index.compareTo(b.kind.index);
  return byKind != 0 ? byKind : _titleOf(a).compareTo(_titleOf(b));
}

// 카드 지출은 제목이 없어 카드 id로 줄 세운다(화면에는 카드 이름이 보인다).
String _titleOf(LedgerEntry entry) => switch (entry) {
  Income(:final title) ||
  FixedIncome(:final title) ||
  PlannedExpense(:final title) ||
  ExtraExpense(:final title) => title,
  CardBill(:final cardId) => cardId,
};
