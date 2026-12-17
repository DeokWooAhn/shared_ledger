import 'name_problem.dart';

/// 결제수단 이름 길이 제한. `firestore.rules`의 validPaymentMethod와 같다.
const paymentMethodNameMaxLength = 20;

/// 결제수단 종류. 계산에서는 신용카드인지 아닌지만 구분한다.
///
/// 만든 뒤에는 바꿀 수 없다(규칙의 keepsKind). 신용카드인지에 따라 지난 달 계산이 달라진다.
/// 새로 만들 때는 [newPaymentKinds]에서만 고른다.
enum PaymentKind {
  /// 현금·계좌이체
  account,

  /// 자동이체. 예전 가계부의 기본 결제수단에만 남아 있다. 새로 만들 수 없고(2026-12-15), 계산은 [account]와 같다.
  autoTransfer,

  /// 신용카드. 이번 달 현금 유출에 넣지 않고, 다음 달 신용카드 지출로 빠져나간다.
  ///
  /// 체크카드는 바로 빠져나가므로 [account]로 적는다.
  card,
}

/// 새 결제수단에서 고를 수 있는 종류. 현금·계좌이체인지 신용카드인지만 나눈다(2026-12-15 사용자 결정).
const newPaymentKinds = [PaymentKind.account, PaymentKind.card];

/// 가계부에서 쓰는 결제수단. 신용카드는 카드마다 하나씩 만든다.
class PaymentMethod {
  const PaymentMethod({
    required this.id,
    required this.name,
    required this.kind,
    this.hidden = false,
  });

  final String id;
  final String name;
  final PaymentKind kind;

  /// 숨긴 결제수단. 새 항목·고정 지출에서 고를 수 없지만, 지난 항목과 합계에는 그대로 쓰인다.
  /// 쓴 적이 있는 결제수단은 지우면 그 신용카드로 쓴 돈이 현금 유출로 바뀌어서 지우지 않는다.
  /// 어디에도 쓰지 않은 것만 지울 수 있다([PaymentMethodDeleteProblem]). 앱은 2026-12-16부터 새로 숨기지 않고,
  /// 예전에 숨긴 것을 다시 보이게만 한다.
  final bool hidden;

  @override
  bool operator ==(Object other) =>
      other is PaymentMethod &&
      other.id == id &&
      other.name == name &&
      other.kind == kind &&
      other.hidden == hidden;

  @override
  int get hashCode => Object.hash(id, name, kind, hidden);
}

/// 결제수단을 지우지 않은 이유(`DeletePaymentMethodUseCase`).
///
/// 쓴 적이 있는 결제수단을 지우면 지난 항목이 없는 결제수단을 가리켜 지난 달 숫자가 바뀐다. 그래서 어디에도 쓰지 않았을 때만 지운다.
/// 쓴 적이 있는지는 보안 규칙이 볼 수 없어서 앱이 확인한다(2026-12-16).
enum PaymentMethodDeleteProblem {
  /// 반복 설정·할부나 그달 항목(휴지통에 든 것 포함)이 이 결제수단을 가리킨다. 지우지 않고 숨기기를 쓴다.
  inUse,

  /// 가계부의 항목 있는 달 목록(`Ledger.months`)을 아직 모으지 않아 어느 달을 봐야 할지 모른다.
  monthsUnknown,
}

/// 새로 고를 수 있는 결제수단. 숨긴 결제수단은 빼되, [keep]에 있는 id(고치는 항목이 처음부터 쓰던 것)는 남긴다.
List<PaymentMethod> choosablePaymentMethods(
  List<PaymentMethod> methods, {
  Set<String?> keep = const {},
}) => [
  for (final method in methods)
    if (!method.hidden || keep.contains(method.id)) method,
];

/// 결제수단 이름 [name]을 검사한다. 문제가 없으면 null.
///
/// [methods](숨긴 것 포함)에서 고치는 결제수단 [editing] 말고 다른 결제수단과 이름이 겹치면 안 된다.
NameProblem? paymentMethodNameProblemOf(
  String name,
  List<PaymentMethod> methods, {
  PaymentMethod? editing,
}) => nameProblemOf(
  name,
  maxLength: paymentMethodNameMaxLength,
  taken: [
    for (final other in methods)
      if (other.id != editing?.id) other.name,
  ],
);
