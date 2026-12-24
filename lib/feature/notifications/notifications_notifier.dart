import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/model/app_notification.dart';
import '../../domain/repository/push_repository.dart';

/// 알림 목록을 받은 상태.
enum NotificationsLoad {
  /// 처음 목록을 받는 중.
  loading,

  /// 처음 목록을 받지 못했다.
  failed,
  ready,
}

/// 화면 맨 위에 보일 이 기기의 알림 상태.
enum PushPrompt {
  /// 이미 허락했거나 아직 상태를 모른다. 아무것도 보이지 않는다.
  none,

  /// '알림 켜기' 단추. 아직 묻지 않았거나, 켜다가 실패했는데 허락했는지 모른다.
  enable,

  /// '다시 시도' 단추. 허락했는데 이 기기를 등록하지 못했다.
  retryRegister,

  /// 휴대폰 설정에서 켜라는 안내.
  openSettings,
}

/// 스낵바로 한 번 알릴 실패.
enum NotificationsFailure {
  /// '알림 켜기'나 '다시 시도'로 이 기기를 등록하지 못했다.
  enablePush,
}

/// 알림 화면 상태.
@immutable
class NotificationsState {
  const NotificationsState({
    this.items = const [],
    this.load = NotificationsLoad.loading,
    this.prompt = PushPrompt.none,
    this.enabling = false,
    this.failure,
  });

  /// 지금 가계부에서 받은 알림. 새것부터다.
  final List<AppNotification> items;
  final NotificationsLoad load;
  final PushPrompt prompt;

  /// '알림 켜기'나 '다시 시도'를 진행하는 중인지.
  final bool enabling;

  /// 화면이 알린 뒤 [NotificationsNotifier.failureShown]으로 끈다.
  final NotificationsFailure? failure;

  /// [failure]는 그대로 둔다. 바꾸려면 [withFailure]를 쓴다.
  NotificationsState copyWith({
    List<AppNotification>? items,
    NotificationsLoad? load,
    PushPrompt? prompt,
    bool? enabling,
  }) => NotificationsState(
    items: items ?? this.items,
    load: load ?? this.load,
    prompt: prompt ?? this.prompt,
    enabling: enabling ?? this.enabling,
    failure: failure,
  );

  /// [failure]만 바꾼 상태.
  NotificationsState withFailure(NotificationsFailure? failure) =>
      NotificationsState(
        items: items,
        load: load,
        prompt: prompt,
        enabling: enabling,
        failure: failure,
      );

  @override
  bool operator ==(Object other) =>
      other is NotificationsState &&
      listEquals(other.items, items) &&
      other.load == load &&
      other.prompt == prompt &&
      other.enabling == enabling &&
      other.failure == failure;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(items), load, prompt, enabling, failure);
}

final notificationsNotifierProvider =
    NotifierProvider.autoDispose<NotificationsNotifier, NotificationsState>(
      NotificationsNotifier.new,
    );

/// 알림 화면의 Notifier. 받은 알림을 실시간으로 받고, 이 기기의 알림 권한을 보여 주고 켠다.
class NotificationsNotifier extends Notifier<NotificationsState> {
  // 등록하지 못했는지(허락했거나, 허락했는지 읽지 못했을 때만). 그동안은 권한이 허락이어도 '다시 시도'를 남겨 다시 누를 수 있게 한다.
  var _registerFailed = false;

  // 열 때의 조용한 등록을 이미 시작했는지. 앱으로 돌아올 때마다 되풀이하지 않게 한다.
  var _openRegisterStarted = false;

  // 이 Notifier가 등록에 성공한 사람. 다시 등록하지 않는다.
  String? _registeredUid;

  // 지금 상태를 정할 차례. 다시 만들거나(계정·가계부가 바뀜) 새 등록을 시작하면 올라가고, 앞 차례의 늦은 결과는 버린다.
  var _turn = 0;

  @override
  NotificationsState build() {
    // 가계부나 로그인한 사람이 바뀌면 앞의 목록을 버리고 처음부터 받는다.
    final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
    ref
      ..watch(currentLedgerProvider.select((ledger) => ledger?.id))
      ..listen(
        recentNotificationsProvider,
        (_, next) => state = _withRecent(next, state),
      );
    _registerFailed = false;
    _openRegisterStarted = false;
    if (uid != _registeredUid) _registeredUid = null;
    _turn++;
    // 만드는 중에는 상태를 바꿀 수 없어 다음 차례로 미룬다.
    unawaited(Future.microtask(refreshPermission));
    return _withRecent(
      ref.read(recentNotificationsProvider),
      const NotificationsState(),
    );
  }

  static NotificationsState _withRecent(
    AsyncValue<List<AppNotification>> recent,
    NotificationsState current,
  ) => switch (recent) {
    AsyncData(:final value) => current.copyWith(
      items: value,
      load: NotificationsLoad.ready,
    ),
    // 이미 보이는 목록이 있으면 그대로 두고, 처음 받다가 실패했을 때만 실패로 그린다.
    AsyncError() when current.load != NotificationsLoad.ready =>
      current.copyWith(load: NotificationsLoad.failed),
    _ => current,
  };

  /// 이 기기의 알림 권한을 다시 읽는다. 권한 창은 띄우지 않는다.
  ///
  /// 화면을 열 때와, 휴대폰 설정에서 바꾸고 앱으로 돌아올 때 부른다. 읽지 못하면 보이던 대로 둔다.
  /// 이미 허락한 기기는 열 때 한 번 조용히 등록한다. 홈이 열릴 때의 등록이 실패했을 수 있어서다.
  /// 안내를 보고 휴대폰 설정에서 켜고 돌아왔으면 이 기기도 등록한다. 안내만 사라지고 알림이 오지 않으면 안 된다.
  Future<void> refreshPermission() async {
    if (!ref.mounted || state.enabling) return;
    final turn = _turn;
    final PushPermission permission;
    try {
      permission = await ref.read(pushUseCasesProvider).loadPushPermission();
    } on Exception catch (e) {
      debugPrint('알림 권한 읽기 실패: $e');
      return;
    }
    // 읽는 사이 '알림 켜기'를 눌렀으면 그 결과가 정한다.
    if (_isStale(turn)) return;
    final uid = ref.read(authUserProvider).value?.uid;
    if (permission != PushPermission.granted) {
      // 등록하는 사이 휴대폰 설정에서 껐으면 그 등록 결과로 안내를 덮지 않는다.
      _turn++;
    } else if (uid != null && uid != _registeredUid) {
      final turnedOn = state.prompt != PushPrompt.none && !_registerFailed;
      if (turnedOn) return enablePush();
      if (!_openRegisterStarted) return _register(uid, quiet: true);
    }
    state = state.copyWith(prompt: _promptFor(permission));
  }

  /// 알림 권한을 묻고 허락하면 이 기기를 등록한다.
  ///
  /// 허락하지 않은 것은 실패가 아니라 휴대폰 설정 안내로 바꾼다. 등록하지 못하면 알리고 단추를 남긴다.
  Future<void> enablePush() async {
    final uid = ref.read(authUserProvider).value?.uid;
    if (state.enabling || uid == null) return;
    await _register(uid, quiet: false);
  }

  // [uid]의 이 기기를 등록하고 결과를 화면 상태로 바꾼다. 등록하지 못했으면 지금 권한을 읽어, 허락했으면 '다시 시도'를,
  // 아니면 그 권한에 맞는 안내를 남긴다. 권한도 읽지 못하면 허락했는지 모르니 '알림 켜기'를 남긴다.
  // [quiet]면 권한을 묻지 않고, 진행과 실패도 알리지 않는다.
  Future<void> _register(String uid, {required bool quiet}) async {
    final turn = ++_turn;
    _openRegisterStarted = true;
    if (!quiet) state = state.copyWith(enabling: true);
    final push = ref.read(pushUseCasesProvider);
    var registered = false;
    var threw = false;
    PushPermission? permission = PushPermission.granted;
    try {
      registered = quiet
          ? await push.registerGrantedDevice(uid: uid)
          : await push.enablePush(uid: uid);
    } on Exception catch (e) {
      debugPrint('이 기기의 알림 등록 실패: $e');
      threw = true;
    }
    if (!registered) {
      try {
        permission = await push.loadPushPermission();
      } on Exception catch (e) {
        debugPrint('등록하지 못한 뒤 알림 권한 읽기 실패: $e');
        permission = null;
      }
    }
    if (_isStale(turn)) return;
    if (registered) _registeredUid = uid;
    // 허락했는데도 등록되지 않은 것은 연결이 없거나 기기가 토큰을 주지 않은 경우다(iOS에서 APNs가 아직 준비되지 않음 등).
    _registerFailed =
        !registered &&
        (permission == null || permission == PushPermission.granted);
    state = state.copyWith(
      enabling: false,
      prompt: permission == null ? PushPrompt.enable : _promptFor(permission),
    );
    // 권한을 묻다가 실패해 아직 묻지 않은 채여도 알린다. 허락하지 않은 것은 실패가 아니라 설정 안내로 충분하다.
    final failed =
        _registerFailed || (threw && permission == PushPermission.notAsked);
    if (failed && !quiet) {
      state = state.withFailure(NotificationsFailure.enablePush);
    }
  }

  // 기다리는 사이 화면을 닫았거나 [turn] 뒤에 다른 일이 시작돼, 결과를 버려야 하는지.
  bool _isStale(int turn) => !ref.mounted || turn != _turn;

  PushPrompt _promptFor(PushPermission permission) => switch (permission) {
    PushPermission.notAsked => PushPrompt.enable,
    PushPermission.granted =>
      _registerFailed ? PushPrompt.retryRegister : PushPrompt.none,
    PushPermission.denied => PushPrompt.openSettings,
  };

  /// 화면이 실패를 알린 뒤 부른다.
  void failureShown() => state = state.withFailure(null);
}
