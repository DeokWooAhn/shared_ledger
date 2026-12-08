import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/providers/usecases.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/member.dart';
import '../../domain/repository/member_photo_repository.dart';
import '../../domain/usecase/member_photo/member_photo_use_cases.dart';
import 'prepare_member_photo.dart';

/// 사진 시트를 연 때의 가계부·사람·자리. 그사이 바뀌면 시트의 동작을 쓰지 않는다.
@immutable
class MemberPhotoArgs {
  const MemberPhotoArgs({
    required this.ledgerId,
    required this.uid,
    required this.slot,
  });

  final String ledgerId;
  final String uid;
  final MemberSlot slot;

  @override
  bool operator ==(Object other) =>
      other is MemberPhotoArgs &&
      other.ledgerId == ledgerId &&
      other.uid == uid &&
      other.slot == slot;

  @override
  int get hashCode => Object.hash(ledgerId, uid, slot);
}

/// 사진 시트에서 진행 중인 동작.
enum MemberPhotoAction {
  /// 사진 보관함에서 고르고 PNG로 다시 만드는 중.
  pick,
  save,
  remove,
}

/// 사진 시트에 보여 줄 실패. 시트 안에 계속 보이고, 다음 동작을 시작하면 지운다.
enum MemberPhotoFailure {
  /// 연결이 없다. 사진은 온라인에서만 바꾼다.
  offline,

  /// 내 자리가 아니거나 보기 전용이 됐다(규칙이 거부).
  notAllowed,

  /// 사진을 올렸지만 바뀌었는지 확인하지 못했다. 잠시 뒤 구독 중인 이름표가 새 사진으로 바뀔 수 있어
  /// [notAllowed]·[failed]처럼 '못 바꿨다'고 알리지 않는다.
  unconfirmed,

  /// 그사이 가계부·로그인·자리가 바뀌었다. 시작하지 않았거나 끝난 결과를 쓰지 않았다.
  changed,

  /// 사진이 너무 크다.
  tooLarge,

  /// 열 수 없는 사진.
  unreadable,

  /// 사진 보관함에 접근할 수 없다(사용자가 거절했거나 제한).
  accessDenied,

  /// 사진 고르기가 오류로 끝났다.
  pickFailed,

  /// 고르는 도중 앱이 다시 시작됐다(Android). 그때 고른 사진은 쓰지 않고 다시 고르게 한다.
  pickInterrupted,

  /// 예상 못 한 실패.
  failed,
}

/// 사진 시트 상태. 문구는 넣지 않는다.
@immutable
class MemberPhotoState {
  const MemberPhotoState({this.pending, this.failure, this.done = false});

  /// 진행 중인 동작. null이면 쉬는 중.
  final MemberPhotoAction? pending;
  final MemberPhotoFailure? failure;

  /// 사진을 바꾸거나 지웠다. 시트가 닫힌다.
  final bool done;

  /// 고르기·올리기·지우기 중이거나 끝나 닫히는 중이다. 버튼을 막는다.
  bool get busy => pending != null || done;

  @override
  bool operator ==(Object other) =>
      other is MemberPhotoState &&
      other.pending == pending &&
      other.failure == failure &&
      other.done == done;

  @override
  int get hashCode => Object.hash(pending, failure, done);

  @override
  String toString() => 'MemberPhotoState($pending, $failure, done: $done)';
}

/// 저장소의 실패를 시트의 실패로 바꾼다.
MemberPhotoFailure memberPhotoFailureOf(MemberPhotoWriteFailure reason) =>
    switch (reason) {
      MemberPhotoWriteFailure.offline => MemberPhotoFailure.offline,
      MemberPhotoWriteFailure.notAllowed => MemberPhotoFailure.notAllowed,
      MemberPhotoWriteFailure.unconfirmed => MemberPhotoFailure.unconfirmed,
    };

/// 사진 검사에 걸린 이유를 시트의 실패로 바꾼다.
MemberPhotoFailure memberPhotoProblemFailure(MemberPhotoProblem problem) =>
    switch (problem) {
      MemberPhotoProblem.notAllowed => MemberPhotoFailure.notAllowed,
      MemberPhotoProblem.empty => MemberPhotoFailure.unreadable,
      MemberPhotoProblem.tooLarge => MemberPhotoFailure.tooLarge,
    };

/// 고른 사진을 다시 만들지 못한 이유를 시트의 실패로 바꾼다.
MemberPhotoFailure preparePhotoFailure(PreparePhotoProblem problem) =>
    switch (problem) {
      PreparePhotoProblem.empty ||
      PreparePhotoProblem.unreadable => MemberPhotoFailure.unreadable,
      PreparePhotoProblem.tooLarge => MemberPhotoFailure.tooLarge,
    };

final memberPhotoNotifierProvider = NotifierProvider.autoDispose
    .family<MemberPhotoNotifier, MemberPhotoState, MemberPhotoArgs>(
      MemberPhotoNotifier.new,
    );

/// 설정 탭의 '내 프로필 사진' 시트. 내 이름표의 사진을 바꾸거나 지운다. 온라인에서만 된다.
///
/// 사진 고르기와 PNG로 다시 만들기는 시트(View)가 하고, 준비된 PNG만 [save]로 넘겨받는다.
/// 고르는 동안([startPicking])과 올리고 지우는 동안에는 다른 동작을 받지 않는다.
/// 바꾼 사진은 구독 중인 이름표로 두 사람의 모든 아바타에 바로 보인다.
class MemberPhotoNotifier extends Notifier<MemberPhotoState> {
  MemberPhotoNotifier(this.args);

  final MemberPhotoArgs args;

  @override
  MemberPhotoState build() => const MemberPhotoState();

  /// 시트를 연 때와 같은 로그인·가계부·자리이고 아직 내 사진을 바꿀 수 있으면 그 가계부, 아니면 null.
  Ledger? _sameLedger() {
    final uid = ref.read(authUserProvider).value?.uid;
    final ledger = ref.read(currentLedgerProvider);
    if (uid != args.uid ||
        ledger == null ||
        ledger.id != args.ledgerId ||
        !ledger.canEditMemberPhoto(args.uid, args.slot)) {
      return null;
    }
    return ledger;
  }

  /// 사진 고르기를 시작한다. 다른 동작 중이거나 그사이 가계부·자리가 바뀌었으면 false를 돌려주고 고르지 않는다.
  bool startPicking() {
    if (state.busy) return false;
    if (_sameLedger() == null) {
      state = const MemberPhotoState(failure: MemberPhotoFailure.changed);
      return false;
    }
    state = const MemberPhotoState(pending: MemberPhotoAction.pick);
    return true;
  }

  /// 사진을 고르지 않고 끝났다. 취소했으면 [failure]가 null이고 아무것도 알리지 않는다(지금 사진은 그대로다).
  void pickEnded({MemberPhotoFailure? failure}) {
    if (state.pending != MemberPhotoAction.pick) return;
    state = MemberPhotoState(failure: failure);
  }

  /// 시트를 열 때 지난번 고르던 도중 앱이 다시 시작된 것을 찾았다. 그 사진은 올리지 않고 다시 고르게 알린다.
  void pickInterrupted() {
    if (state.busy) return;
    state = const MemberPhotoState(failure: MemberPhotoFailure.pickInterrupted);
  }

  /// 준비된 [png]를 내 사진으로 올린다. 고르기 중([MemberPhotoAction.pick])이거나 쉬는 중일 때만 받는다.
  ///
  /// 그사이 가계부·로그인·자리가 바뀌었으면 올리지 않고 [MemberPhotoFailure.changed]로 알린다.
  Future<void> save(Uint8List png) async {
    if (state.done ||
        state.pending == MemberPhotoAction.save ||
        state.pending == MemberPhotoAction.remove) {
      return;
    }
    await _write(
      MemberPhotoAction.save,
      bytes: png.length,
      (useCases, ledger) =>
          useCases.saveMemberPhoto(ledger: ledger, uid: args.uid, png: png),
    );
  }

  /// 내 사진을 지운다. 지우면 두 사람의 화면에서 이름 첫 글자로 돌아간다.
  Future<void> remove() async {
    if (state.busy) return;
    await _write(
      MemberPhotoAction.remove,
      (useCases, ledger) =>
          useCases.removeMemberPhoto(ledger: ledger, uid: args.uid),
    );
  }

  Future<void> _write(
    MemberPhotoAction action,
    Future<MemberPhotoProblem?> Function(
      MemberPhotoUseCases useCases,
      Ledger ledger,
    )
    write, {
    int? bytes,
  }) async {
    final ledger = _sameLedger();
    if (ledger == null) {
      state = const MemberPhotoState(failure: MemberPhotoFailure.changed);
      return;
    }
    final problem = memberPhotoProblemOf(ledger, args.uid, bytes: bytes);
    if (problem != null) {
      state = MemberPhotoState(failure: memberPhotoProblemFailure(problem));
      return;
    }
    state = MemberPhotoState(pending: action);
    // 쓰는 동안에는 시트를 닫아도(바깥 누르기) 이 Notifier를 없애지 않는다. 없애면 시트를 다시 열 때
    // 쉬는 중으로 보여 두 번째 쓰기를 받고, 먼저 보낸 쓰기가 나중에 보낸 쓰기를 덮어쓸 수 있다.
    final alive = ref.keepAlive();
    try {
      final refused = await write(
        ref.read(memberPhotoUseCasesProvider),
        ledger,
      );
      if (!ref.mounted) return;
      state = _settled(
        refused == null
            ? const MemberPhotoState(done: true)
            : MemberPhotoState(failure: memberPhotoProblemFailure(refused)),
      );
    } on MemberPhotoWriteException catch (e) {
      if (!ref.mounted) return;
      state = _settled(
        MemberPhotoState(failure: memberPhotoFailureOf(e.reason)),
      );
    } on Exception catch (e) {
      // 예외의 종류만 남긴다. 사진·경로·uid는 남기지 않는다.
      debugPrint('프로필 사진 바꾸기 실패: ${e.runtimeType}');
      if (!ref.mounted) return;
      state = _settled(
        const MemberPhotoState(failure: MemberPhotoFailure.failed),
      );
    } finally {
      // 끝났으면 다시 버려도 된다. 시트가 닫힌 뒤라면 여기서 사라진다.
      alive.close();
    }
  }

  // 기다리는 사이 가계부·로그인·자리가 바뀌었으면 끝난 결과(성공·실패)를 보여주지 않는다.
  MemberPhotoState _settled(MemberPhotoState result) => _sameLedger() == null
      ? const MemberPhotoState(failure: MemberPhotoFailure.changed)
      : result;
}
