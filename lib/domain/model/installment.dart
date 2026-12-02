import 'ledger_entries.dart';
import 'year_month.dart';

/// 할부 개월 수의 가장 작은 값. 한 번에 내면 할부가 아니라 보통 추가 지출이다.
const installmentMinMonths = 2;

/// 할부 개월 수의 가장 큰 값. `firestore.rules`의 validInstallment와 같다.
const installmentMaxMonths = 36;

/// 신용카드 할부. 산 것 하나를 여러 달에 나눠 내는 약속이다.
///
/// 고정 지출의 반복 설정([ExpenseTemplate])과 달리 **끝나는 달이 정해져 있고**, 회차마다 금액이 다를 수 있다
/// (부분 무이자·유이자). 그래서 반복 설정을 쓰지 않고 따로 둔다.
///
/// 달마다 추가 지출 하나를 만든다(`months/{달}/extras/{할부 id}_{회차}`). 문서 id가 정해져 있어
/// 두 사람이 같은 달을 동시에 열어도 항목이 겹치지 않는다(고정 지출과 같은 장치).
/// 만들어진 항목은 보통 추가 지출이라 월 요약·통계는 따로 할부를 몰라도 된다.
class Installment {
  const Installment({
    required this.id,
    required this.title,
    required this.amount,
    required this.months,
    required this.startMonth,
    required this.paymentMethodId,
    required this.memberId,
    this.fee = 0,
    this.freeMonths = 0,
  });

  final String id;

  /// 산 것 이름. 그달 항목의 제목이 된다(회차를 뒤에 붙인다, [titleOfRound]).
  final String title;

  /// 할부 원금(원). 수수료는 [fee]에 따로 둔다.
  final int amount;

  /// 할부 개월 수([installmentMinMonths]~[installmentMaxMonths]).
  final int months;

  /// 1회차 항목이 들어가는 달. 산 달이다.
  final YearMonth startMonth;

  /// 신용카드 결제수단 문서 id.
  final String paymentMethodId;

  /// 누구 몫인지. 이름표 자리 이름(`owner`·`partner`).
  final String memberId;

  /// 수수료 총액(원). 0이면 무이자다.
  final int fee;

  /// 앞에서부터 수수료가 붙지 않는 회차 수. 0이면 모든 회차에 붙고(유이자),
  /// 1 이상이면 부분 무이자다. [months]보다 작아야 한다([fee]가 있을 때).
  final int freeMonths;

  /// 수수료를 나눠 받는 회차 수(유이자 회차).
  int get chargedMonths => months - freeMonths;

  /// 할부가 끝나는 달. 마지막 회차가 들어가는 달이다.
  YearMonth get lastMonth => monthOfRound(months);

  /// 총 내는 돈(원금 + 수수료).
  int get total => amount + fee;

  /// [round]회차(1부터)가 들어가는 달.
  YearMonth monthOfRound(int round) {
    final index = startMonth.year * 12 + startMonth.month - 1 + round - 1;
    return YearMonth(index ~/ 12, index % 12 + 1);
  }

  /// [month]가 몇 회차인지(1부터). 할부 기간 밖이면 null.
  int? roundOf(YearMonth month) =>
      installmentRoundOf(month, startMonth: startMonth, months: months);

  /// [round]회차 항목의 문서 id. 달과 상관없이 할부 하나에서 회차마다 하나다.
  String entryIdOfRound(int round) => '${id}_$round';

  /// [round]회차 항목의 제목. 예: `냉장고 (3/12)`.
  String titleOfRound(int round) => '$title ($round/$months)';

  /// [month]에 만들 추가 지출. 할부 기간 밖이면 null.
  EntryDraft? draftFor(YearMonth month) {
    final round = roundOf(month);
    if (round == null) return null;
    return EntryDraft(
      kind: EntryKind.extra,
      memberId: memberId,
      amount: roundAmounts[round - 1],
      title: titleOfRound(round),
      paymentMethodId: paymentMethodId,
    );
  }

  /// 회차별 금액(원). 1회차부터 차례로이고, 다 더하면 [total]과 정확히 같다.
  List<int> get roundAmounts => installmentRoundAmounts(
    amount: amount,
    months: months,
    fee: fee,
    freeMonths: freeMonths,
  );

  @override
  bool operator ==(Object other) =>
      other is Installment &&
      other.id == id &&
      other.title == title &&
      other.amount == amount &&
      other.months == months &&
      other.startMonth == startMonth &&
      other.paymentMethodId == paymentMethodId &&
      other.memberId == memberId &&
      other.fee == fee &&
      other.freeMonths == freeMonths;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    amount,
    months,
    startMonth,
    paymentMethodId,
    memberId,
    fee,
    freeMonths,
  );
}

/// 회차별 금액(원)을 1회차부터 차례로 돌려준다. 다 더하면 `amount + fee`와 정확히 같다.
///
/// - 원금은 [months]로 균등 분할하고, 나누어떨어지지 않는 원은 **1회차**에 몰아 준다.
/// - 수수료는 무이자가 아닌 회차([freeMonths] 다음 회차부터)에만 균등 분할하고,
///   남는 원은 **수수료가 처음 붙는 회차**에 몰아 준다.
/// - [freeMonths]가 [months] 이상이면 수수료를 붙일 회차가 없어 수수료를 버리지 않고 무이자로 본다.
///
/// 원 단위 정수로만 계산한다([double]을 쓰지 않는다).
List<int> installmentRoundAmounts({
  required int amount,
  required int months,
  int fee = 0,
  int freeMonths = 0,
}) {
  if (months < 1) return const [];
  final free = freeMonths.clamp(0, months);
  final charged = months - free;
  // 붙일 회차가 없으면 수수료는 없는 것으로 본다(검사에서 막지만 계산도 안전하게 둔다).
  final totalFee = charged == 0 ? 0 : fee;
  final principalEach = amount ~/ months;
  final principalRest = amount - principalEach * months;
  final feeEach = charged == 0 ? 0 : totalFee ~/ charged;
  final feeRest = totalFee - feeEach * charged;
  return [
    for (var round = 1; round <= months; round++)
      principalEach +
          (round == 1 ? principalRest : 0) +
          (round > free ? feeEach + (round == free + 1 ? feeRest : 0) : 0),
  ];
}

/// 금액이 같은 회차 묶음. [from]회차부터 [to]회차까지 매달 [amount]원이다.
typedef InstallmentRounds = ({int from, int to, int amount});

/// 회차별 금액 [amounts]를 금액이 같은 이웃 회차끼리 묶는다. 입력 화면이 '1~2회차 200,000원'처럼 보여 준다.
List<InstallmentRounds> installmentRoundRanges(List<int> amounts) {
  final ranges = <InstallmentRounds>[];
  for (var i = 0; i < amounts.length; i++) {
    if (ranges.isNotEmpty && ranges.last.amount == amounts[i]) {
      ranges[ranges.length - 1] = (
        from: ranges.last.from,
        to: i + 1,
        amount: amounts[i],
      );
    } else {
      ranges.add((from: i + 1, to: i + 1, amount: amounts[i]));
    }
  }
  return ranges;
}

/// 저장할 할부 값. 입력 화면이 만들고 저장소가 Firestore 문서로 바꾼다.
class InstallmentDraft {
  const InstallmentDraft({
    required this.title,
    required this.amount,
    required this.months,
    required this.startMonth,
    required this.paymentMethodId,
    required this.memberId,
    this.fee = 0,
    this.freeMonths = 0,
  });

  final String title;
  final int amount;
  final int months;
  final YearMonth startMonth;
  final String paymentMethodId;
  final String memberId;
  final int fee;
  final int freeMonths;

  @override
  bool operator ==(Object other) =>
      other is InstallmentDraft &&
      other.title == title &&
      other.amount == amount &&
      other.months == months &&
      other.startMonth == startMonth &&
      other.paymentMethodId == paymentMethodId &&
      other.memberId == memberId &&
      other.fee == fee &&
      other.freeMonths == freeMonths;

  @override
  int get hashCode => Object.hash(
    title,
    amount,
    months,
    startMonth,
    paymentMethodId,
    memberId,
    fee,
    freeMonths,
  );
}

/// 저장 전에 입력란 아래에 보여 줄 할부 문제.
enum InstallmentProblem {
  /// 할부 개월 수를 적지 않았거나 2~36개월이 아니다.
  monthsInvalid,

  /// 수수료가 음수다.
  feeNegative,

  /// 무이자 회차 수가 음수이거나 할부 개월 수 이상이다(수수료를 붙일 회차가 없다).
  freeMonthsInvalid,

  /// 할부는 신용카드 결제수단으로만 적는다.
  notCard,

  /// 내용 뒤에 회차 표시가 붙으면 항목 제목이 [entryTitleMaxLength]자를 넘는다.
  titleTooLongWithRound,
}

/// 할부 입력값을 검사한다. 문제가 없으면 빈 집합.
///
/// 결제수단이 신용카드인지는 화면이 [paidByCard]로 알려 준다. 수수료가 있으면
/// 무이자 회차 수는 개월 수보다 작아야 한다(모두 무이자면 수수료가 갈 곳이 없다).
Set<InstallmentProblem> installmentProblemsOf({
  required int? months,
  required int fee,
  required int freeMonths,
  required bool paidByCard,
  String title = '',
}) {
  final monthsOk =
      months != null &&
      months >= installmentMinMonths &&
      months <= installmentMaxMonths;
  return {
    if (!monthsOk) InstallmentProblem.monthsInvalid,
    if (fee < 0) InstallmentProblem.feeNegative,
    if (freeMonths < 0 || (fee > 0 && monthsOk && freeMonths >= months))
      InstallmentProblem.freeMonthsInvalid,
    if (!paidByCard) InstallmentProblem.notCard,
    if (monthsOk &&
        installmentRoundTitleLength(title, months) > entryTitleMaxLength)
      InstallmentProblem.titleTooLongWithRound,
  };
}

/// [title]에 회차 표시까지 붙였을 때 가장 긴 제목(마지막 회차)의 길이. 보안 규칙처럼 UTF-16 단위로 센다.
///
/// 그달 항목의 제목은 `냉장고 (3/6)`이라서, 제목만 [entryTitleMaxLength] 안이어도 회차가 붙으면 넘길 수 있다.
/// 넘기면 규칙이 그 회차 항목 쓰기를 거부하므로 저장 전에 막는다.
int installmentRoundTitleLength(String title, int months) =>
    '${title.trim()} ($months/$months)'.length;

/// 할부 입력값 검사 결과. 항목 칸의 문제와 할부 칸의 문제를 따로 담는다.
typedef InstallmentProblems = ({
  Set<EntryProblem> entry,
  Set<InstallmentProblem> installment,
});

/// 할부로 저장할 추가 지출 [draft]와 할부 칸을 함께 검사한다. 둘 다 비었으면 저장할 수 있다.
///
/// 항목 검사([entryProblemsOf])는 금액·제목·누가·결제수단을 본다. 할부 칸은 [installmentProblemsOf]가 본다.
InstallmentProblems installmentEntryProblemsOf(
  EntryDraft draft, {
  required int? months,
  required int fee,
  required int freeMonths,
  required bool paidByCard,
}) => (
  entry: entryProblemsOf(draft),
  installment: installmentProblemsOf(
    months: months,
    fee: fee,
    freeMonths: freeMonths,
    paidByCard: paidByCard,
    title: draft.title,
  ),
);

/// 추가 지출 [entry]와 할부 칸으로 만든 저장할 할부 값. 1회차가 [startMonth]에 들어간다.
InstallmentDraft installmentDraftFor(
  EntryDraft entry, {
  required YearMonth startMonth,
  required int months,
  int fee = 0,
  int freeMonths = 0,
}) => InstallmentDraft(
  title: entry.title.trim(),
  amount: entry.amount ?? 0,
  months: months,
  startMonth: startMonth,
  paymentMethodId: entry.paymentMethodId ?? '',
  memberId: entry.memberId,
  fee: fee,
  // 수수료가 없으면 무이자 회차 수는 뜻이 없다. 규칙은 freeMonths < months만 받으므로 0으로 맞춘다
  // (수수료 칸을 지우면 무이자 회차 칸이 숨어서 옛 값이 그대로 실려 올 수 있다).
  freeMonths: fee > 0 ? freeMonths : 0,
);

/// [startMonth]부터 [months]개월 할부일 때 [month]가 몇 회차인지(1부터). 할부 기간 밖이면 null.
int? installmentRoundOf(
  YearMonth month, {
  required YearMonth startMonth,
  required int months,
}) {
  final round =
      (month.year - startMonth.year) * 12 + month.month - startMonth.month + 1;
  return round >= 1 && round <= months ? round : null;
}

/// 할부가 [from]부터 남겨 둔 회차의 달. 오래된 달부터이고, 마지막 회차까지 빠짐없이 담는다.
///
/// 그만할 때 쓴다. 가계부의 달 목록에 없는 달에도 회차 항목이 있을 수 있어서(달 목록을 아직 모으지 않은
/// 옛 가계부, 그사이 상대가 더한 달) 목록에 기대지 않는다. 항목이 없는 달은 저장소가 건너뛴다.
List<YearMonth> installmentMonthsLeft({
  required YearMonth startMonth,
  required int months,
  required YearMonth from,
}) {
  final first = installmentRoundOf(
    from,
    startMonth: startMonth,
    months: months,
  );
  if (first == null) return const [];
  return [
    for (var round = first; round <= months; round++)
      _monthAtRound(startMonth, round),
  ];
}

YearMonth _monthAtRound(YearMonth startMonth, int round) {
  final index = startMonth.year * 12 + startMonth.month - 1 + round - 1;
  return YearMonth(index ~/ 12, index % 12 + 1);
}

/// 할부를 더할 때 회차 항목을 바로 만들 달. 오래된 달부터다.
///
/// [from]과, 가계부에 이미 있는 달([ledgerMonths]) 가운데 [from]보다 뒤이면서 할부 기간 안인 달이다.
/// 아직 만들지 않은 달은 그달을 열 때 채운다([installmentsMissingIn]).
List<YearMonth> installmentMonthsFrom({
  required YearMonth startMonth,
  required int months,
  required YearMonth from,
  Iterable<YearMonth>? ledgerMonths,
}) => [
  from,
  ...[
    for (final month in ledgerMonths ?? const <YearMonth>[])
      if (month.compareTo(from) > 0 &&
          installmentRoundOf(month, startMonth: startMonth, months: months) !=
              null)
        month,
  ]..sort(),
];

/// 할부 [installments] 가운데 [month]에 들어가야 하는데 아직 그 항목이 없는 것.
///
/// [existingIds]는 휴지통에 넣은 것까지 그달 추가 지출 문서 id다. 휴지통에 넣은 회차는 다시 만들지 않는다.
List<Installment> installmentsMissingIn(
  YearMonth month,
  List<Installment> installments,
  Set<String> existingIds,
) => [
  for (final installment in installments)
    if (installment.roundOf(month) case final round?)
      if (!existingIds.contains(installment.entryIdOfRound(round))) installment,
];
