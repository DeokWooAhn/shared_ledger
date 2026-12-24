import '../../repository/push_repository.dart';

/// 이 기기의 지금 알림 권한을 읽는다. 권한 창을 띄우지 않는다.
class LoadPushPermissionUseCase {
  const LoadPushPermissionUseCase(this._push);

  final PushRepository _push;

  Future<PushPermission> call() => _push.permission();
}
