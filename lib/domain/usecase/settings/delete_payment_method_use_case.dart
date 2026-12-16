import '../../model/payment_method.dart';
import '../../repository/entries_repository.dart';
import '../../repository/settings_repository.dart';

/// [ledgerId] 가계부의 [id] 결제수단을 어디에도 쓰지 않았으면 지운다. 온라인에서만 된다(2026-12-16).
///
/// 쓴 적은 서버에서 확인한다([EntriesRepository.paymentMethodInUse]). 볼 달은 화면이 받아 둔 가계부 값이 아니라
/// 저장소가 서버에서 다시 읽은 항목 있는 달 목록이다(상대가 새 달에 적은 항목을 내 구독이 아직 모를 수 있다).
/// 그 목록을 아직 모으지 않았으면 볼 달을 몰라 지우지 않고 [PaymentMethodDeleteProblem.monthsUnknown]을,
/// 반복 설정·할부나 그 달들의 항목(휴지통 포함)이 하나라도 쓰면 [PaymentMethodDeleteProblem.inUse]를 돌려준다.
/// 지웠으면 null이다.
///
/// 연결이 없으면 확인에서 [EntryWriteException]이, 지우기에서 [SettingsWriteException]이 그대로 나간다.
/// 가계부 문서가 없으면 확인에서 [EntryWriteFailure.notFound], 그사이 결제수단이 없어졌으면 [SettingsWriteFailure.notFound]다.
/// 확인과 지우기는 한 트랜잭션이 아니다. 그 사이 상대가 이 결제수단으로 적은 항목은 없는 결제수단을 가리키게 된다(드묾).
/// 달 목록이 생기기 전(2026-10-26) 가계부는 앱이 정한 범위만 훑어 목록을 채웠다(`PlanMonthsBackfillUseCase`). 그 범위 밖 달의
/// 옛 항목과, 목록을 모으는 도중 이미 훑은 달에 새로 적은 항목은 목록에 없어 확인에서 빠진다
/// (목록이 완전한지 표시하는 필드가 없어 가릴 수 없다).
class DeletePaymentMethodUseCase {
  const DeletePaymentMethodUseCase(this._settings, this._entries);

  final SettingsRepository _settings;
  final EntriesRepository _entries;

  Future<PaymentMethodDeleteProblem?> call({
    required String ledgerId,
    required String id,
    required String uid,
  }) async {
    final problem = await _entries.paymentMethodInUse(ledgerId, id);
    if (problem != null) return problem;
    await _settings.deletePaymentMethod(ledgerId: ledgerId, id: id, uid: uid);
    return null;
  }
}
