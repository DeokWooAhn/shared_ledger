import '../../model/installment.dart';
import '../../repository/installments_repository.dart';

/// 가계부의 할부를 구독한다.
class WatchInstallmentsUseCase {
  const WatchInstallmentsUseCase(this._installments);

  final InstallmentsRepository _installments;

  Stream<List<Installment>> call(String ledgerId) =>
      _installments.watchInstallments(ledgerId);
}
