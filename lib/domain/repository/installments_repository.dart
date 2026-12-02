import '../model/installment.dart';
import '../model/year_month.dart';

/// 할부를 더하거나 그만하지 못한 이유.
enum InstallmentWriteFailure {
  /// 연결이 없거나 서버가 답하지 않는다. 할부는 여러 달 항목을 한꺼번에 바꿔서 온라인에서만 한다.
  offline,

  /// 그사이 상대가 할부를 그만했다.
  notFound,
}

class InstallmentWriteException implements Exception {
  const InstallmentWriteException(this.reason);

  final InstallmentWriteFailure reason;

  @override
  String toString() => 'InstallmentWriteException($reason)';
}

/// 신용카드 할부를 읽고, 더하거나 그만한다.
///
/// 할부 문서(`ledgers/{가계부}/installments/{id}`) 하나가 달마다 추가 지출
/// (`months/{달}/extras/{할부 id}_{회차}`)을 하나씩 만든다. 쓰기는 할부와 그달 항목들을 한 트랜잭션으로 바꾸고,
/// 변경 기록도 같은 트랜잭션으로 남긴다. 서버에 바로 닿아야 해서 연결이 없으면
/// [InstallmentWriteException]([InstallmentWriteFailure.offline])으로 실패한다.
abstract interface class InstallmentsRepository {
  /// 가계부의 할부 전부. 끝난 할부도 그대로 온다(지나간 회차를 다시 만들지는 않는다).
  Stream<List<Installment>> watchInstallments(String ledgerId);

  /// 할부를 더하고 id를 돌려준다. 할부 문서와 [months]의 회차 항목을 한꺼번에 만든다.
  ///
  /// [months]는 할부 기간 안이면서 가계부에 이미 있는 달이다(보통 1회차 달과 그 뒤의 달).
  /// [recordMonth]면 가계부의 항목 있는 달 목록에 [startMonth]를 같이 더한다. 작성자는 [uid]다.
  Future<String> add({
    required String ledgerId,
    required InstallmentDraft draft,
    required List<YearMonth> months,
    required String uid,
    bool recordMonth = false,
  });

  /// [month]에 아직 없는 [installments]의 회차 항목을 만들고 만든 개수를 돌려준다. 작성자는 [uid]다.
  ///
  /// 넘겨받은 목록은 기기 캐시일 수 있어서 같은 트랜잭션에서 할부 문서를 다시 읽는다.
  /// 그사이 그만한 할부는 건너뛰고, 이미 있는 문서(휴지통 포함)는 덮어쓰지 않는다.
  /// [recordMonth]면 가계부의 항목 있는 달 목록에 [month]를 같이 더한다.
  Future<int> fill({
    required String ledgerId,
    required YearMonth month,
    required List<Installment> installments,
    required String uid,
    bool recordMonth = false,
  });

  /// [id] 할부를 그만한다. 할부 문서를 지우고 [months]의 회차 항목을 휴지통에 넣는다.
  /// 이미 휴지통에 있거나 없는 달은 건너뛴다. 휴지통에 넣은 달을 돌려준다(되돌리기에 쓴다).
  ///
  /// [months]는 아직 지나지 않은 회차의 달이다. 앞의 달(이미 낸 회차)은 실제로 오간 돈이라 남긴다.
  Future<List<YearMonth>> stop({
    required String ledgerId,
    required String id,
    required List<YearMonth> months,
    required String uid,
  });

  /// 그만한 [installment]를 되살린다(되돌리기). 할부 문서를 같은 id로 다시 만들고 [months]의 휴지통 항목을 꺼낸다.
  /// 그사이 같은 id의 할부가 생겼거나 항목이 휴지통에 없으면 그것은 그대로 둔다.
  Future<void> resume({
    required String ledgerId,
    required Installment installment,
    required List<YearMonth> months,
    required String uid,
  });
}
