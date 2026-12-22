import '../model/activity.dart';
import '../model/expense_template.dart';
import '../model/installment.dart';
import '../model/ledger.dart';
import '../model/ledger_entries.dart';
import '../model/payment_method.dart';
import '../model/year_month.dart';
import '../format/won.dart';

// 변경 기록 한 줄(summary)을 만드는 함수. 저장소가 실제로 쓰는 값으로 만들어서 기록과 변경이 어긋나지 않는다.
// 누가·언제는 따로 저장하고 여기서는 무엇을 바꿨는지만 적는다. 예: `10월 일상 지출 '점심' 12,000원`
// 요약은 Firestore에만 저장하고 로그에는 남기지 않는다(금액·제목이 들어 있다).

/// 항목 변경 기록. [entry]는 쓴 뒤의 값(휴지통·되살리기·완전 삭제는 그 항목의 값)이다.
///
/// 고쳤으면 [before]와 견줘 바뀐 칸을 붙인다. 제목·금액이 바뀌면 앞뒤 값을, 다른 칸은 이름만 적는다.
/// 예: `10월 일상 지출 '점심' · 금액 12,000원 → 15,000원, 쓴 날`
/// 문서를 읽지 못했으면(모양이 잘못된 문서) [entry]가 null이고 달과 종류만 적는다.
ActivityDraft entryActivity(
  ActivityAction action, {
  required YearMonth month,
  required EntryKind kind,
  EntryDraft? entry,
  EntryDraft? before,
}) {
  final head = '${month.month}월 ${_entryKindLabel(kind)}';
  if (entry == null) return ActivityDraft(action, head);
  final changes = <String>[
    if (before != null) ...[
      if (before.title.trim() != entry.title.trim())
        "제목 ${_quoted(before.title)} → ${_quoted(entry.title)}",
      if (before.amount != entry.amount)
        _amountChange(before.amount, entry.amount),
      if (before.memberId != entry.memberId) '누가',
      if (before.categoryId != entry.categoryId) '분류',
      if (before.paymentMethodId != entry.paymentMethodId) '결제수단',
      if (before.cardId != entry.cardId) '신용카드',
      if (before.date != entry.date) _entryDateLabel(kind),
      if ((before.memo?.trim() ?? '') != (entry.memo?.trim() ?? '')) '메모',
    ],
  ];
  final titleChanged =
      before != null && before.title.trim() != entry.title.trim();
  final amountChanged = before != null && before.amount != entry.amount;
  final summary = [
    head,
    if (!titleChanged && entry.title.trim().isNotEmpty) _quoted(entry.title),
    if (!amountChanged) _amount(entry.amount),
  ].join(' ');
  return ActivityDraft(
    action,
    changes.isEmpty ? summary : '$summary · ${changes.join(', ')}',
  );
}

/// 반복 설정(고정 지출·고정 수입) 변경 기록. 예: `고정 지출 '월세' 500,000원`,
/// 고쳤으면 `고정 지출 '월세' · 금액 500,000원 → 550,000원, 예정일`
///
/// 지울 반복 설정 문서의 모양이 잘못돼 값을 읽지 못했으면 [template]이 null이고 [kind]의 종류 이름만 적는다.
ActivityDraft templateActivity(
  ActivityAction action,
  TemplateDraft? template, {
  TemplateDraft? before,
  EntryKind kind = EntryKind.planned,
}) {
  if (template == null) return ActivityDraft(action, _entryKindLabel(kind));
  final titleChanged =
      before != null && before.title.trim() != template.title.trim();
  final amountChanged = before != null && before.amount != template.amount;
  final changes = <String>[
    if (before != null) ...[
      if (titleChanged)
        "제목 ${_quoted(before.title)} → ${_quoted(template.title)}",
      if (amountChanged) _amountChange(before.amount, template.amount),
      if (before.memberId != template.memberId) '누가',
      if (before.categoryId != template.categoryId) '분류',
      if (before.paymentMethodId != template.paymentMethodId) '결제수단',
      // 매달 예정일은 쉬는 날 처리와 한 묶음이라 쉬는 날 처리만 바뀌어도 예정일이 바뀐 것이다(2026-12-15).
      // 매달 예정일이 없으면 쉬는 날 처리는 쓰이지 않는다.
      if (before.dueDay != template.dueDay ||
          (template.dueDay != null && before.dayOff != template.dayOff))
        '예정일',
    ],
  ];
  final summary = [
    _entryKindLabel(template.kind),
    if (!titleChanged) _quoted(template.title),
    if (!amountChanged) _amount(template.amount),
  ].join(' ');
  return ActivityDraft(
    action,
    changes.isEmpty ? summary : '$summary · ${changes.join(', ')}',
  );
}

/// 할부를 더하거나 그만하거나 되돌린 기록. 예: `할부 '냉장고' 1,200,000원 · 6개월`,
/// 수수료가 있으면 `할부 '냉장고' 1,200,000원 · 6개월, 수수료 30,000원`
///
/// 지울 할부 문서의 모양이 잘못돼 값을 읽지 못했으면 [draft]가 null이고 '할부'만 적는다.
ActivityDraft installmentActivity(
  ActivityAction action,
  InstallmentDraft? draft,
) {
  if (draft == null) return ActivityDraft(action, '할부');
  final detail = [
    '${draft.months}개월',
    if (draft.fee > 0) '수수료 ${won(draft.fee)}',
  ].join(', ');
  return ActivityDraft(
    action,
    '할부 ${_quoted(draft.title)} ${won(draft.amount)} · $detail',
  );
}

/// [uid]가 [ledger]에 변경 기록을 남길 수 있는지. 관리자·편집자만 된다.
///
/// `firestore.rules`의 변경 기록 create는 `canWriteIn`이라 보기 전용은 쓰지 못한다. 저장소는 설정 쓰기와 변경 기록을
/// **같은 트랜잭션**에 담으므로(`runSettingsWrite`), 보기 전용이 자기 이름표를 고칠 때 기록까지 남기려 하면
/// 트랜잭션이 통째로 막혀 이름·사진이 저장되지 않는다(2026-12-09). 그래서 그때는 기록 없이 쓴다.
/// 규칙을 넓히지 않으려는 선택이라, 보기 전용이 자기 이름표를 고친 것은 변경 기록에 남지 않는다.
bool canLogActivityIn(Ledger ledger, String uid) =>
    ledger.roleOf(uid)?.canWrite ?? false;

/// 가계부 이름을 바꾼 기록. 예: `가계부 이름 '우리 가계부' → '하늘바다 가계부'`
ActivityDraft ledgerRenameActivity({String? from, required String to}) =>
    ActivityDraft(ActivityAction.ledgerRename, '가계부 이름 ${_renamed(from, to)}');

/// 가계부에서 나간 기록. 관리자를 넘겼으면 그것도 적는다. 예: `가계부에서 나감 · 관리자 넘김`
///
/// 혼자 쓰던 관리자가 나가면 가계부가 지워지니 남기지 않는다(null).
ActivityDraft? ledgerLeaveActivity(LeaveOutcome outcome) => switch (outcome) {
  LeaveOutcome.memberLeaves => const ActivityDraft(
    ActivityAction.ledgerLeave,
    '가계부에서 나감',
  ),
  LeaveOutcome.handsOver => const ActivityDraft(
    ActivityAction.ledgerLeave,
    '가계부에서 나감 · 관리자 넘김',
  ),
  LeaveOutcome.closes => null,
};

/// 이름표 이름을 바꾼 기록. 이름표가 없던 옛 가계부면 [from]이 null이다. 예: `이름표 '상대' → '바다'`
ActivityDraft memberRenameActivity({String? from, required String to}) =>
    ActivityDraft(ActivityAction.memberRename, '이름표 ${_renamed(from, to)}');

/// 자기 이름표의 프로필 사진을 넣거나 바꾼 기록. 누가 바꿨는지는 기록의 작성자로 보이고,
/// 이름·파일 경로·사진 내용은 적지 않는다.
const memberPhotoSetActivity = ActivityDraft(
  ActivityAction.memberPhotoSet,
  '프로필 사진 변경',
);

/// 자기 이름표의 프로필 사진을 지운 기록.
const memberPhotoRemoveActivity = ActivityDraft(
  ActivityAction.memberPhotoRemove,
  '프로필 사진 삭제',
);

/// 분류를 더하거나 숨기거나 다시 보이게 한 기록. 예: `분류 '여행'`
ActivityDraft categoryActivity(ActivityAction action, String name) =>
    ActivityDraft(action, '분류 ${_quoted(name)}');

/// 분류를 고친 기록. 이름이 바뀌면 앞뒤 이름을, 저축 집계가 바뀌면 켬·끔을 적는다.
/// 예: `분류 '여행' → '휴가' · 저축 집계 켬`
ActivityDraft categoryUpdateActivity({
  String? fromName,
  bool? fromSaving,
  required String name,
  required bool countsAsSaving,
}) {
  final summary = '분류 ${_renamed(fromName, name)}';
  return ActivityDraft(
    ActivityAction.categoryUpdate,
    fromSaving == null || fromSaving == countsAsSaving
        ? summary
        : '$summary · 저축 집계 ${countsAsSaving ? '켬' : '끔'}',
  );
}

/// 결제수단을 더하거나 숨기거나 다시 보이게 하거나 지운 기록. 카드는 '카드'로 적는다. 예: `카드 '하늘카드'`
/// 무엇을 했는지는 기록의 동작([ActivityAction])으로 보인다(지우기는 '삭제').
ActivityDraft paymentMethodActivity(
  ActivityAction action,
  String name,
  PaymentKind? kind,
) => ActivityDraft(action, '${_methodLabel(kind)} ${_quoted(name)}');

/// 결제수단 이름을 바꾼 기록. 예: `카드 '하늘카드' → '하늘 체크카드'`
ActivityDraft paymentMethodRenameActivity({
  String? from,
  required String to,
  PaymentKind? kind,
}) => ActivityDraft(
  ActivityAction.paymentMethodRename,
  '${_methodLabel(kind)} ${_renamed(from, to)}',
);

/// 규칙이 받는 길이([activitySummaryMaxLength])로 자른다. 이모지가 반쪽이 되지 않게 글자 단위로 자른다.
String clampActivitySummary(String summary) {
  if (summary.length <= activitySummaryMaxLength) return summary;
  final buffer = StringBuffer();
  for (final rune in summary.runes) {
    final char = String.fromCharCode(rune);
    if (buffer.length + char.length > activitySummaryMaxLength - 1) break;
    buffer.write(char);
  }
  return '$buffer…';
}

String _entryKindLabel(EntryKind kind) => switch (kind) {
  EntryKind.income => '추가 수입',
  EntryKind.fixedIncome => '고정 수입',
  EntryKind.planned => '고정 지출',
  EntryKind.extra => '일상 지출',
  EntryKind.cardBill => '신용카드 대금',
};

String _entryDateLabel(EntryKind kind) => switch (kind) {
  EntryKind.income || EntryKind.fixedIncome => '받은 날',
  EntryKind.planned => '지급한 날',
  EntryKind.extra => '쓴 날',
  EntryKind.cardBill => '출금일',
};

String _methodLabel(PaymentKind? kind) =>
    kind == PaymentKind.card ? '신용카드' : '결제수단';

String _quoted(String text) => "'${text.trim()}'";

// 적지 않은 금액과 직접 적은 0원을 기록에서도 구분한다.
String _amount(int? amount) => amount == null ? '금액 미정' : won(amount);

// 예: '금액 12,000원 → 15,000원', '금액 미정 → 210,000원'
String _amountChange(int? from, int? to) =>
    '금액 ${from == null ? '미정' : won(from)} → ${to == null ? '미정' : won(to)}';

String _renamed(String? from, String to) =>
    from == null || from.trim() == to.trim()
    ? _quoted(to)
    : '${_quoted(from)} → ${_quoted(to)}';
