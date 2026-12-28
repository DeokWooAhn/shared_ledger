import '../../model/product_event.dart';
import '../../repository/product_events_repository.dart';

/// 화면 [screen](경로의 틀)을 열었다고 남긴다.
class LogScreenViewUseCase {
  const LogScreenViewUseCase(this._events);

  final ProductEventsRepository _events;

  void call(String screen) => _events.log(ScreenViewed(screen));
}
