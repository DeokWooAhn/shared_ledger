import '../model/product_event.dart';

/// 앱을 어떻게 쓰는지([ProductEvent])를 모은다.
abstract interface class ProductEventsRepository {
  /// [event]를 남긴다. 기다리지 않고, 남기지 못해도 알리지 않는다. 이것 때문에 사용자가 하던 일이 실패하면 안 된다.
  void log(ProductEvent event);
}

/// 아무것도 남기지 않는다. 이벤트를 보지 않는 테스트와 Maestro 시작점이 쓴다.
class NoProductEventsRepository implements ProductEventsRepository {
  const NoProductEventsRepository();

  @override
  void log(ProductEvent event) {}
}
