import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ledger/domain/activity/activity_summary.dart';
import 'package:shared_ledger/domain/model/ledger.dart';
import 'package:shared_ledger/domain/model/member.dart';
import 'package:shared_ledger/domain/repository/member_photo_repository.dart';
import 'package:shared_ledger/domain/usecase/member_photo/member_photo_use_cases.dart';

import '../../../../testing/fakes.dart';

void main() {
  // 관리자(owner 자리)와 편집자(partner 자리)가 쓰는 가계부.
  const ledger = Ledger(
    id: 'l1',
    name: '우리 가계부',
    ownerUid: 'me',
    roles: {'you': MemberRole.editor},
  );
  const viewerLedger = Ledger(
    id: 'l2',
    name: '우리 가계부',
    ownerUid: 'me',
    roles: {'you': MemberRole.viewer},
  );
  final png = Uint8List.fromList([1, 2, 3]);

  ({
    FakeSettingsRepository settings,
    FakeMemberPhotoRepository photos,
    FakeActivityRepository activity,
    MemberPhotoUseCases useCases,
  })
  setUpFakes() {
    final activity = FakeActivityRepository();
    final settings = FakeSettingsRepository();
    final photos = FakeMemberPhotoRepository(settings: settings)
      ..activity = activity;
    return (
      settings: settings,
      photos: photos,
      activity: activity,
      useCases: MemberPhotoUseCases(photos),
    );
  }

  group('SaveMemberPhotoUseCase', () {
    test('내 자리에 사진을 올리고 이름표가 가리키게 한다', () async {
      final fakes = setUpFakes();

      final problem = await fakes.useCases.saveMemberPhoto(
        ledger: ledger,
        uid: 'you',
        png: png,
      );

      expect(problem, isNull);
      expect(fakes.photos.saved, [
        (ledgerId: 'l1', slot: MemberSlot.partner, uid: 'you', bytes: 3),
      ]);
      final photo = fakes.settings.photoOf('l1', MemberSlot.partner);
      expect(photo?.uid, 'you');
      expect(fakes.photos.fileOf(MemberSlot.partner, photo!), png);
      expect(fakes.activity.logged, [memberPhotoSetActivity]);
    });

    test('보기 전용도 자기 자리에는 올리고, 구성원이 아니면 올리지 않는다', () async {
      final fakes = setUpFakes();

      // 금액·항목은 못 써도 자기 이름표는 자기 것이다(2026-12-08).
      expect(
        await fakes.useCases.saveMemberPhoto(
          ledger: viewerLedger,
          uid: 'you',
          png: png,
        ),
        isNull,
      );
      expect(fakes.settings.photoOf('l2', MemberSlot.partner)?.uid, 'you');

      expect(
        await fakes.useCases.saveMemberPhoto(
          ledger: ledger,
          uid: 'stranger',
          png: png,
        ),
        MemberPhotoProblem.notAllowed,
      );
      expect(fakes.photos.saved, hasLength(1));
    });

    test('비었거나 512 KiB보다 큰 사진은 올리지 않는다', () async {
      final fakes = setUpFakes();

      expect(
        await fakes.useCases.saveMemberPhoto(
          ledger: ledger,
          uid: 'me',
          png: Uint8List(0),
        ),
        MemberPhotoProblem.empty,
      );
      expect(
        await fakes.useCases.saveMemberPhoto(
          ledger: ledger,
          uid: 'me',
          png: Uint8List(memberPhotoMaxBytes + 1),
        ),
        MemberPhotoProblem.tooLarge,
      );
      expect(fakes.photos.saved, isEmpty);
      expect(
        await fakes.useCases.saveMemberPhoto(
          ledger: ledger,
          uid: 'me',
          png: Uint8List(memberPhotoMaxBytes),
        ),
        isNull,
      );
    });

    test('사진을 바꾸면 바꾸기 전 내 파일을 지운다', () async {
      final fakes = setUpFakes();
      await fakes.useCases.saveMemberPhoto(ledger: ledger, uid: 'me', png: png);
      final first = fakes.settings.photoOf('l1', MemberSlot.owner)!;

      await fakes.useCases.saveMemberPhoto(
        ledger: ledger,
        uid: 'me',
        png: Uint8List.fromList([9]),
      );

      final second = fakes.settings.photoOf('l1', MemberSlot.owner)!;
      expect(second.revision, isNot(first.revision));
      expect(fakes.photos.fileOf(MemberSlot.owner, first), isNull);
      expect(fakes.photos.fileCount, 1);
    });

    test('저장소 실패는 그대로 던지고 지금 사진은 그대로다', () async {
      final fakes = setUpFakes();
      fakes.photos.offline = true;

      await expectLater(
        fakes.useCases.saveMemberPhoto(ledger: ledger, uid: 'me', png: png),
        throwsA(
          isA<MemberPhotoWriteException>().having(
            (e) => e.reason,
            'reason',
            MemberPhotoWriteFailure.offline,
          ),
        ),
      );
      expect(fakes.settings.photoOf('l1', MemberSlot.owner), isNull);
      expect(fakes.activity.logged, isEmpty);
    });
  });

  group('RemoveMemberPhotoUseCase', () {
    test('내 자리 사진을 지우면 이름표에서 빠지고 파일도 지운다', () async {
      final fakes = setUpFakes();
      final photo = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', png);

      final problem = await fakes.useCases.removeMemberPhoto(
        ledger: ledger,
        uid: 'me',
      );

      expect(problem, isNull);
      expect(fakes.settings.photoOf('l1', MemberSlot.owner), isNull);
      expect(fakes.photos.fileOf(MemberSlot.owner, photo), isNull);
      expect(fakes.activity.logged, [memberPhotoRemoveActivity]);
    });

    test('사진이 없으면 다시 지워도 아무것도 쓰지 않는다', () async {
      final fakes = setUpFakes();

      await fakes.useCases.removeMemberPhoto(ledger: ledger, uid: 'me');

      expect(fakes.photos.removed, isEmpty);
      expect(fakes.activity.logged, isEmpty);
    });

    test('보기 전용은 자기 사진을 지우고, 구성원이 아니면 지우지 못한다', () async {
      final fakes = setUpFakes();
      fakes.photos.putPhoto('l2', MemberSlot.partner, 'you', png);

      expect(
        await fakes.useCases.removeMemberPhoto(
          ledger: viewerLedger,
          uid: 'you',
        ),
        isNull,
      );
      expect(fakes.settings.photoOf('l2', MemberSlot.partner), isNull);

      expect(
        await fakes.useCases.removeMemberPhoto(ledger: ledger, uid: 'stranger'),
        MemberPhotoProblem.notAllowed,
      );
    });

    test('저장소 실패는 그대로 던진다', () async {
      final fakes = setUpFakes();
      fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', png);
      fakes.photos.nextFailure = MemberPhotoWriteFailure.notAllowed;

      await expectLater(
        fakes.useCases.removeMemberPhoto(ledger: ledger, uid: 'me'),
        throwsA(isA<MemberPhotoWriteException>()),
      );
      expect(fakes.settings.photoOf('l1', MemberSlot.owner), isNotNull);
    });
  });

  group('LoadMemberPhotoUseCase', () {
    test('이름표가 가리키는 사진을 받고, 파일이 없으면 null이다', () async {
      final fakes = setUpFakes();
      final photo = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', png);

      expect(
        await fakes.useCases.loadMemberPhoto(
          slot: MemberSlot.owner,
          photo: photo,
        ),
        png,
      );
      fakes.photos.dropFile(MemberSlot.owner, photo);
      expect(
        await fakes.useCases.loadMemberPhoto(
          slot: MemberSlot.owner,
          photo: photo,
        ),
        isNull,
      );
      expect(fakes.photos.downloads, [photo, photo]);
    });

    test('연결 문제 같은 실패는 그대로 던진다', () async {
      final fakes = setUpFakes();
      final photo = fakes.photos.putPhoto('l1', MemberSlot.owner, 'me', png);
      fakes.photos.failNextDownload = true;

      await expectLater(
        fakes.useCases.loadMemberPhoto(slot: MemberSlot.owner, photo: photo),
        throwsA(isA<FakeFailure>()),
      );
    });
  });
}
