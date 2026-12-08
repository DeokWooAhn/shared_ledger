import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/core/providers/providers.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/repository/member_photo_repository.dart';
import 'package:shared_ledger/feature/settings/member_photo_notifier.dart';

import '../../../testing/fakes.dart';
import '../../../testing/provider_container.dart';

const me = AuthUser(uid: 'me');

// 나(관리자, owner 자리)와 편집자(partner 자리)가 쓰는 가계부.
const shared = Ledger(
  id: 'l1',
  name: '우리 가계부',
  ownerUid: 'me',
  roles: {'you': MemberRole.editor},
);
const other = Ledger(id: 'l2', name: '다른 가계부', ownerUid: 'me');
const args = MemberPhotoArgs(ledgerId: 'l1', uid: 'me', slot: MemberSlot.owner);
final png = Uint8List.fromList([1, 2, 3]);

/// 로그인하고 가계부 목록까지 받은 컨테이너.
Future<ProviderContainer> ready({
  FakeLedgerRepository? ledgers,
  FakeMemberPhotoRepository? photos,
  FakeActivityRepository? activity,
}) async {
  final container = createContainer(
    auth: FakeAuthRepository(signedIn: me),
    ledgers: ledgers ?? FakeLedgerRepository([shared]),
    memberPhotos: photos,
    activity: activity,
  );
  await loadSignedInUser(container);
  container.listen(myLedgersProvider, (_, _) {});
  await container.read(myLedgersProvider.future);
  return container;
}

void main() {
  test('준비된 사진을 올리면 진행 중을 거쳐 쉬는 상태로 돌아온다', () async {
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos);
    final states = recordStates(container, memberPhotoNotifierProvider(args));

    await container.read(memberPhotoNotifierProvider(args).notifier).save(png);

    expect(states, [
      const MemberPhotoState(pending: MemberPhotoAction.save),
      // 시트가 열린 채로 남아 사진을 또 바꿀 수 있어야 해서 쉬는 상태로 돌아온다.
      const MemberPhotoState(),
    ]);
    expect(photos.saved, [
      (ledgerId: 'l1', slot: MemberSlot.owner, uid: 'me', bytes: 3),
    ]);
  });

  test('올리는 중에 두 번 눌러도 한 번만 올린다', () async {
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos);
    recordStates(container, memberPhotoNotifierProvider(args));
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);

    await Future.wait([
      notifier.save(png),
      notifier.save(png),
      notifier.remove(),
    ]);

    expect(photos.saved, hasLength(1));
    expect(photos.removed, isEmpty);
  });

  test('고르는 동안에는 다시 고르거나 지우지 않고, 취소하면 아무것도 알리지 않는다', () async {
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos);
    final states = recordStates(container, memberPhotoNotifierProvider(args));
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);

    expect(notifier.startPicking(), isTrue);
    expect(notifier.startPicking(), isFalse);
    await notifier.remove();
    notifier.pickEnded();

    expect(states, [
      const MemberPhotoState(pending: MemberPhotoAction.pick),
      const MemberPhotoState(),
    ]);
    expect(photos.removed, isEmpty);
  });

  test('고르기가 실패하면 그 이유를 알리고, 다시 고르면 지운다', () async {
    final container = await ready();
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);
    recordStates(container, memberPhotoNotifierProvider(args));

    notifier.startPicking();
    notifier.pickEnded(failure: MemberPhotoFailure.accessDenied);
    expect(
      container.read(memberPhotoNotifierProvider(args)).failure,
      MemberPhotoFailure.accessDenied,
    );

    expect(notifier.startPicking(), isTrue);
    expect(container.read(memberPhotoNotifierProvider(args)).failure, isNull);
  });

  test('고르는 중에 받은 사진은 그대로 올린다', () async {
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos);
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);
    recordStates(container, memberPhotoNotifierProvider(args));

    notifier.startPicking();
    await notifier.save(png);

    expect(photos.saved, hasLength(1));
    expect(container.read(memberPhotoNotifierProvider(args)).busy, isFalse);
  });

  test('연결이 없으면 실패를 알리고 지금 사진은 그대로이며, 연결된 뒤 다시 올리면 된다', () async {
    final photos = FakeMemberPhotoRepository()..offline = true;
    final container = await ready(photos: photos);
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);
    recordStates(container, memberPhotoNotifierProvider(args));

    await notifier.save(png);
    expect(
      container.read(memberPhotoNotifierProvider(args)),
      const MemberPhotoState(failure: MemberPhotoFailure.offline),
    );
    expect(photos.settings?.photoOf('l1', MemberSlot.owner), isNull);

    photos.offline = false;
    await notifier.save(png);
    expect(container.read(memberPhotoNotifierProvider(args)).failure, isNull);
    expect(photos.settings?.photoOf('l1', MemberSlot.owner), isNotNull);
  });

  test('저장소의 실패는 종류대로, 예상 못 한 실패는 failed로 알린다', () async {
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos);
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);
    recordStates(container, memberPhotoNotifierProvider(args));
    MemberPhotoFailure? failure() =>
        container.read(memberPhotoNotifierProvider(args)).failure;

    photos.nextFailure = MemberPhotoWriteFailure.notAllowed;
    await notifier.save(png);
    expect(failure(), MemberPhotoFailure.notAllowed);

    photos.nextFailure = MemberPhotoWriteFailure.unconfirmed;
    await notifier.save(png);
    expect(failure(), MemberPhotoFailure.unconfirmed);

    photos.failNextWrite = true;
    await notifier.save(png);
    expect(failure(), MemberPhotoFailure.failed);
  });

  test('확정된 실패와 결과를 확인하지 못한 실패는 서로 다른 값으로 온다', () async {
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos);
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);
    recordStates(container, memberPhotoNotifierProvider(args));
    MemberPhotoFailure? failure() =>
        container.read(memberPhotoNotifierProvider(args)).failure;

    // 서버가 거부했다. 사진은 그대로다.
    photos.nextFailure = MemberPhotoWriteFailure.notAllowed;
    await notifier.save(png);
    expect(failure(), MemberPhotoFailure.notAllowed);
    expect(photos.settings?.photoOf('l1', MemberSlot.owner), isNull);

    // 응답을 잃은 쓰기가 확정돼 이름표는 새 사진을 가리킨다. '못 바꿨다'(notAllowed·failed)로 알리지 않는다.
    photos.nextFailureAfterSave = MemberPhotoWriteFailure.unconfirmed;
    await notifier.save(png);
    expect(failure(), MemberPhotoFailure.unconfirmed);
    expect(failure(), isNot(MemberPhotoFailure.notAllowed));
    expect(failure(), isNot(MemberPhotoFailure.failed));
    expect(photos.settings?.photoOf('l1', MemberSlot.owner), isNotNull);
  });

  test('512 KiB보다 크거나 빈 사진은 올리지 않고 알린다', () async {
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos);
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);
    recordStates(container, memberPhotoNotifierProvider(args));

    await notifier.save(Uint8List(memberPhotoMaxBytes + 1));
    expect(
      container.read(memberPhotoNotifierProvider(args)).failure,
      MemberPhotoFailure.tooLarge,
    );
    await notifier.save(Uint8List(0));
    expect(
      container.read(memberPhotoNotifierProvider(args)).failure,
      MemberPhotoFailure.unreadable,
    );
    expect(photos.saved, isEmpty);
  });

  test('시트를 연 뒤 다른 가계부로 바뀌었으면 고르거나 올리지 않는다', () async {
    final ledgers = FakeLedgerRepository([shared]);
    final photos = FakeMemberPhotoRepository();
    final container = await ready(ledgers: ledgers, photos: photos);
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);
    recordStates(container, memberPhotoNotifierProvider(args));

    ledgers.replaceAll([other]);
    await pumpEventQueue();
    expect(notifier.startPicking(), isFalse);
    await notifier.save(png);

    expect(
      container.read(memberPhotoNotifierProvider(args)).failure,
      MemberPhotoFailure.changed,
    );
    expect(photos.saved, isEmpty);
  });

  test('올리는 사이 가계부가 바뀌면 끝난 결과를 보여주지 않는다', () async {
    final ledgers = FakeLedgerRepository([shared]);
    final hold = Completer<void>();
    final photos = FakeMemberPhotoRepository()..holdWrite = hold.future;
    final container = await ready(ledgers: ledgers, photos: photos);
    final states = recordStates(container, memberPhotoNotifierProvider(args));

    final saving = container
        .read(memberPhotoNotifierProvider(args).notifier)
        .save(png);
    ledgers.replaceAll([other]);
    await pumpEventQueue();
    hold.complete();
    await saving;

    expect(states, [
      const MemberPhotoState(pending: MemberPhotoAction.save),
      const MemberPhotoState(failure: MemberPhotoFailure.changed),
    ]);
  });

  test('올리는 사이 시트가 닫혀도 오류 없이 끝난다', () async {
    final hold = Completer<void>();
    final photos = FakeMemberPhotoRepository()..holdWrite = hold.future;
    final container = await ready(photos: photos);
    final subscription = container.listen(
      memberPhotoNotifierProvider(args),
      (_, _) {},
    );

    final saving = container
        .read(memberPhotoNotifierProvider(args).notifier)
        .save(png);
    subscription.close();
    await pumpEventQueue();
    hold.complete();
    await saving;

    // 서버 쓰기는 끝까지 간다.
    expect(photos.saved, hasLength(1));
  });

  test('올리는 사이 시트를 닫았다 다시 열어도 두 번 올리지 않는다', () async {
    final hold = Completer<void>();
    final photos = FakeMemberPhotoRepository()..holdWrite = hold.future;
    final container = await ready(photos: photos);
    final opened = container.listen(
      memberPhotoNotifierProvider(args),
      (_, _) {},
    );

    final saving = container
        .read(memberPhotoNotifierProvider(args).notifier)
        .save(png);
    // 시트를 닫는다. 올리는 중이면 Notifier가 사라지지 않아야 한다.
    opened.close();
    await pumpEventQueue();

    // 다시 열면 아직 올리는 중으로 보이고, 두 번째 사진을 받지 않는다.
    final reopened = container.listen(
      memberPhotoNotifierProvider(args),
      (_, _) {},
    );
    expect(
      container.read(memberPhotoNotifierProvider(args)).pending,
      MemberPhotoAction.save,
    );
    await container.read(memberPhotoNotifierProvider(args).notifier).save(png);

    hold.complete();
    await saving;
    reopened.close();

    // 먼저 보낸 쓰기 하나뿐이다. 둘이 되면 먼저 끝난 것이 나중 것을 덮어쓸 수 있다.
    expect(photos.saved, hasLength(1));
  });

  test('보기 전용도 자기 자리는 고르고, 상대 자리는 고르지 않는다', () async {
    const viewerLedger = Ledger(
      id: 'l3',
      name: '보기 가계부',
      ownerUid: 'you',
      roles: {'me': MemberRole.viewer},
    );
    final container = await ready(
      ledgers: FakeLedgerRepository([viewerLedger]),
    );
    const viewerArgs = MemberPhotoArgs(
      ledgerId: 'l3',
      uid: 'me',
      slot: MemberSlot.partner,
    );
    // 보기 전용이 앉은 자리는 partner다. 자기 자리는 되고 관리자 자리는 안 된다(2026-12-08).
    const ownerArgs = MemberPhotoArgs(
      ledgerId: 'l3',
      uid: 'me',
      slot: MemberSlot.owner,
    );
    recordStates(container, memberPhotoNotifierProvider(viewerArgs));

    expect(
      container
          .read(memberPhotoNotifierProvider(viewerArgs).notifier)
          .startPicking(),
      isTrue,
    );
    expect(
      container
          .read(memberPhotoNotifierProvider(ownerArgs).notifier)
          .startPicking(),
      isFalse,
    );
  });

  test('사진을 지우면 끝난 상태가 되고, 지울 사진이 없어도 기록을 남기지 않고 끝난다', () async {
    final activity = FakeActivityRepository();
    final photos = FakeMemberPhotoRepository();
    final container = await ready(photos: photos, activity: activity);
    recordStates(container, memberPhotoNotifierProvider(args));
    final notifier = container.read(memberPhotoNotifierProvider(args).notifier);

    await notifier.remove();
    expect(container.read(memberPhotoNotifierProvider(args)).failure, isNull);
    expect(activity.logged, isEmpty);
  });

  test('지난번 고르던 도중 앱이 다시 시작됐으면 다시 고르게 알린다', () async {
    final container = await ready();
    recordStates(container, memberPhotoNotifierProvider(args));

    container
        .read(memberPhotoNotifierProvider(args).notifier)
        .pickInterrupted();

    expect(
      container.read(memberPhotoNotifierProvider(args)).failure,
      MemberPhotoFailure.pickInterrupted,
    );
  });
}
