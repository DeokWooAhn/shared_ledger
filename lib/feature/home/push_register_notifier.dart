import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';

/// 이미 알림을 허락한 기기를 등록하는 Notifier. 홈 틀이 떠 있는 동안 살아 있다.
///
/// 로그아웃하면 홈 틀과 함께 없어지고 다시 로그인하면 새로 생겨서, 로그인마다 한 번만 한다(autoDispose).
final pushRegisterNotifierProvider =
    NotifierProvider.autoDispose<PushRegisterNotifier, void>(
      PushRegisterNotifier.new,
    );

/// 로그인한 채 홈이 열리면 이미 알림을 허락한 기기를 조용히 등록한다(2026-12-24). 화면에 보일 상태는 없다.
///
/// 로그아웃할 때 이 기기 토큰을 없애므로, 다시 로그인한 사람의 알림이 끊기지 않게 한다. 권한 창을 띄우지 않고,
/// 실패(오프라인 등)는 알리지 않는다. 다음에 앱을 열거나 로그인할 때 다시 한다.
class PushRegisterNotifier extends Notifier<void> {
  @override
  void build() {
    final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
    if (uid != null) unawaited(_register(uid));
  }

  Future<void> _register(String uid) async {
    try {
      await ref.read(pushUseCasesProvider).registerGrantedDevice(uid: uid);
    } on Exception catch (e) {
      debugPrint('이미 허락한 기기의 알림 등록 실패: $e');
    }
  }
}
