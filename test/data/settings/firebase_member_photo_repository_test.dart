import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/data/settings/firebase_member_photo_repository.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/repository/member_photo_repository.dart';
import 'package:shared_ledger/domain/repository/settings_repository.dart';

// Storage·Firestore 규칙의 실제 평가는 에뮬레이터 테스트(firestore-tests/storage_rules.js)가 본다.
// 여기서는 규칙과 맞춰야 하는 경로·revision·메타데이터를 만드는 순수 함수와,
// 이름표 쓰기의 응답이 끊기거나 거절됐을 때 무엇으로 알리고 어떤 파일을 남기는지 본다(Firebase 대신 읽기·쓰기·지우기 함수를 넘긴다).
void main() {
  const revision = '0123456789abcdef0123456789abcdef';

  test('사진 파일 경로는 가계부·자리·올린 사람·revision으로 정해진다', () {
    expect(
      memberPhotoObjectPath(
        ledgerId: 'me_abcdefghij0123456789',
        slot: MemberSlot.partner,
        uid: 'sky',
        revision: revision,
      ),
      'ledger-profile-images/me_abcdefghij0123456789/partner/sky/$revision/avatar.png',
    );
  });

  test('revision이 다르면 경로가 달라서 사진을 바꿔도 같은 파일에 쓰지 않는다', () {
    String pathOf(String revision) => memberPhotoObjectPath(
      ledgerId: 'l1',
      slot: MemberSlot.owner,
      uid: 'sky',
      revision: revision,
    );
    expect(pathOf(revision), isNot(pathOf('f' * 32)));
  });

  test('새 revision은 16바이트로 만든 32자리 소문자 16진수다', () {
    final random = Random(7);
    final revisions = {
      for (var i = 0; i < 50; i++) newMemberPhotoRevision(random),
    };

    expect(revisions, hasLength(50));
    for (final revision in revisions) {
      expect(
        memberPhotoRevisionPattern.hasMatch(revision),
        isTrue,
        reason: revision,
      );
    }
  });

  test('바이트 값이 작아도 두 자리씩 채운다', () {
    expect(newMemberPhotoRevision(_Zeros()), '0' * 32);
  });

  test('올릴 때는 PNG로 적고, 경로가 바뀌지 않으니 오래 캐시하되 공용 캐시에는 두지 않는다', () {
    final metadata = memberPhotoMetadata();

    expect(metadata.contentType, 'image/png');
    expect(metadata.cacheControl, 'private, max-age=31536000, immutable');
    expect(metadata.customMetadata, isNull);
  });

  // 이름표 쓰기가 끝난 뒤 파일을 정리하는 규칙. 서버는 포인터 하나와 파일 목록을 가진 가짜로 흉내 낸다.
  const old = MemberPhoto(ledgerId: 'l1', uid: 'sky', revision: revision);
  final next = MemberPhoto(ledgerId: 'l1', uid: 'sky', revision: 'b' * 32);

  Matcher failsWith(MemberPhotoWriteFailure reason) => throwsA(
    isA<MemberPhotoWriteException>().having((e) => e.reason, 'reason', reason),
  );

  group('사진 바꾸기의 이름표 쓰기', () {
    // 바꾸기 전 사진(old)을 가리키는 이름표에, 새 사진(next) 파일을 막 올린 서버.
    late _Server server;
    setUp(() => server = _Server(old)..files.add(next));

    Future<void> save(
      Future<void> Function() commit, {
      Future<MemberPhoto?> Function()? read,
    }) => commitMemberPhotoSave(
      photo: next,
      commit: commit,
      replaced: () => old,
      readCurrent: read ?? server.read,
      deleteObject: server.delete,
    );

    test('확정되면 바꾸기 전 내 파일만 지우고 새 파일은 남긴다', () async {
      await save(() async => server.pointer = next);

      expect(server.pointer, next);
      expect(server.files, {next});
      expect(server.deleted, [old]);
    });

    test('커밋 응답이 끊긴 뒤 이름표가 새 사진으로 늦게 확정돼도 새 파일이 남아 있다', () async {
      // 다시 읽기가 늦게 도착하는 커밋보다 먼저 처리돼 아직 바꾸기 전 사진이 보인다.
      void Function()? lateCommit;
      Future<void> commitLate(Object error) async {
        lateCommit = () => server.pointer = next;
        throw error;
      }

      for (final error in [
        const SettingsWriteException(SettingsWriteFailure.offline),
        FirebaseException(plugin: 'cloud_firestore', code: 'internal'),
      ]) {
        server = _Server(old)..files.add(next);
        await expectLater(
          save(() => commitLate(error)),
          failsWith(MemberPhotoWriteFailure.unconfirmed),
          reason: '$error',
        );
        expect(server.files, contains(next), reason: '$error');
        expect(server.deleted, isEmpty, reason: '$error');

        lateCommit!();
        expect(server.pointer, next);
        expect(server.files, contains(server.pointer), reason: '$error');
      }
    });

    test('커밋 응답이 끊겼지만 다시 읽으니 새 사진을 가리키면 성공으로 보고 바꾸기 전 파일을 지운다', () async {
      await save(() async {
        server.pointer = next;
        throw const SettingsWriteException(SettingsWriteFailure.offline);
      });

      expect(server.files, {next});
      expect(server.deleted, [old]);
    });

    test('커밋 응답이 끊기고 다시 읽지도 못하면 새 파일을 남기고 확인하지 못했다고 알린다', () async {
      for (final error in [
        TimeoutException('read'),
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      ]) {
        server = _Server(old)..files.add(next);
        await expectLater(
          save(
            () async => throw const SettingsWriteException(
              SettingsWriteFailure.offline,
            ),
            read: () async => throw error,
          ),
          failsWith(MemberPhotoWriteFailure.unconfirmed),
          reason: '$error',
        );
        expect(server.files, {old, next}, reason: '$error');
        expect(server.deleted, isEmpty, reason: '$error');
      }
    });

    test(
      '권한 거부로 끝나면 이름표를 다시 읽지 않고 권한 없음으로 알리며, 새 파일도 바꾸기 전 파일도 지우지 않는다',
      () async {
        await expectLater(
          save(
            () async => throw FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
            ),
          ),
          failsWith(MemberPhotoWriteFailure.notAllowed),
        );
        expect(server.pointer, old);
        expect(server.files, {old, next});
        expect(server.deleted, isEmpty);
        expect(server.reads, 0);
      },
    );

    test('앞선 시도가 이름표를 새 사진으로 옮긴 뒤 다시 실행한 시도가 권한 거부로 끝나도 새 파일이 남는다', () async {
      // 첫 시도의 커밋은 확정되고 응답만 잃었다. SDK가 다시 실행한 시도는 그사이 바뀐 권한으로 거부됐다.
      await expectLater(
        save(() async {
          server.pointer = next;
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          );
        }),
        failsWith(MemberPhotoWriteFailure.notAllowed),
      );
      expect(server.pointer, next);
      expect(server.files, contains(server.pointer));
      expect(server.files, {old, next});
      expect(server.deleted, isEmpty);
    });

    // 권한 거부가 아닌 실패. 트랜잭션 안에서 권한이 없어진 것을 본 것은 권한 없음으로,
    // 그 밖의 것은 앞선 커밋이 나중에 확정될 수 있어 '확인하지 못함'으로 알린다.
    final answeredFailures = <(Object, Matcher)>[
      for (final code in ['aborted', 'failed-precondition', 'invalid-argument'])
        (
          FirebaseException(plugin: 'cloud_firestore', code: code),
          failsWith(MemberPhotoWriteFailure.unconfirmed),
        ),
      (
        const MemberPhotoWriteException(MemberPhotoWriteFailure.notAllowed),
        failsWith(MemberPhotoWriteFailure.notAllowed),
      ),
      (
        FirebaseException(plugin: 'cloud_firestore', code: 'internal'),
        failsWith(MemberPhotoWriteFailure.unconfirmed),
      ),
      (
        const SettingsWriteException(SettingsWriteFailure.offline),
        failsWith(MemberPhotoWriteFailure.unconfirmed),
      ),
    ];

    test('어떤 실패로 끝나도, 이름표가 무엇을 가리키든 새 파일을 남긴다', () async {
      final failures = <(Object, Matcher)>[
        (
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
          failsWith(MemberPhotoWriteFailure.notAllowed),
        ),
        ...answeredFailures,
        (const FormatException('예상 밖 실패'), throwsA(isA<FormatException>())),
      ];
      for (final (error, matcher) in failures) {
        // 이름표가 아직 바꾸기 전 사진을 가리킨다. 늦게 도착한 커밋이 그 뒤에 확정될 수 있다.
        server = _Server(old)..files.add(next);
        await expectLater(
          save(() async => throw error),
          matcher,
          reason: '$error',
        );
        expect(server.files, {old, next}, reason: '$error');
        expect(server.deleted, isEmpty, reason: '$error');
        server.pointer = next;
        expect(server.files, contains(server.pointer), reason: '$error');

        // 이름표를 다시 읽지 못해도 남긴다.
        server = _Server(old)..files.add(next);
        await expectLater(
          save(
            () async => throw error,
            read: () async => throw TimeoutException('read'),
          ),
          matcher,
          reason: '$error / 읽기 실패',
        );
        expect(server.files, {old, next}, reason: '$error / 읽기 실패');
        expect(server.deleted, isEmpty, reason: '$error / 읽기 실패');
      }
    });

    test('실패로 끝났어도 다시 읽은 이름표가 새 사진을 가리키면 성공으로 보고 바꾸기 전 파일만 지운다', () async {
      for (final (error, _) in answeredFailures) {
        server = _Server(old)..files.add(next);
        await save(() async {
          // 앞선 시도가 서버에 적용되고 응답만 잃은 뒤, 다시 실행한 시도가 실패했다.
          server.pointer = next;
          throw error;
        });
        expect(server.pointer, next, reason: '$error');
        expect(server.files, {next}, reason: '$error');
        expect(server.deleted, [old], reason: '$error');
      }
    });
  });

  group('사진 지우기의 이름표 쓰기', () {
    // 내 사진(old)을 가리키는 이름표.
    late _Server server;
    setUp(() => server = _Server(old));

    Future<void> remove(
      Future<void> Function() commit, {
      MemberPhoto? removed = old,
    }) => commitMemberPhotoRemove(
      uid: 'sky',
      commit: commit,
      removed: () => removed,
      readCurrent: server.read,
      deleteObject: server.delete,
    );

    test('확정되면 이름표에서 지운 내 파일을 지운다', () async {
      await remove(() async => server.pointer = null);

      expect(server.files, isEmpty);
      expect(server.deleted, [old]);
    });

    test('커밋 응답이 끊겼지만 다시 읽으니 이름표에서 사진이 지워졌으면 파일까지 지우고 성공으로 본다', () async {
      // 저장 쪽과 같이, 연결 끊김과 internal 모두 응답을 잃은 것으로 본다.
      for (final error in [
        const SettingsWriteException(SettingsWriteFailure.offline),
        FirebaseException(plugin: 'cloud_firestore', code: 'internal'),
      ]) {
        server = _Server(old);
        await remove(() async {
          server.pointer = null;
          throw error;
        });

        expect(server.reads, 1, reason: '$error');
        expect(server.files, isEmpty, reason: '$error');
        expect(server.deleted, [old], reason: '$error');
      }
    });

    test('커밋 응답이 끊기고 이름표가 아직 사진을 가리키면 파일을 남기고 확인하지 못했다고 알린다', () async {
      void Function()? lateCommit;
      await expectLater(
        remove(() async {
          lateCommit = () => server.pointer = null;
          throw const SettingsWriteException(SettingsWriteFailure.offline);
        }),
        failsWith(MemberPhotoWriteFailure.unconfirmed),
      );
      expect(server.files, {old});
      expect(server.deleted, isEmpty);

      // 늦게 확정되면 남은 파일은 아무도 가리키지 않아 운영 정리 대상이 된다.
      lateCommit!();
      expect(server.pointer, isNull);
    });

    test('트랜잭션이 사진을 보기 전에 연결이 끊겼으면 연결 문제로 알리고 아무것도 지우지 않는다', () async {
      await expectLater(
        remove(
          () async =>
              throw const SettingsWriteException(SettingsWriteFailure.offline),
          removed: null,
        ),
        failsWith(MemberPhotoWriteFailure.offline),
      );
      expect(server.files, {old});
      expect(server.deleted, isEmpty);
    });
  });
}

/// 이름표 포인터 하나와 사진 파일들을 가진 가짜 서버. 포인터가 가리키는 사진의 파일이 있는지 본다.
class _Server {
  _Server(this.pointer) {
    if (pointer case final photo?) files.add(photo);
  }

  MemberPhoto? pointer;
  final files = <MemberPhoto>{};
  final deleted = <MemberPhoto>[];

  /// 이름표를 다시 읽은 횟수.
  var reads = 0;

  Future<MemberPhoto?> read() async {
    reads++;
    return pointer;
  }

  Future<void> delete(MemberPhoto photo) async {
    deleted.add(photo);
    files.remove(photo);
  }
}

class _Zeros implements Random {
  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;
}
