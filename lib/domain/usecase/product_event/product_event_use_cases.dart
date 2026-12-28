import '../../repository/product_events_repository.dart';
import 'log_screen_view_use_case.dart';

/// 사용 기록 UseCase 묶음. 화면 이동(router.dart)이 읽는다.
///
/// 로그인·가계부·항목처럼 결과가 있는 일은 그 일을 하는 UseCase가 성공한 뒤에 직접 남긴다.
class ProductEventUseCases {
  ProductEventUseCases(ProductEventsRepository events)
    : logScreenView = LogScreenViewUseCase(events);

  final LogScreenViewUseCase logScreenView;
}
