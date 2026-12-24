import '../../repository/push_repository.dart';
import 'enable_push_use_case.dart';
import 'load_push_permission_use_case.dart';
import 'register_granted_device_use_case.dart';

/// 푸시 알림 UseCase 묶음. 초대 시트, 초대 코드 입장, 알림 화면, 홈 틀이 읽는다. 로그아웃·탈퇴의 토큰 정리는 AuthUseCases가 맡는다.
class PushUseCases {
  PushUseCases(PushRepository push)
    : enablePush = EnablePushUseCase(push),
      loadPushPermission = LoadPushPermissionUseCase(push),
      registerGrantedDevice = RegisterGrantedDeviceUseCase(push);

  final EnablePushUseCase enablePush;
  final LoadPushPermissionUseCase loadPushPermission;
  final RegisterGrantedDeviceUseCase registerGrantedDevice;
}
