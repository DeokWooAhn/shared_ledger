import '../../repository/installments_repository.dart';
import '../../repository/product_events_repository.dart';
import 'add_installment_use_case.dart';
import 'fill_month_installments_use_case.dart';
import 'plan_installment_fill_use_case.dart';
import 'resume_installment_use_case.dart';
import 'stop_installment_use_case.dart';
import 'watch_installments_use_case.dart';

/// 신용카드 할부 UseCase 묶음. 할부 공급자, 항목 입력 화면, 홈 틀(그달 채우기), 내역 탭(되돌리기)이 읽는다.
class InstallmentUseCases {
  InstallmentUseCases(
    InstallmentsRepository installments, {
    required DateTime Function() now,
    ProductEventsRepository events = const NoProductEventsRepository(),
  }) : watchInstallments = WatchInstallmentsUseCase(installments),
       addInstallment = AddInstallmentUseCase(installments, events),
       stopInstallment = StopInstallmentUseCase(installments),
       resumeInstallment = ResumeInstallmentUseCase(installments),
       fillMonthInstallments = FillMonthInstallmentsUseCase(installments),
       planInstallmentFill = PlanInstallmentFillUseCase(now);

  final WatchInstallmentsUseCase watchInstallments;
  final AddInstallmentUseCase addInstallment;
  final StopInstallmentUseCase stopInstallment;
  final ResumeInstallmentUseCase resumeInstallment;
  final FillMonthInstallmentsUseCase fillMonthInstallments;
  final PlanInstallmentFillUseCase planInstallmentFill;
}
