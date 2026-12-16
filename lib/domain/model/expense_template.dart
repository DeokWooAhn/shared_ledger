import 'entry_edit.dart';
import 'holidays.dart';
import 'ledger.dart';
import 'ledger_entries.dart';
import 'ledger_period.dart';
import 'month_ledger.dart';
import 'year_month.dart';

/// 예정일 '말일'. 31일로 적고 '말일'로 보여준다. 31일이 없는 달에도 그달 마지막 날이 된다.
const lastDueDay = 31;

/// 예정일이 쉬는 날(토요일·일요일·공휴일, [Holidays.isDayOff])이면 어떻게 할지. 반복 설정마다 고른다(2026-12-15).
///
/// 옮긴 예정일은 늘 그 달 가계부의 기간 안이다([dueDateIn]). Firestore 반복 설정의 `dueDayOff`다.
enum DueDayOffShift {
  /// 그 전 영업일로 앞당긴다. 기본값이고 Firestore에 쓰지 않는다(값이 없는 옛 반복 설정도 이것이다).
  before,

  /// 다음 영업일로 미룬다(Firestore `'after'`).
  after,

  /// 쉬는 날이어도 그대로 둔다(Firestore `'none'`).
  none,
}

/// 고정 지출·고정 수입의 반복 설정(템플릿). 매달 나가거나 들어오는 돈이고, 이것으로 달마다 그 항목이 만들어진다.
///
/// 내역 탭에서 고정 지출·고정 수입을 더하면 함께 생기고, 그만하면 지워진다. 따로 보여 주는 화면은 없다.
/// Firestore 문서 id가 그달 항목의 문서 id가 된다(`months/{yyyy-MM}/planned|fixedIncomes/{템플릿 id}`).
class ExpenseTemplate {
  const ExpenseTemplate({
    required this.id,
    required this.title,
    required this.memberId,
    required this.dueDay,
    this.kind = EntryKind.planned,
    this.categoryId,
    this.paymentMethodId,
    this.amount,
    this.dayOff = DueDayOffShift.before,
  });

  final String id;

  /// 만드는 항목의 종류. 고정 지출([EntryKind.planned])이나 고정 수입([EntryKind.fixedIncome])이다.
  final EntryKind kind;
  final String title;

  /// 매달 금액(원). 고정 지출은 달마다 다르면(관리비) null이고 합계에서 0원으로 친다. 고정 수입은 꼭 있다.
  final int? amount;

  /// 고정 지출만 쓴다. 고정 수입은 null이다.
  final String? categoryId;
  final String? paymentMethodId;

  /// 누구 몫인지. 이름표 자리 이름(`owner`·`partner`).
  final String memberId;

  /// 매달 예정일(1~31). [lastDueDay]는 말일이다.
  final int dueDay;

  /// 예정일이 쉬는 날이면 어떻게 할지. 매달 예정일([dueDay])과 한 묶음이다.
  final DueDayOffShift dayOff;

  bool get dueOnLastDay => dueDay == lastDueDay;

  /// [month] 가계부에서의 예정일([dueDateIn]). 한 달의 시작일 [startDay]로 정한 기간 안의 날이고,
  /// 쉬는 날이면 [dayOff]대로 옮긴다.
  DateTime dueOn(
    YearMonth month, {
    required Holidays holidays,
    int startDay = ledgerCalendarStartDay,
  }) => dueDateIn(
    month,
    dueDay,
    holidays: holidays,
    startDay: startDay,
    dayOff: dayOff,
  );

  /// [month]에 만들 항목. 지급 전(받기 전)으로 만들고 예정일을 옮긴다. 예정일은 [holidays]와 한 달의 시작일 [startDay]를
  /// 보고 정한다([dueDateIn]).
  EntryDraft draftFor(
    YearMonth month, {
    required Holidays holidays,
    int startDay = ledgerCalendarStartDay,
  }) => EntryDraft(
    kind: kind,
    memberId: memberId,
    amount: amount,
    title: title,
    categoryId: categoryId,
    paymentMethodId: paymentMethodId,
    dueOn: dueOn(month, holidays: holidays, startDay: startDay),
  );

  @override
  bool operator ==(Object other) =>
      other is ExpenseTemplate &&
      other.id == id &&
      other.kind == kind &&
      other.title == title &&
      other.amount == amount &&
      other.categoryId == categoryId &&
      other.paymentMethodId == paymentMethodId &&
      other.memberId == memberId &&
      other.dueDay == dueDay &&
      other.dayOff == dayOff;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    title,
    amount,
    categoryId,
    paymentMethodId,
    memberId,
    dueDay,
    dayOff,
  );
}

/// 저장할 반복 설정 값. 입력 화면이 만들고 저장소가 Firestore 문서로 바꾼다.
///
/// 꼭 필요한 칸이 채워졌는지는 입력 화면이 저장 전에 확인한다.
class TemplateDraft {
  const TemplateDraft({
    required this.memberId,
    this.kind = EntryKind.planned,
    this.title = '',
    this.amount,
    this.categoryId,
    this.paymentMethodId,
    this.dueDay,
    this.dayOff = DueDayOffShift.before,
  });

  /// 이미 있는 반복 설정의 값. 고치기 화면의 처음 값이고, 지운 것을 되돌릴 때도 쓴다.
  factory TemplateDraft.of(ExpenseTemplate template) => TemplateDraft(
    kind: template.kind,
    memberId: template.memberId,
    title: template.title,
    amount: template.amount,
    categoryId: template.categoryId,
    paymentMethodId: template.paymentMethodId,
    dueDay: template.dueDay,
    dayOff: template.dayOff,
  );

  /// 고정 지출([EntryKind.planned])이나 고정 수입([EntryKind.fixedIncome]).
  final EntryKind kind;
  final String memberId;
  final String title;

  /// 비어 있으면 금액 미정(고정 지출만).
  final int? amount;
  final String? categoryId;
  final String? paymentMethodId;

  /// 1~31. [lastDueDay]는 말일.
  final int? dueDay;

  /// 예정일이 쉬는 날이면 어떻게 할지. 매달 예정일([dueDay])과 한 묶음이다.
  final DueDayOffShift dayOff;

  @override
  bool operator ==(Object other) =>
      other is TemplateDraft &&
      other.kind == kind &&
      other.memberId == memberId &&
      other.title == title &&
      other.amount == amount &&
      other.categoryId == categoryId &&
      other.paymentMethodId == paymentMethodId &&
      other.dueDay == dueDay &&
      other.dayOff == dayOff;

  @override
  int get hashCode => Object.hash(
    kind,
    memberId,
    title,
    amount,
    categoryId,
    paymentMethodId,
    dueDay,
    dayOff,
  );
}

/// [month]의 고정 지출·고정 수입 항목을 반복 설정으로 자동으로 채우는지. 이번 달과 다음 달만 채운다.
///
/// 지난 달은 이미 지나간 기록이라 반복 설정으로 덮지 않고, 먼 미래 달은 미리 만들지 않는다.
bool fillsFromTemplates(YearMonth month, {required YearMonth thisMonth}) =>
    month == thisMonth || month == thisMonth.next;

/// 달력에서 [month] 가계부를 새로 만들 때 반복 설정으로 채우는지. 이번 달과 앞으로의 달만 채우고, 지난 달은 달만 만든다.
bool fillsTemplatesOnAdd(YearMonth month, {required YearMonth thisMonth}) =>
    month.compareTo(thisMonth) >= 0;

/// 반복 설정 [templates] 가운데 [ledger]의 달에 아직 그 항목이 없는 것.
///
/// 문서 id가 템플릿 id라서, 휴지통에 넣은 것을 포함해 그 종류에 그 id의 문서가 있으면 다시 만들지 않는다.
List<ExpenseTemplate> templatesMissingIn(
  MonthLedger ledger,
  List<ExpenseTemplate> templates,
) => [
  for (final template in templates)
    if (!ledger.fixedIdsOf(template.kind).contains(template.id)) template,
];

/// 매달 [dueDay]일이 [month] 가계부에서 며칠인지(2026-12-15). 한 달의 시작일 [startDay]로 정한 기간([ledgerPeriodOf]) 안의 날이다.
///
/// - 달력대로(1)면 [month]의 [dueDay]일이다. 월급날부터면 [dueDay]가 시작일 이상이면 기간의 앞쪽 달((M-1)월),
///   작으면 M월의 그날이다. 그 달에 없는 날(2월 30일)이면 그 달 말일이다.
/// - 기간 마지막 날은 다음 달 기간 첫날이 쉬는 날을 피해 앞당겨진 만큼 짧아질 수 있다. 그날을 넘으면 마지막 날로 들인다.
/// - 그날이 쉬는 날(토요일·일요일·[holidays]의 공휴일, [Holidays.isDayOff])이면 [dayOff]대로 옮긴다. 그 전 영업일로 옮기다
///   기간 첫날에 닿으면 첫날에, 다음 영업일로 옮기다 기간 마지막 날에 닿으면 마지막 날에 멈춘다. 달력대로면 1일·말일에서 멈춘다
///   (1월 1일이 공휴일이어도 지난해 12월로 넘어가지 않는다). 월급날 기준의 기간 첫날은 이미 앞당긴 영업일이라,
///   [dueDay]가 시작일과 같은 월급은 그 전 영업일로 옮기면 기간 첫날과 같다.
///
/// [holidays]에 그 해 공휴일이 없으면 토요일·일요일만 피한다. 필요한 해는 [dueDateYears]다.
DateTime dueDateIn(
  YearMonth month,
  int dueDay, {
  required Holidays holidays,
  int startDay = ledgerCalendarStartDay,
  DueDayOffShift dayOff = DueDayOffShift.before,
}) {
  final (:first, :last) = ledgerPeriodOf(month, startDay, holidays: holidays);
  final inMonth = isCalendarStartDay(startDay) || dueDay < startDay
      ? month
      : month.previous;
  final lastOfMonth = DateTime(inMonth.year, inMonth.month + 1, 0).day;
  var date = DateTime(
    inMonth.year,
    inMonth.month,
    dueDay < lastOfMonth ? dueDay : lastOfMonth,
  );
  if (date.isAfter(last)) date = last;
  if (date.isBefore(first)) date = first;
  switch (dayOff) {
    case DueDayOffShift.before:
      while (holidays.isDayOff(date) && date.isAfter(first)) {
        date = DateTime(date.year, date.month, date.day - 1);
      }
    case DueDayOffShift.after:
      while (holidays.isDayOff(date) && date.isBefore(last)) {
        date = DateTime(date.year, date.month, date.day + 1);
      }
    case DueDayOffShift.none:
      break;
  }
  return date;
}

/// [months] 가계부의 예정일([dueDateIn])을 정하는 데 필요한 공휴일의 해. 오래된 해부터다.
///
/// 달력대로면 그 달들의 해에, 1월이 있으면 그 전해를 더한다(예정일은 1월 1일에서 멈춰 전해의 공휴일은 쓰지 않지만
/// 읽는 해를 그대로 둔다). 월급날부터면 기간이 전달에서 시작해서 [ledgerPeriodYears]다.
List<int> dueDateYears(
  Iterable<YearMonth> months, {
  int startDay = ledgerCalendarStartDay,
}) {
  if (!isCalendarStartDay(startDay)) return ledgerPeriodYears(months, startDay);
  return List.unmodifiable(
    [
      ...{
        for (final month in months) ...[
          if (month.month == 1) month.year - 1,
          month.year,
        ],
      },
    ]..sort(),
  );
}

/// [month]에 넣을 고정 지출·고정 수입 항목. [entry]에 매달 [dueDay]일의 그달 예정일([dueDateIn])을 붙인다.
/// 예정일은 한 달의 시작일 [startDay]와 쉬는 날 처리 [dayOff]로 정한다.
EntryDraft fixedEntryIn(
  EntryDraft entry,
  YearMonth month,
  int dueDay, {
  required Holidays holidays,
  int startDay = ledgerCalendarStartDay,
  DueDayOffShift dayOff = DueDayOffShift.before,
}) => fixedEntryDueOn(
  entry,
  dueDateIn(
    month,
    dueDay,
    holidays: holidays,
    startDay: startDay,
    dayOff: dayOff,
  ),
);

/// 고정 지출·고정 수입 항목 [entry]의 예정일을 [dueOn]으로 바꾼 값.
EntryDraft fixedEntryDueOn(EntryDraft entry, DateTime? dueOn) => EntryDraft(
  kind: entry.kind,
  memberId: entry.memberId,
  amount: entry.amount,
  title: entry.title,
  categoryId: entry.categoryId,
  paymentMethodId: entry.paymentMethodId,
  date: entry.date,
  dueOn: dueOn,
  memo: entry.memo,
);

/// 고정 지출·고정 수입 고치기가 매달 예정일에서 상대와 겹쳐 저장하지 않았다. [EntryEditConflict]에 두 사람의 매달 예정일과
/// 쉬는 날 처리를 더한다. 매달 예정일과 쉬는 날 처리는 한 묶음이라 둘 중 하나만 달라도 겹친다(2026-12-15).
///
/// 옮긴 그달 예정일은 같을 수 있어서(매달 25일·24일이 모두 일요일을 피해 10월 24일) 화면은 예정일 칸에 그달 날짜 대신
/// 이 매달 예정일을 보여 준다. 상대가 매달 예정일을 바꾸지 않은 겹침은 이것이 아니라 [EntryEditConflict]다.
class FixedEntryEditConflict extends EntryEditConflict {
  const FixedEntryEditConflict({
    required super.fields,
    required super.theirs,
    required super.mine,
    required this.theirsDueDay,
    required this.mineDueDay,
    this.theirsDayOff = DueDayOffShift.before,
    this.mineDayOff = DueDayOffShift.before,
  });

  /// 그사이 상대가 반복 설정에 저장한 매달 예정일(1~31). [lastDueDay]는 말일이다.
  final int theirsDueDay;

  /// 내가 새로 고른 매달 예정일(1~31). [lastDueDay]는 말일이다.
  final int mineDueDay;

  /// 그사이 상대가 반복 설정에 저장한 쉬는 날 처리.
  final DueDayOffShift theirsDayOff;

  /// 내가 새로 고른 쉬는 날 처리.
  final DueDayOffShift mineDayOff;
}

// 매달 예정일과 쉬는 날 처리 묶음. 매달 예정일이 없으면(고르지 않음, 모름) null이고, 쉬는 날 처리가 없으면 기본값이다.
(int, DueDayOffShift)? _dueRule(int? day, DueDayOffShift? dayOff) =>
    day == null ? null : (day, dayOff ?? DueDayOffShift.before);

/// 고정 지출·고정 수입의 그달 항목을 고치기 화면을 열 때의 값 [base], 저장하려는 값 [mine], 지금 서버의 값 [theirs]로
/// 합친다. [mergeEntryEdit]와 같고, 예정일 칸만 다르다. 겹친 칸이 있으면 [conflict]에 담고(그때 [merged]는 쓰지 않는다),
/// 반복 설정에 넣을 매달 예정일을 [dueDay]로 돌려준다(겹침에서 상대 값을 골랐거나 고르지 않았으면 null, [templateAfterEdit]).
///
/// **매달 예정일은 쉬는 날 처리와 한 묶음이다**(2026-12-15). [dueDay]·[startDueDay]·[currentDueDay]는 각각
/// [dayOff]·[startDayOff]·[currentDayOff]와 짝이고, 쉬는 날 처리가 없으면 기본값([DueDayOffShift.before])으로 본다.
/// 아래에서 '매달 예정일이 같다·다르다'는 이 묶음이 같다·다르다는 뜻이다. 돌려주는 [dueDay]가 null이 아니면 [dayOff]도
/// 같이 반복 설정에 넣는다.
///
/// 예정일 칸은 매달 예정일을 새로 골랐을 때([dueDay], 지금 반복 설정과 같은 날을 다시 고른 것은 고르지 않은 것)만 내가 바꾼
/// 칸이다. 그때 다음 둘 중 하나면 겹침([EntryField.dueOn])으로 묻는다.
///
/// - 상대가 그달 예정일을 내 것과 다른 날로 바꿨다. 25일(일요일이라 24일)을 매달 24일로 바꾸면 그달 예정일은 그대로 24일이지만
///   내가 바꾼 칸으로 본다. 그러지 않으면 상대 값이 남고 내가 고른 매달 예정일이 안내 없이 사라진다.
/// - 상대가 매달 예정일을 바꿨고(화면을 열 때의 [startDueDay]와 서버의 지금 [currentDueDay]가 다르다) 내가 고른 날과 다르다.
///   앞당긴 그달 예정일이 같아도 겹친다(27일에서 나는 25일, 상대는 24일로 바꾸면 10월에는 둘 다 24일, 2026-12-14).
///   이때 [conflict]는 두 매달 예정일을 담은 [FixedEntryEditConflict]다.
///
/// 두 사람이 같은 매달 예정일을 골랐으면(서버의 [currentDueDay]가 내가 고른 날과 같다) 그달 예정일이 달라도 겹치지 않고
/// 그달 예정일은 내 값이다. 상대가 빨간 날을 앞당기기 전 버전이라 25일(일요일)을 그대로 저장했어도 내 24일로 둔다.
/// [currentDueDay]를 모르면(서버 문서를 읽지 못했다) 그달 예정일로만 견준다.
({EntryDraft merged, int? dueDay, EntryEditConflict? conflict})
mergeFixedEntryEdit({
  required EntryDraft base,
  required EntryDraft mine,
  required EntryDraft theirs,
  required int? dueDay,
  required int? startDueDay,
  required int? currentDueDay,
  DueDayOffShift? dayOff,
  DueDayOffShift? startDayOff,
  DueDayOffShift? currentDayOff,
  EditConflictChoice? choice,
}) {
  final (:merged, :conflicts) = mergeEntryEdit(
    base: base,
    mine: mine,
    theirs: theirs,
    choice: choice,
  );
  final myRule = _dueRule(dueDay, dayOff);
  final startRule = _dueRule(startDueDay, startDayOff);
  final currentRule = _dueRule(currentDueDay, currentDayOff);
  EntryEditConflict? conflictOf(
    Set<EntryField> fields, {
    (int, DueDayOffShift)? theirsRule,
  }) => switch ((fields.isEmpty, theirsRule, myRule)) {
    (true, _, _) => null,
    (false, (final theirDay, final theirOff)?, (final myDay, final myOff)?) =>
      FixedEntryEditConflict(
        fields: fields,
        theirs: theirs,
        mine: mine,
        theirsDueDay: theirDay,
        mineDueDay: myDay,
        theirsDayOff: theirOff,
        mineDayOff: myOff,
      ),
    (false, _, _) => EntryEditConflict(
      fields: fields,
      theirs: theirs,
      mine: mine,
    ),
  };
  // 매달 예정일을 고르지 않았으면 예정일 칸도 다른 칸과 같다(그달 예정일을 화면을 열 때 값으로 넘긴다).
  if (myRule == null) {
    return (merged: merged, dueDay: null, conflict: conflictOf(conflicts));
  }
  // 두 사람이 같은 매달 예정일을 골랐다. 그달 예정일만 다르게 계산됐어도 겹침이 아니고 내 값으로 둔다.
  if (currentRule == myRule) {
    return (
      merged: fixedEntryDueOn(merged, mine.dueOn),
      dueDay: dueDay,
      conflict: conflictOf({...conflicts}..remove(EntryField.dueOn)),
    );
  }
  // 상대가 매달 예정일을 내가 고른 것과 다른 날로 바꿨다.
  final theirsRule =
      currentRule != null && currentRule != startRule && currentRule != myRule
      ? currentRule
      : null;
  final contested =
      theirsRule != null ||
      (theirs.dueOn != base.dueOn && theirs.dueOn != mine.dueOn);
  // 겹치지 않으면 mergeEntryEdit가 이미 그달 예정일을 내 값으로 합쳤다(상대가 안 바꿨거나 같은 날이다).
  if (!contested) {
    return (merged: merged, dueDay: dueDay, conflict: conflictOf(conflicts));
  }
  if (choice == null) {
    return (
      merged: fixedEntryDueOn(merged, mine.dueOn),
      dueDay: dueDay,
      conflict: conflictOf({
        ...conflicts,
        EntryField.dueOn,
      }, theirsRule: theirsRule),
    );
  }
  final keepsMine = choice == EditConflictChoice.mine;
  return (
    merged: fixedEntryDueOn(merged, keepsMine ? mine.dueOn : theirs.dueOn),
    dueDay: keepsMine ? dueDay : null,
    conflict: conflictOf(conflicts),
  );
}

/// 고정 지출·고정 수입을 고친 뒤의 반복 설정. 지금 반복 설정 [current]에 이번 고치기에서 내가 바꾼 칸만 얹는다.
///
/// - 제목·분류·결제수단·누가는 고치기 화면을 열 때의 그달 항목 [base]와 다르게 바꿨고([mine]), 합친 그달 항목
///   [merged]에도 내 값이 남은 칸만 바꾼다. 지난달을 고쳐도 그 뒤에 바뀐 반복 설정이 그달의 옛 값으로 돌아가지 않는다.
/// - 매달 예정일은 새로 골랐고([dueDay]) 그달 예정일도 내 값으로 합쳐졌을 때만 바꾼다. 겹침에서 상대 값을 고르면
///   반복 설정도 그대로 둔다. [dueDay]는 [mergeFixedEntryEdit]가 돌려준 값이다(상대 값을 고르면 null).
///   쉬는 날 처리 [dayOff]는 매달 예정일과 한 묶음이라 같이 바뀐다(없으면 기본값).
/// - 금액은 [amountForLater]('다음 달부터도 이 금액으로')일 때만 합친 그달 금액으로 바꾼다.
///
/// 그사이 상대가 다른 달에서 같은 칸을 바꿨어도 묻지 않고 내 값이다(겹침은 그달 항목에서만 묻는다).
TemplateDraft templateAfterEdit(
  TemplateDraft current, {
  required EntryDraft base,
  required EntryDraft mine,
  required EntryDraft merged,
  required int? dueDay,
  required bool amountForLater,
  DueDayOffShift? dayOff,
}) {
  T follow<T>(T now, T Function(EntryDraft draft) of) {
    final my = of(mine);
    return my != of(base) && of(merged) == my ? my : now;
  }

  final picksDue = dueDay != null && merged.dueOn == mine.dueOn;

  return TemplateDraft(
    kind: current.kind,
    memberId: follow(current.memberId, (d) => d.memberId),
    title: follow(current.title, (d) => d.title.trim()),
    amount: amountForLater ? merged.amount : current.amount,
    categoryId: follow(current.categoryId, (d) => d.categoryId),
    paymentMethodId: follow(current.paymentMethodId, (d) => d.paymentMethodId),
    dueDay: picksDue ? dueDay : current.dueDay,
    dayOff: picksDue ? dayOff ?? DueDayOffShift.before : current.dayOff,
  );
}

/// 고정 지출·고정 수입 입력값을 검사한다. 항목 검사([entryProblemsOf])에 매달 예정일(1일~말일, 보안 규칙과 같다)을 더한다.
Set<EntryProblem> fixedEntryProblemsOf(
  EntryDraft draft, {
  required int? dueDay,
}) => {
  ...entryProblemsOf(draft),
  if (dueDay == null || dueDay < 1 || dueDay > lastDueDay)
    EntryProblem.dueDayMissing,
};

/// 고정 지출·고정 수입 항목 [entry]와 매달 예정일 [dueDay], 쉬는 날 처리 [dayOff]로 만든 반복 설정 값. 금액은 [amount]다.
///
/// 그달 금액만 바꾸는 고치기에서는 [amount]에 반복 설정의 원래 금액을 넘긴다. 고정 수입에는 분류·결제수단이 없다.
TemplateDraft templateDraftOf(
  EntryDraft entry, {
  required int dueDay,
  required int? amount,
  DueDayOffShift dayOff = DueDayOffShift.before,
}) => TemplateDraft(
  kind: entry.kind,
  memberId: entry.memberId,
  title: entry.title.trim(),
  amount: amount,
  categoryId: entry.categoryId,
  paymentMethodId: entry.paymentMethodId,
  dueDay: dueDay,
  dayOff: dayOff,
);

/// 반복 설정으로 만든 항목 [entry]가 끝났는지. 고정 지출은 지급 완료, 고정 수입은 받음 완료다.
/// 끝난 항목은 실제로 오간 돈이라 반복 설정을 고치거나 그만해도 건드리지 않는다. 다른 종류는 false.
bool fixedEntrySettled(LedgerEntry entry) => switch (entry) {
  PlannedExpense(:final isPaid) => isPaid,
  FixedIncome(:final isReceived) => isReceived,
  Income() || ExtraExpense() || CardBill() => false,
};

/// [months] 가운데 [month]보다 뒤의 달. 오래된 것부터다. 고정 지출·고정 수입을 더하거나 고치거나 그만할 때 이미 만들어진 뒤 달도 같이 맞춘다.
List<YearMonth> monthsAfter(Iterable<YearMonth>? months, YearMonth month) =>
    [...?months?.where((m) => m.compareTo(month) > 0)]..sort();
