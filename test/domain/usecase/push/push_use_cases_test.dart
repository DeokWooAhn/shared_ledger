import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/repository/push_repository.dart';
import 'package:shared_ledger/domain/usecase/push/push_use_cases.dart';

import '../../../../testing/fakes.dart';

void main() {
  group('알림 켜기(EnablePushUseCase)', () {
    test('알림을 허락하면 이 기기 토큰을 내 목록에 넣는다', () async {
      final push = FakePushRepository();

      final enabled = await PushUseCases(push).enablePush(uid: 'me');

      expect(enabled, isTrue);
      expect(push.asks, 1);
      expect(push.tokensOf('me'), ['device-token-1']);
    });

    test('알림을 허락하지 않으면 토큰을 넣지 않는다', () async {
      final push = FakePushRepository(grants: false);

      final enabled = await PushUseCases(push).enablePush(uid: 'me');

      expect(enabled, isFalse);
      expect(push.hasTokenDoc('me'), isFalse);
    });

    test('기기가 토큰을 주지 않으면(iOS에서 APNs가 준비되지 않음) 아무것도 쓰지 않는다', () async {
      final push = FakePushRepository(deviceGivesToken: false);

      final enabled = await PushUseCases(push).enablePush(uid: 'me');

      expect(enabled, isFalse);
      expect(push.hasTokenDoc('me'), isFalse);
    });

    test('한 번 답한 뒤로는 권한을 다시 묻지 않고, 같은 기기는 한 번만 들어간다', () async {
      final push = FakePushRepository();
      final useCases = PushUseCases(push);

      await useCases.enablePush(uid: 'me');
      await useCases.enablePush(uid: 'me');

      expect(push.asks, 1);
      expect(push.tokensOf('me'), ['device-token-1']);
    });

    test('토큰 목록을 쓰지 못하면 저장소의 실패를 그대로 던진다', () async {
      final push = FakePushRepository()..online = false;

      await expectLater(
        PushUseCases(push).enablePush(uid: 'me'),
        throwsA(isA<FakeFailure>()),
      );
    });
  });

  test('권한은 묻지 않고 지금 상태만 읽는다', () async {
    final push = FakePushRepository();
    final useCases = PushUseCases(push);

    expect(await useCases.loadPushPermission(), PushPermission.notAsked);
    push.answered = true;
    expect(await useCases.loadPushPermission(), PushPermission.granted);
    push.answered = false;
    expect(await useCases.loadPushPermission(), PushPermission.denied);
    expect(push.asks, 0);
  });

  group('이미 허락한 기기 등록(RegisterGrantedDeviceUseCase)', () {
    test('허락했으면 묻지 않고 등록한다', () async {
      final push = FakePushRepository()..answered = true;

      final registered = await PushUseCases(
        push,
      ).registerGrantedDevice(uid: 'me');

      expect(registered, isTrue);
      expect(push.asks, 0);
      expect(push.tokensOf('me'), ['device-token-1']);
    });

    test('아직 묻지 않았거나 허락하지 않았으면 묻지도 등록하지도 않는다', () async {
      for (final answered in [null, false]) {
        final push = FakePushRepository()..answered = answered;

        final registered = await PushUseCases(
          push,
        ).registerGrantedDevice(uid: 'me');

        expect(registered, isFalse);
        expect(push.asks, 0);
        expect(push.hasTokenDoc('me'), isFalse);
      }
    });
  });
}
