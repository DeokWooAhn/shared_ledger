import 'member.dart';

// 한 달 가계부를 이루는 다섯 가지 항목. 금액 단위는 원이다.

/// 항목 종류. Firestore 컬렉션(`incomes`·`fixedIncomes`·`planned`·`extras`·`cardBills`)과 하나씩 맞는다.
enum EntryKind {
  /// 추가 수입(그때그때 들어온 돈). 고정 수입이 생기기 전(2026-10-29)의 수입도 모두 여기다.
  income,

  /// 고정 수입(월급처럼 매달 들어오는 돈). 반복 설정에서 매달 만들어진다.
  fixedIncome,

  /// 고정 지출
  planned,

  /// 추가 지출
  extra,

  /// 신용카드 지출
  cardBill;

  /// 반복 설정으로 매달 만들어지는 종류(고정 수입·고정 지출)인지.
  bool get isFixed => this == fixedIncome || this == planned;
}

/// 항목 제목 길이 제한. `firestore.rules`의 validEntry와 같고, 규칙처럼 UTF-16 단위([String.length])로 센다.
const entryTitleMaxLength = 40;

/// 항목 메모 길이 제한. `firestore.rules`의 validEntry와 같다.
const entryMemoMaxLength = 200;

/// 다섯 가지 항목의 공통 모양. 목록과 입력 화면이 종류와 상관없이 다룰 때 쓴다.
sealed class LedgerEntry {
  const LedgerEntry();

  String get id;

  EntryKind get kind;

  /// 누구 몫인지. 이름표 자리 이름(`owner`·`partner`)이다.
  String get memberId;

  /// 금액(원). 금액 미정인 고정 지출만 null이다.
  int? get amount;

  /// 받은 날·지급한 날·쓴 날·출금일.
  DateTime? get date;

  String? get memo;
}

/// 추가 수입 (실제 입금 기준). 적으면 바로 현금 유입에 들어간다.
class Income extends LedgerEntry {
  const Income({
    required this.id,
    required this.memberId,
    required this.title,
    required this.amount,
    this.receivedOn,
    this.memo,
  });

  @override
  final String id;
  @override
  final String memberId;
  final String title;
  @override
  final int amount;
  final DateTime? receivedOn;
  @override
  final String? memo;

  @override
  EntryKind get kind => EntryKind.income;

  @override
  DateTime? get date => receivedOn;
}

/// 고정 수입. 반복 설정(템플릿)에서 매달 만들어진다.
///
/// 고정 지출의 지급 완료처럼, 받음 완료([receivedOn]가 있음)일 때만 현금 유입에 들어간다(2026-10-29 결정).
class FixedIncome extends LedgerEntry {
  const FixedIncome({
    required this.id,
    required this.memberId,
    required this.title,
    required this.amount,
    this.receivedOn,
    this.dueOn,
    this.memo,
    this.autoSettled = false,
  });

  @override
  final String id;
  @override
  final String memberId;
  final String title;
  @override
  final int amount;

  /// 실제로 받은 날. 이 값이 있어야 현금 유입에 들어간다.
  final DateTime? receivedOn;

  /// 반복 설정에서 옮긴 그달 예정일. 계산에는 쓰지 않는다.
  final DateTime? dueOn;
  @override
  final String? memo;

  /// 예정일이 되어 저절로 받음 완료한 적이 있는지(2026-12-11). 한 번 자동 완료한 항목은 사람이 완료를 꺼도 다시 켜지 않는다.
  final bool autoSettled;

  bool get isReceived => receivedOn != null;

  @override
  EntryKind get kind => EntryKind.fixedIncome;

  @override
  DateTime? get date => receivedOn;
}

/// 고정 지출. 반복 설정(템플릿)에서 매달 만들어진다.
class PlannedExpense extends LedgerEntry {
  const PlannedExpense({
    required this.id,
    required this.categoryId,
    required this.memberId,
    required this.title,
    required this.paymentMethodId,
    this.amount,
    this.paidOn,
    this.dueOn,
    this.memo,
    this.autoSettled = false,
  });

  @override
  final String id;
  final String categoryId;
  @override
  final String memberId;
  final String title;
  final String paymentMethodId;

  /// 아직 금액을 모르면(예: 관리비) null이고, 합계에서는 0원으로 친다.
  @override
  final int? amount;

  /// 실제로 빠져나간 날. 카드가 아닌 지출은 이 값이 있어야 현금 유출에 들어간다.
  final DateTime? paidOn;

  /// 반복 설정에서 옮긴 그달 예정일. 반복 설정 없이 직접 더한 옛 고정 지출은 null이다. 계산에는 쓰지 않는다.
  final DateTime? dueOn;
  @override
  final String? memo;

  /// 예정일이 되어 저절로 지급 완료한 적이 있는지(2026-12-11). 한 번 자동 완료한 항목은 사람이 완료를 꺼도 다시 켜지 않는다.
  final bool autoSettled;

  bool get isPaid => paidOn != null;

  @override
  EntryKind get kind => EntryKind.planned;

  @override
  DateTime? get date => paidOn;
}

/// 추가 지출 (예산 밖 지출). 이미 쓴 돈이라 지급 여부를 따로 따지지 않는다.
class ExtraExpense extends LedgerEntry {
  const ExtraExpense({
    required this.id,
    required this.memberId,
    required this.title,
    required this.paymentMethodId,
    required this.amount,
    this.spentOn,
    this.memo,
  });

  @override
  final String id;
  @override
  final String memberId;
  final String title;
  final String paymentMethodId;
  @override
  final int amount;
  final DateTime? spentOn;
  @override
  final String? memo;

  @override
  EntryKind get kind => EntryKind.extra;

  @override
  DateTime? get date => spentOn;
}

/// 신용카드 지출 (이번 달 실제로 출금된 카드값 = 저번 달 신용카드 사용분).
class CardBill extends LedgerEntry {
  const CardBill({
    required this.id,
    required this.memberId,
    required this.cardId,
    required this.amount,
    this.paidOn,
    this.memo,
  });

  @override
  final String id;
  @override
  final String memberId;

  /// 신용카드 종류의 [PaymentMethod] id.
  final String cardId;
  @override
  final int amount;
  final DateTime? paidOn;
  @override
  final String? memo;

  @override
  EntryKind get kind => EntryKind.cardBill;

  @override
  DateTime? get date => paidOn;
}

/// 저장할 항목 값. 입력 화면이 만들고 저장소가 Firestore 문서로 바꾼다.
///
/// 종류마다 쓰는 칸이 다르다(docs/firestore.md의 항목 표). 그 종류가 쓰지 않는 칸은 저장하지 않는다.
/// 꼭 필요한 칸이 채워졌는지는 저장 전에 [entryProblemsOf]로 확인한다(입력 화면과 `SaveEntryUseCase`).
class EntryDraft {
  const EntryDraft({
    required this.kind,
    required this.memberId,
    this.amount,
    this.title = '',
    this.categoryId,
    this.paymentMethodId,
    this.cardId,
    this.date,
    this.dueOn,
    this.memo,
  });

  /// 이미 있는 항목의 값. 고치기 화면의 처음 값이다.
  factory EntryDraft.of(LedgerEntry entry) => switch (entry) {
    Income() => EntryDraft(
      kind: EntryKind.income,
      memberId: entry.memberId,
      amount: entry.amount,
      title: entry.title,
      date: entry.receivedOn,
      memo: entry.memo,
    ),
    FixedIncome() => EntryDraft(
      kind: EntryKind.fixedIncome,
      memberId: entry.memberId,
      amount: entry.amount,
      title: entry.title,
      date: entry.receivedOn,
      dueOn: entry.dueOn,
      memo: entry.memo,
    ),
    PlannedExpense() => EntryDraft(
      kind: EntryKind.planned,
      memberId: entry.memberId,
      amount: entry.amount,
      title: entry.title,
      categoryId: entry.categoryId,
      paymentMethodId: entry.paymentMethodId,
      date: entry.paidOn,
      dueOn: entry.dueOn,
      memo: entry.memo,
    ),
    ExtraExpense() => EntryDraft(
      kind: EntryKind.extra,
      memberId: entry.memberId,
      amount: entry.amount,
      title: entry.title,
      paymentMethodId: entry.paymentMethodId,
      date: entry.spentOn,
      memo: entry.memo,
    ),
    CardBill() => EntryDraft(
      kind: EntryKind.cardBill,
      memberId: entry.memberId,
      amount: entry.amount,
      cardId: entry.cardId,
      date: entry.paidOn,
      memo: entry.memo,
    ),
  };

  final EntryKind kind;

  /// 누구 몫인지. 이름표 자리 이름(`owner`·`partner`).
  final String memberId;

  /// 금액(원). 고정 지출만 비워 둘 수 있다(금액 미정).
  final int? amount;

  /// 신용카드 지출은 쓰지 않는다.
  final String title;

  /// 고정 지출만 쓴다.
  final String? categoryId;

  /// 고정 지출과 추가 지출만 쓴다.
  final String? paymentMethodId;

  /// 신용카드 지출만 쓴다.
  final String? cardId;

  /// 받은 날·지급한 날·쓴 날·출금일. 고정 지출은 이 값이 있어야 지급 완료, 고정 수입은 받음 완료다.
  final DateTime? date;

  /// 고정 지출·고정 수입만 쓴다. 반복 설정에서 옮긴 그달 예정일이다.
  final DateTime? dueOn;

  /// 비었으면 null.
  final String? memo;

  @override
  bool operator ==(Object other) =>
      other is EntryDraft &&
      other.kind == kind &&
      other.memberId == memberId &&
      other.amount == amount &&
      other.title == title &&
      other.categoryId == categoryId &&
      other.paymentMethodId == paymentMethodId &&
      other.cardId == cardId &&
      other.date == date &&
      other.dueOn == dueOn &&
      other.memo == memo;

  @override
  int get hashCode => Object.hash(
    kind,
    memberId,
    amount,
    title,
    categoryId,
    paymentMethodId,
    cardId,
    date,
    dueOn,
    memo,
  );
}

/// 저장 전에 입력란 아래에 보여 줄 문제.
enum EntryProblem {
  /// 누구 몫인지가 이름표 자리(`owner`·`partner`)가 아니다(보안 규칙과 같다).
  memberInvalid,
  amountMissing,

  /// 금액은 0원부터다(보안 규칙과 같다).
  amountNegative,
  titleMissing,
  titleTooLong,
  categoryMissing,
  paymentMethodMissing,
  cardMissing,
  memoTooLong,

  /// 고정 지출·고정 수입의 매달 예정일을 고르지 않았다([fixedEntryProblemsOf]).
  dueDayMissing,
}

/// 저장할 값을 검사한다. 문제가 없으면 빈 집합.
///
/// 금액은 고정 지출만 비울 수 있고(금액 미정), 적으면 0원부터다. 제목은 카드 지출 말고 꼭 적는다.
/// 길이는 보안 규칙처럼 UTF-16 단위로 센다(`entryTitleMaxLength`).
/// 누가는 이름표 자리(`owner`·`partner`)여야 하고, 분류·결제수단·카드는 빈 id면 고르지 않은 것으로 본다.
/// 입력 화면은 고르기 칸이라 대개 막히지만, UseCase를 다른 곳에서 불러도 보안 규칙이 늦게 거부하지 않게 여기서 막는다.
Set<EntryProblem> entryProblemsOf(EntryDraft draft) {
  final kind = draft.kind;
  final title = draft.title.trim();
  bool missing(String? id) => id == null || id.trim().isEmpty;
  return {
    if (!MemberSlot.values.any((slot) => slot.name == draft.memberId))
      EntryProblem.memberInvalid,
    if (draft.amount == null && kind != EntryKind.planned)
      EntryProblem.amountMissing,
    if ((draft.amount ?? 0) < 0) EntryProblem.amountNegative,
    if (kind != EntryKind.cardBill && title.isEmpty) EntryProblem.titleMissing,
    if (kind != EntryKind.cardBill && title.length > entryTitleMaxLength)
      EntryProblem.titleTooLong,
    if (kind == EntryKind.planned && missing(draft.categoryId))
      EntryProblem.categoryMissing,
    if ((kind == EntryKind.planned || kind == EntryKind.extra) &&
        missing(draft.paymentMethodId))
      EntryProblem.paymentMethodMissing,
    if (kind == EntryKind.cardBill && missing(draft.cardId))
      EntryProblem.cardMissing,
    if ((draft.memo?.trim().length ?? 0) > entryMemoMaxLength)
      EntryProblem.memoTooLong,
  };
}
