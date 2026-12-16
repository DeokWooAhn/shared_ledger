/// 한 해의 공휴일(대체·임시공휴일, 선거일 포함). 달력이 날짜를 빨간색으로 칠하고 이름을 알리는 데 쓴다.
///
/// 공공데이터포털 '한국천문연구원_특일 정보'를 Cloud Functions(`functions/src/index.ts`의 syncHolidays)가
/// 매일 받아 `holidays/{연도}`에 둔 것이다. 아직 받지 못한 해는 비어 있고, 그때는 일요일만 빨갛다.
class Holidays {
  /// [days]는 `2026-10-03` 같은 날짜에서 공휴일 이름으로 가는 표다.
  const Holidays([this.days = const {}]);

  /// 여러 해의 공휴일을 하나로 합친다. 가계부의 기간이나 예정일이 해를 넘을 때(월급날 기준의 1월 가계부) 두 해를 같이 본다.
  factory Holidays.merge(Iterable<Holidays> years) =>
      Holidays({for (final year in years) ...year.days});

  final Map<String, String> days;

  bool get isEmpty => days.isEmpty;

  /// [date]가 공휴일이면 그 이름, 아니면 null. 시각은 보지 않는다.
  String? nameOf(DateTime date) => days[holidayKey(date)];

  /// [date]가 빨간 날(일요일이거나 공휴일)인지. 토요일은 빨간 날이 아니다. 시각은 보지 않는다.
  bool isRedDay(DateTime date) =>
      date.weekday == DateTime.sunday || nameOf(date) != null;

  /// [date]가 쉬는 날(토요일이거나 빨간 날, [isRedDay])인지. 시각은 보지 않는다.
  ///
  /// 월급날 기준 가계부의 기간 시작과 고정 지출·고정 수입의 예정일을 옮길 때 쓴다(2026-12-15). 화면에 빨갛게 칠하는 날은
  /// [isRedDay]이고 토요일은 칠하지 않는다. 그 해 공휴일을 아직 받지 못했으면 토요일·일요일만 쉬는 날이다.
  bool isDayOff(DateTime date) =>
      date.weekday == DateTime.saturday || isRedDay(date);

  @override
  bool operator ==(Object other) =>
      other is Holidays &&
      other.days.length == days.length &&
      days.entries.every((entry) => other.days[entry.key] == entry.value);

  @override
  int get hashCode => Object.hashAllUnordered(
    days.entries.map((entry) => Object.hash(entry.key, entry.value)),
  );
}

/// 공휴일 표의 날짜 키. 예: '2026-10-03'
String holidayKey(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}
