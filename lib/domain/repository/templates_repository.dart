import '../model/entry_edit.dart';
import '../model/expense_template.dart';
import '../model/holidays.dart';
import '../model/ledger.dart';
import '../model/ledger_entries.dart';
import '../model/year_month.dart';

/// 고정 지출·고정 수입을 더하거나 고치거나 그만하지 못한 이유.
enum TemplateWriteFailure {
  /// 연결이 없거나 서버가 답하지 않는다. 반복 설정은 두 사람의 목록이 엇갈리지 않게 온라인에서만 바꾼다.
  offline,

  /// 그사이 상대가 그만했거나 그달 항목을 휴지통에 넣었다.
  notFound,
}

class TemplateWriteException implements Exception {
  const TemplateWriteException(this.reason);

  final TemplateWriteFailure reason;

  @override
  String toString() => 'TemplateWriteException($reason)';
}

/// 고정 지출·고정 수입의 반복 설정(템플릿)을 읽고, 고정 지출·고정 수입을 더하거나 고치거나 그만한다.
///
/// 반복 설정과 그달 항목(`months/{달}/planned|fixedIncomes/{같은 id}`, 반복 설정의 종류로 정한다)이 함께 움직인다. 쓰기는 둘을 한 트랜잭션으로 바꾸고,
/// 변경 기록도 같은 트랜잭션으로 남긴다. 서버에 바로 닿아야 해서 연결이 없으면
/// [TemplateWriteException]([TemplateWriteFailure.offline])으로 실패한다.
/// 뒤 달([laterMonths])은 이미 만들어진 달 가운데 고른 달보다 뒤의 달이다. 그 앞의 달은 건드리지 않는다.
abstract interface class TemplatesRepository {
  /// 가계부의 반복 설정 전부. 순서는 화면이 정한다.
  Stream<List<ExpenseTemplate>> watchTemplates(String ledgerId);

  /// 고정 지출·고정 수입을 더하고 id를 돌려준다. 반복 설정 [draft]와 [month]의 항목 [entry]를 같은 id로 만들고,
  /// [laterMonths]에도 반복 설정으로 그달 항목(지급 전·받기 전)을 만든다. 작성자는 [uid]다.
  /// [recordMonth]면 가계부의 항목 있는 달 목록에 [month]를 같이 더한다.
  /// 뒤 달의 예정일은 [holidays]와 가계부의 한 달의 시작일 [startDay]로 정한 기간 안에서 정한다(쉬는 날이면
  /// 반복 설정의 쉬는 날 처리대로 옮긴다, [dueDateIn]).
  Future<String> add({
    required String ledgerId,
    required YearMonth month,
    required TemplateDraft draft,
    required EntryDraft entry,
    required List<YearMonth> laterMonths,
    required Holidays holidays,
    required String uid,
    bool recordMonth = false,
    int startDay = ledgerCalendarStartDay,
  });

  /// [id] 고정 지출·고정 수입을 고친다. [month]의 항목은 [entry]로 고치고, 반복 설정에는 이번에 내가 바꾼 칸만 얹는다.
  /// 반복 설정이나 [month]의 항목이 그사이 없어졌으면 notFound로 실패한다.
  ///
  /// [base]는 고치기 화면을 열 때의 그달 항목 값이다. 그달 항목은 서버의 지금 값과 칸마다 견주어([mergeFixedEntryEdit])
  /// 내가 바꾼 칸만 쓴다. [dueDay]를 골랐으면 그달 예정일이 화면을 열 때와 같아도 예정일 칸을 내가 바꾼 것으로 보고,
  /// 그사이 상대가 매달 예정일을 화면을 열 때의 [startDueDay](없으면 [template]의 것)에서 내 것과 다른 날로 바꿨으면 그달
  /// 예정일이 같아도 겹친다. 같은 칸을 둘이 다르게 바꿨으면 [choice]대로 고르고, 없으면 쓰지 않고 [EntryEditConflict]를 던진다
  /// (매달 예정일 겹침이면 [FixedEntryEditConflict]).
  /// 반복 설정은 서버의 지금 값에 [templateAfterEdit]로 내가 바꾼 칸(합친 결과에 남은 것)만 얹는다. [dueDay]는 새로 고른
  /// 매달 예정일이고 고르지 않았으면 null이다. [amountForLater]면 금액도 합친 그달 금액으로 바꾼다.
  /// 서버의 반복 설정 모양이 잘못돼 읽지 못하면 화면이 알던 반복 설정 [template]에 얹는다.
  /// [laterMonths]의 지급 전·받기 전 항목은 반복 설정에서 바뀐 칸만 맞춘다(뒤 달에서 따로 바뀐 다른 칸은 덮지 않는다).
  /// 매달 예정일이 바뀌었으면 뒤 달의 예정일은 [holidays]와 가계부의 한 달의 시작일 [startDay]로 다시 정하고([dueDateIn]),
  /// 안 바뀌었으면 그대로 둔다.
  ///
  /// 매달 예정일은 쉬는 날 처리와 한 묶음이다(2026-12-15). [dayOff]·[startDayOff]는 [dueDay]·[startDueDay]와 짝이고
  /// ([mergeFixedEntryEdit]), 쉬는 날 처리만 바꾸려면 [dueDay]에 지금 매달 예정일을 같이 넘긴다.
  Future<void> update({
    required String ledgerId,
    required String id,
    required YearMonth month,
    required TemplateDraft template,
    required EntryDraft base,
    required EntryDraft entry,
    required List<YearMonth> laterMonths,
    required Holidays holidays,
    required String uid,
    int? dueDay,
    int? startDueDay,
    DueDayOffShift? dayOff,
    DueDayOffShift? startDayOff,
    bool amountForLater = false,
    EditConflictChoice? choice,
    int startDay = ledgerCalendarStartDay,
  });

  /// [id] 고정 지출·고정 수입을 그만한다. 반복 설정을 지우고 [month]와 [laterMonths]의 지급 전·받기 전 항목을
  /// 휴지통에 넣는다. 지급했거나 받은 항목과 지난 기록(앞의 달)은 남는다. 휴지통에 넣은 달을 돌려준다(되돌리기에 쓴다).
  Future<List<YearMonth>> stop({
    required String ledgerId,
    required String id,
    required YearMonth month,
    required List<YearMonth> laterMonths,
    required String uid,
  });

  /// 그만한 [template]를 되살린다(되돌리기). 반복 설정을 같은 id로 다시 만들고 [months]의 휴지통 항목을 꺼낸다.
  /// 그사이 같은 id의 반복 설정이 생겼거나 항목이 휴지통에 없으면 그것은 그대로 둔다.
  Future<void> resume({
    required String ledgerId,
    required ExpenseTemplate template,
    required List<YearMonth> months,
    required String uid,
  });
}
