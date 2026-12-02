import '../../repository/installments_repository.dart';
import 'plan_installment_fill_use_case.dart';

/// [fill]의 할부로 그달 회차 항목(추가 지출)을 만들고 만든 개수를 돌려준다. 작성자는 [uid]다.
///
/// 이미 있는 것(휴지통 포함)은 저장소가 건너뛴다. 온라인에서만 되고, 연결이 없으면 [InstallmentWriteException]을 던진다.
class FillMonthInstallmentsUseCase {
  const FillMonthInstallmentsUseCase(this._installments);

  final InstallmentsRepository _installments;

  Future<int> call(InstallmentFill fill, {required String uid}) =>
      _installments.fill(
        ledgerId: fill.ledgerId,
        month: fill.month,
        installments: fill.installments,
        uid: uid,
        recordMonth: fill.recordMonth,
      );
}
