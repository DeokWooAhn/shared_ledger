import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/model/auth_user.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/feature/home/home_shell.dart';
import 'package:shared_ledger/router.dart';

void main() {
  const me = AuthUser(uid: 'me');
  const ledger = Ledger(id: 'l1', name: '우리 가계부', ownerUid: 'me');

  group('appGate', () {
    test('로그인 상태를 모르면 불러오는 중이다', () {
      expect(
        appGate(
          user: const AsyncLoading(),
          ledgers: const AsyncData([]),
          nicknameChosen: false,
          hadLedger: false,
        ),
        AppGate.loading,
      );
    });

    test('로그아웃 상태면 로그인 단계다', () {
      expect(
        appGate(
          user: const AsyncData(null),
          ledgers: const AsyncData([]),
          nicknameChosen: false,
          hadLedger: false,
        ),
        AppGate.signedOut,
      );
    });

    test('로그인했지만 가계부 목록을 아직 모르면 불러오는 중이다', () {
      expect(
        appGate(
          user: const AsyncData(me),
          ledgers: const AsyncLoading(),
          nicknameChosen: false,
          hadLedger: false,
        ),
        AppGate.loading,
      );
    });

    test('가계부 목록을 불러오지 못하면 실패 단계다', () {
      expect(
        appGate(
          user: const AsyncData(me),
          ledgers: AsyncError<List<Ledger>>('denied', StackTrace.empty),
          nicknameChosen: false,
          hadLedger: false,
        ),
        AppGate.failed,
      );
    });

    test('가계부가 없으면 닉네임부터 정하고, 정했으면 가계부 시작이다', () {
      expect(
        appGate(
          user: const AsyncData(me),
          ledgers: const AsyncData([]),
          nicknameChosen: false,
          hadLedger: false,
        ),
        AppGate.needsNickname,
      );
      expect(
        appGate(
          user: const AsyncData(me),
          ledgers: const AsyncData([]),
          nicknameChosen: true,
          hadLedger: false,
        ),
        AppGate.noLedger,
      );
    });

    test('이번 로그인에서 가계부를 가졌다가 모두 나가면 닉네임을 정하지 않았어도 가계부 시작이다', () {
      for (final chosen in [false, true]) {
        expect(
          appGate(
            user: const AsyncData(me),
            ledgers: const AsyncData([]),
            nicknameChosen: chosen,
            hadLedger: true,
          ),
          AppGate.noLedger,
        );
      }
    });

    // 로그인으로 구독이 바뀌면 새 계정의 목록을 받는 동안 로그아웃 때의 빈 목록이 값으로 남는다.
    // 그것을 새 계정의 목록으로 읽어 가계부가 있는 사람도 닉네임 화면을 잠깐 봤다(2026-12-11 리뷰).
    test('빈 목록을 든 채 다시 불러오는 중이면 닉네임·시작 화면이 아니라 불러오는 중이다', () async {
      final ledgers = await reloadingAfter(const []);
      expect(ledgers.isLoading, isTrue);
      expect(ledgers.value, isEmpty);

      for (final (chosen, had) in [
        (false, false),
        (true, false),
        (false, true),
      ]) {
        expect(
          appGate(
            user: const AsyncData(me),
            ledgers: ledgers,
            nicknameChosen: chosen,
            hadLedger: had,
          ),
          AppGate.loading,
        );
      }
    });

    test('가계부가 든 목록을 다시 불러오는 중이면 준비 완료 그대로다', () async {
      final ledgers = await reloadingAfter(const [ledger]);
      expect(ledgers.isLoading, isTrue);
      expect(ledgers.value, [ledger]);

      expect(
        appGate(
          user: const AsyncData(me),
          ledgers: ledgers,
          nicknameChosen: false,
          hadLedger: false,
        ),
        AppGate.ready,
      );
    });

    test('가계부가 있으면 닉네임을 정하지 않았어도 준비 완료다', () {
      for (final chosen in [false, true]) {
        expect(
          appGate(
            user: const AsyncData(me),
            ledgers: const AsyncData([ledger]),
            nicknameChosen: chosen,
            hadLedger: false,
          ),
          AppGate.ready,
        );
      }
    });
  });

  group('redirectFor', () {
    test('단계에 맞는 화면으로 옮기고, 이미 그 화면이면 그대로 둔다', () {
      expect(redirectFor(AppGate.signedOut, Routes.home), Routes.signIn);
      expect(redirectFor(AppGate.signedOut, Routes.signIn), isNull);
      expect(redirectFor(AppGate.noLedger, Routes.signIn), Routes.start);
      expect(redirectFor(AppGate.failed, Routes.home), Routes.loading);
    });

    test('준비가 끝나면 시작 화면들에서 홈으로 옮기고, 다른 화면은 그대로 둔다', () {
      expect(redirectFor(AppGate.ready, Routes.signIn), Routes.home);
      expect(redirectFor(AppGate.ready, Routes.start), Routes.home);
      expect(redirectFor(AppGate.ready, Routes.startCreate), Routes.home);
      expect(redirectFor(AppGate.ready, Routes.startJoin), Routes.home);
      expect(redirectFor(AppGate.ready, Routes.home), isNull);
      expect(redirectFor(AppGate.ready, Routes.entries), isNull);
      expect(redirectFor(AppGate.ready, Routes.settings), isNull);
      expect(redirectFor(AppGate.ready, Routes.categories), isNull);
      expect(redirectFor(AppGate.ready, Routes.notifications), isNull);
    });

    test('가계부가 없으면 시작 화면과 그 아래의 만들기·입장 화면에 머문다', () {
      expect(redirectFor(AppGate.noLedger, Routes.start), isNull);
      expect(redirectFor(AppGate.noLedger, Routes.startCreate), isNull);
      expect(redirectFor(AppGate.noLedger, Routes.startJoin), isNull);
      expect(redirectFor(AppGate.noLedger, Routes.trash), Routes.start);
      expect(redirectFor(AppGate.noLedger, Routes.notifications), Routes.start);
      expect(redirectFor(AppGate.signedOut, Routes.startJoin), Routes.signIn);
    });

    test('닉네임을 정할 단계면 어느 화면에 있든 닉네임 화면으로 옮긴다', () {
      expect(
        redirectFor(AppGate.needsNickname, Routes.signIn),
        Routes.nickname,
      );
      expect(redirectFor(AppGate.needsNickname, Routes.start), Routes.nickname);
      expect(
        redirectFor(AppGate.needsNickname, Routes.startJoin),
        Routes.nickname,
      );
      expect(redirectFor(AppGate.needsNickname, Routes.home), Routes.nickname);
      expect(redirectFor(AppGate.needsNickname, Routes.nickname), isNull);
    });

    test('가계부가 없으면 시작 화면 위의 설정·회원 탈퇴 화면에 머물 수 있다', () {
      expect(redirectFor(AppGate.noLedger, Routes.startSettings), isNull);
      expect(redirectFor(AppGate.noLedger, Routes.startDeleteAccount), isNull);
      // 닉네임을 정하기 전에는 가지 않는다. 닉네임 화면에는 로그아웃·탈퇴 진입을 두지 않는다(2026-12-17).
      expect(
        redirectFor(AppGate.needsNickname, Routes.startDeleteAccount),
        Routes.nickname,
      );
      // 가계부가 생기거나 로그아웃하면 그 단계의 화면으로 옮긴다.
      expect(
        redirectFor(AppGate.ready, Routes.startDeleteAccount),
        Routes.home,
      );
      expect(
        redirectFor(AppGate.signedOut, Routes.startDeleteAccount),
        Routes.signIn,
      );
    });

    test('닉네임 화면에 있다가 단계가 바뀌면 그 단계의 화면으로 옮긴다', () {
      expect(redirectFor(AppGate.noLedger, Routes.nickname), Routes.start);
      expect(redirectFor(AppGate.ready, Routes.nickname), Routes.home);
      expect(redirectFor(AppGate.signedOut, Routes.nickname), Routes.signIn);
    });

    test('탭 화면에 있다가 로그아웃하면 로그인 화면으로 옮긴다', () {
      expect(redirectFor(AppGate.signedOut, Routes.settings), Routes.signIn);
      expect(
        redirectFor(AppGate.signedOut, Routes.paymentMethods),
        Routes.signIn,
      );
      expect(redirectFor(AppGate.noLedger, Routes.entries), Routes.start);
    });
  });

  group('초대 링크로 들어왔을 때', () {
    String? go({
      required AppGate gate,
      required String location,
      bool onInviteLink = false,
      bool hasPendingCode = false,
    }) => inviteRedirect(
      gate: gate,
      location: location,
      onInviteLink: onInviteLink,
      hasPendingCode: hasPendingCode,
    );

    test('링크로 들어오면 입장 화면으로 보낸다', () {
      expect(
        go(gate: AppGate.noLedger, location: Routes.invite, onInviteLink: true),
        Routes.startJoin,
      );
    });

    test('로그인 전이면 로그인부터 거친다', () {
      expect(
        go(
          gate: AppGate.signedOut,
          location: Routes.invite,
          onInviteLink: true,
        ),
        Routes.signIn,
      );
    });

    test('로그인을 마치면 시작 화면 대신 입장 화면으로 보낸다', () {
      // 들고 있던 코드가 없으면 평소대로 시작 화면이다.
      expect(go(gate: AppGate.noLedger, location: Routes.signIn), Routes.start);
      expect(
        go(
          gate: AppGate.noLedger,
          location: Routes.signIn,
          hasPendingCode: true,
        ),
        Routes.startJoin,
      );
    });

    test('닉네임을 아직 정하지 않았으면 닉네임 화면을 먼저 거친다', () {
      expect(
        go(
          gate: AppGate.needsNickname,
          location: Routes.invite,
          onInviteLink: true,
        ),
        Routes.nickname,
      );
      // 들고 있는 코드가 있어도 닉네임이 먼저다.
      expect(
        go(
          gate: AppGate.needsNickname,
          location: Routes.signIn,
          hasPendingCode: true,
        ),
        Routes.nickname,
      );
    });

    test('로그인 전에 링크로 들어오면 로그인 → 닉네임 → 입장 화면 순서로 간다', () {
      // 링크를 열었을 때는 로그인 전이다.
      expect(
        go(
          gate: AppGate.signedOut,
          location: Routes.invite,
          onInviteLink: true,
        ),
        Routes.signIn,
      );
      // 로그인하면 닉네임 화면. 코드는 계속 들고 있다.
      expect(
        go(
          gate: AppGate.needsNickname,
          location: Routes.signIn,
          hasPendingCode: true,
        ),
        Routes.nickname,
      );
      // 닉네임을 정하면 시작 화면 대신 입장 화면.
      expect(
        go(
          gate: AppGate.noLedger,
          location: Routes.nickname,
          hasPendingCode: true,
        ),
        Routes.startJoin,
      );
      // 코드가 없으면 평소대로 시작 화면이다.
      expect(
        go(gate: AppGate.noLedger, location: Routes.nickname),
        Routes.start,
      );
    });

    test('이미 가계부가 있으면 초대 링크를 무시하고 홈으로 간다', () {
      expect(
        go(gate: AppGate.ready, location: Routes.invite, onInviteLink: true),
        Routes.home,
      );
    });

    test('아직 읽는 중이면 기다리는 화면에 둔다', () {
      expect(
        go(gate: AppGate.loading, location: Routes.invite, onInviteLink: true),
        Routes.loading,
      );
    });

    test('코드 모양이 틀린 링크도 그릴 것 없는 경로에 남기지 않는다', () {
      // 코드로 거르면 가계부가 있는 사람이 망가진 링크를 열었을 때 기다리는 화면에 갇힌다.
      expect(
        go(gate: AppGate.ready, location: '/invite/BAD', onInviteLink: true),
        Routes.home,
      );
      // 가계부가 없으면 입장 화면까지는 보낸다. 코드만 안 채워진다.
      expect(
        go(gate: AppGate.noLedger, location: '/invite/BAD', onInviteLink: true),
        Routes.startJoin,
      );
    });

    test('입장 화면에 이미 있으면 그대로 둔다', () {
      expect(
        go(
          gate: AppGate.noLedger,
          location: Routes.startJoin,
          hasPendingCode: true,
        ),
        isNull,
      );
    });
  });

  group('탭 경로', () {
    test('설정 탭의 목록 화면은 설정 탭 경로 아래에 있다', () {
      expect(Routes.categories, '${Routes.settings}/categories');
      expect(Routes.paymentMethods, '${Routes.settings}/payment-methods');
    });

    test('탭마다 경로가 하나씩 있고, 홈은 홈 탭이다', () {
      final paths = [for (final tab in HomeTab.values) Routes.of(tab)];
      expect(paths.toSet(), hasLength(HomeTab.values.length));
      expect(Routes.of(HomeTab.home), Routes.home);
    });
  });
}

/// [previous]를 받아 둔 목록 공급자를 다시 읽게 해, 새 목록이 오기 전의 상태(이전 값을 든 불러오기)를 돌려준다.
///
/// 로그인으로 구독이 바뀔 때와 같은 상태다. 이 상태를 바로 만드는 `copyWithPrevious`는 Riverpod 내부 API라 실제 공급자로 만든다.
Future<AsyncValue<List<Ledger>>> reloadingAfter(List<Ledger> previous) async {
  var first = true;
  final ledgers = StreamProvider<List<Ledger>>((ref) {
    if (!first) return Stream.fromFuture(Completer<List<Ledger>>().future);
    first = false;
    return Stream.value(previous);
  });
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.listen(ledgers, (_, _) {});
  await container.read(ledgers.future);
  container.invalidate(ledgers);
  return container.read(ledgers);
}
