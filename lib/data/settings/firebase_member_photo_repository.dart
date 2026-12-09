import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../domain/activity/activity_summary.dart';
import '../../domain/model/ledger.dart';
import '../../domain/model/member.dart';
import '../../domain/repository/member_photo_repository.dart';
import '../../domain/repository/settings_repository.dart';
import '../ledger/firestore_ledger_repository.dart';
import 'firestore_settings_repository.dart';

/// 프로필 사진 파일을 두는 맨 위 폴더. `storage.rules`의 경로와 같다.
const memberPhotoFolder = 'ledger-profile-images';

/// 사진 파일의 캐시 설정. 경로에 revision이 있어 같은 경로의 내용이 바뀌지 않으므로 오래 캐시해도 된다.
/// 구성원만 읽는 파일이라 공용 캐시(CDN)에는 두지 않는다(private).
const memberPhotoCacheControl = 'private, max-age=31536000, immutable';

/// 사진 파일 하나를 올리는 데 기다리는 시간. 넘으면 올리기를 멈추고 연결 문제로 알린다.
/// SDK 자체의 다시 시도 한도는 앱 조립(lib/di.dart)이 정한다.
const memberPhotoUploadTimeout = Duration(seconds: 60);

/// 쓰기 전 확인 읽기와 파일 지우기를 기다리는 시간.
const memberPhotoReadTimeout = Duration(seconds: 10);

/// [ledgerId] 가계부의 [slot] 자리에 [uid]가 올린 [revision]번째 사진 파일 경로. `storage.rules`의 match와 같다.
String memberPhotoObjectPath({
  required String ledgerId,
  required MemberSlot slot,
  required String uid,
  required String revision,
}) => '$memberPhotoFolder/$ledgerId/${slot.name}/$uid/$revision/avatar.png';

/// 새 사진 revision. [random]에서 16바이트를 꺼내 32자리 소문자 16진수로 만든다([memberPhotoRevisionPattern]).
/// 앱은 `Random.secure()`를 넘긴다. 사진을 바꿀 때마다 새로 만들어서 두 기기가 같은 파일에 쓰는 일이 없다.
String newMemberPhotoRevision(Random random) => [
  for (var i = 0; i < 16; i++)
    random.nextInt(256).toRadixString(16).padLeft(2, '0'),
].join();

/// 사진 파일을 올릴 때의 메타데이터. 규칙은 PNG만 받는다.
SettableMetadata memberPhotoMetadata() => SettableMetadata(
  contentType: 'image/png',
  cacheControl: memberPhotoCacheControl,
);

/// [MemberPhotoRepository]의 Firebase 구현. 사진 파일은 Storage에, 지금 사진을 가리키는 포인터는 Firestore 이름표에 둔다.
///
/// 같은 Firebase 앱의 Firestore와 Storage를 받는다. 파일 읽기는 로그인한 사람의 권한으로만 하고(공유 URL·토큰을 만들지 않는다),
/// Storage 규칙이 그때마다 가계부와 이름표를 읽어 지금 그 자리의 지금 사진인지 본다.
class FirebaseMemberPhotoRepository implements MemberPhotoRepository {
  FirebaseMemberPhotoRepository(
    this._firestore,
    this._storage, {
    DateTime Function()? now,
    Random? random,
  }) : _now = now ?? DateTime.now,
       _random = random ?? Random.secure();

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final DateTime Function() _now;
  final Random _random;

  DocumentReference<Map<String, dynamic>> _ledger(String ledgerId) =>
      _firestore.collection('ledgers').doc(ledgerId);

  DocumentReference<Map<String, dynamic>> _member(
    String ledgerId,
    MemberSlot slot,
  ) => _ledger(ledgerId).collection('members').doc(slot.name);

  Reference _object(
    String ledgerId,
    MemberSlot slot,
    String uid,
    String revision,
  ) => _storage.ref(
    memberPhotoObjectPath(
      ledgerId: ledgerId,
      slot: slot,
      uid: uid,
      revision: revision,
    ),
  );

  @override
  Future<Uint8List?> download({
    required MemberSlot slot,
    required MemberPhoto photo,
  }) async {
    final object = _object(photo.ledgerId, slot, photo.uid, photo.revision);
    try {
      return await object.getData(memberPhotoMaxBytes);
    } on FirebaseException catch (e) {
      // 지웠거나 바꾼 사진, 나간 사람의 사진은 규칙이 막거나 파일이 없다. 다시 시도해도 같아서 사진 없음으로 본다.
      if (e.code == 'object-not-found' || e.code == 'unauthorized') {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<void> save({
    required String ledgerId,
    required MemberSlot slot,
    required Uint8List png,
    required String uid,
  }) async {
    // 올리기 전에 서버에서 한 번 읽어 연결과 자리 권한을 확인한다. 연결이 없으면 파일을 올리기 시작하지 않는다.
    await _checkOnlineWriter(ledgerId, slot, uid);
    final revision = newMemberPhotoRevision(_random);
    final photo = MemberPhoto(ledgerId: ledgerId, uid: uid, revision: revision);
    await _upload(_object(ledgerId, slot, uid, revision), png);
    // 트랜잭션은 다시 실행될 수 있어 파일 올리기·지우기는 밖에서 한다. 마지막으로 실행된(확정된) 읽기의 바꾸기 전 사진을 남긴다.
    MemberPhoto? replaced;
    await commitMemberPhotoSave(
      photo: photo,
      replaced: () => replaced,
      readCurrent: () => _readServerPhoto(ledgerId, slot),
      deleteObject: (target) =>
          _deleteQuietly(_object(ledgerId, slot, target.uid, target.revision)),
      commit: () => runSettingsWrite(
        _firestore,
        ledgerId: ledgerId,
        uid: uid,
        now: _now(),
        write: (transaction) async {
          final ledger = _requireWriter(
            (await transaction.get(_ledger(ledgerId))).data(),
            ledgerId,
            slot,
            uid,
          );
          final doc = _member(ledgerId, slot);
          final current = (await transaction.get(doc)).data();
          replaced = memberPhotoFromFirestore(ledgerId, current?['photo']);
          if (current == null) {
            // 이름표가 생기기 전에 만든 가계부. 화면에 보이던 역할 이름으로 이름표를 만든다.
            transaction.set(
              doc,
              newMemberPhotoData(
                memberIn(const [], slot).name,
                revision,
                uid: uid,
              ),
            );
          } else {
            transaction.update(doc, memberPhotoSetUpdate(revision, uid: uid));
          }
          // 보기 전용은 변경 기록을 쓸 수 없다. 같은 트랜잭션이라 남기려 하면 사진까지 막힌다([canLogActivityIn]).
          return canLogActivityIn(ledger, uid) ? memberPhotoSetActivity : null;
        },
      ),
    );
  }

  @override
  Future<void> remove({
    required String ledgerId,
    required MemberSlot slot,
    required String uid,
  }) async {
    MemberPhoto? removed;
    await commitMemberPhotoRemove(
      uid: uid,
      removed: () => removed,
      readCurrent: () => _readServerPhoto(ledgerId, slot),
      deleteObject: (target) =>
          _deleteQuietly(_object(ledgerId, slot, target.uid, target.revision)),
      commit: () => runSettingsWrite(
        _firestore,
        ledgerId: ledgerId,
        uid: uid,
        now: _now(),
        write: (transaction) async {
          final ledger = _requireWriter(
            (await transaction.get(_ledger(ledgerId))).data(),
            ledgerId,
            slot,
            uid,
          );
          final doc = _member(ledgerId, slot);
          final current = (await transaction.get(doc)).data();
          removed = memberPhotoFromFirestore(ledgerId, current?['photo']);
          // 이미 사진이 없으면 쓰지 않고 변경 기록도 남기지 않는다.
          if (current == null || !current.containsKey('photo')) return null;
          transaction.update(doc, memberPhotoRemoveUpdate(uid: uid));
          return canLogActivityIn(ledger, uid)
              ? memberPhotoRemoveActivity
              : null;
        },
      ),
    );
  }

  // 서버에서 가계부를 읽어 [uid]가 지금 [slot] 자리의 관리자·편집자인지 본다. 캐시는 쓰지 않는다.
  Future<void> _checkOnlineWriter(
    String ledgerId,
    MemberSlot slot,
    String uid,
  ) async {
    final DocumentSnapshot<Map<String, dynamic>> snapshot;
    try {
      snapshot = await _ledger(ledgerId)
          .get(const GetOptions(source: Source.server))
          .timeout(memberPhotoReadTimeout);
    } on TimeoutException {
      throw const MemberPhotoWriteException(MemberPhotoWriteFailure.offline);
    } on FirebaseException catch (e) {
      throw switch (e.code) {
        'unavailable' || 'deadline-exceeded' => const MemberPhotoWriteException(
          MemberPhotoWriteFailure.offline,
        ),
        'permission-denied' => const MemberPhotoWriteException(
          MemberPhotoWriteFailure.notAllowed,
        ),
        _ => e,
      };
    }
    _requireWriter(snapshot.data(), ledgerId, slot, uid);
  }

  // 올리기. 정한 시간 안에 끝나지 않으면 멈추고, 그사이 다 올라갔을 수도 있는 파일은 지운다.
  Future<void> _upload(Reference object, Uint8List png) async {
    final task = object.putData(png, memberPhotoMetadata());
    try {
      await task.timeout(memberPhotoUploadTimeout);
    } on TimeoutException {
      await task.cancel();
      await _deleteQuietly(object);
      throw const MemberPhotoWriteException(MemberPhotoWriteFailure.offline);
    } on FirebaseException catch (e) {
      throw switch (e.code) {
        'retry-limit-exceeded' => const MemberPhotoWriteException(
          MemberPhotoWriteFailure.offline,
        ),
        'unauthorized' || 'unauthenticated' => const MemberPhotoWriteException(
          MemberPhotoWriteFailure.notAllowed,
        ),
        _ => e,
      };
    }
  }

  // 서버에서 [slot] 이름표가 지금 가리키는 사진을 읽는다. 캐시는 쓰지 않는다.
  // 정한 시간 안에 답이 없으면 TimeoutException, 읽지 못하면 FirebaseException을 그대로 던진다.
  Future<MemberPhoto?> _readServerPhoto(
    String ledgerId,
    MemberSlot slot,
  ) async {
    final snapshot = await _member(ledgerId, slot)
        .get(const GetOptions(source: Source.server))
        .timeout(memberPhotoReadTimeout);
    return memberPhotoFromFirestore(ledgerId, snapshot.data()?['photo']);
  }

  // 정리용 지우기. 이미 없으면 정리된 것이고, 못 지운 파일은 규칙이 읽지 못하게 막으며 운영 정리 대상이다
  // (docs/firestore.md). 사진 바꾸기·지우기 자체는 끝난 것이라 실패로 알리지 않는다. 지웠는지 돌려준다.
  Future<bool> _deleteQuietly(Reference object) async {
    try {
      await object.delete().timeout(memberPhotoReadTimeout);
      return true;
    } on FirebaseException catch (e) {
      return e.code == 'object-not-found';
    } on TimeoutException {
      return false;
    }
  }
}

// [data](가계부 문서)에서 [uid]가 지금 [slot] 자리 이름표를 고칠 수 있는지 보고, 그 가계부를 돌려준다.
// 아니면 [MemberPhotoWriteFailure.notAllowed]. 돌려준 가계부로 변경 기록을 남길지 정한다([canLogActivityIn]).
// 구성원이 빈 가계부(옛 관리자만 ownerUid에 남음)도 막도록 memberUids를 직접 본다. 규칙의 ownProfileSlot과 같다.
Ledger _requireWriter(
  Map<String, dynamic>? data,
  String ledgerId,
  MemberSlot slot,
  String uid,
) {
  final memberUids = data?['memberUids'];
  if (data == null || memberUids is! List || !memberUids.contains(uid)) {
    throw const MemberPhotoWriteException(MemberPhotoWriteFailure.notAllowed);
  }
  final ledger = ledgerFromFirestore(ledgerId, data);
  if (!ledger.canEditOwnProfile(uid, slot)) {
    throw const MemberPhotoWriteException(MemberPhotoWriteFailure.notAllowed);
  }
  return ledger;
}

/// 새 사진 파일을 올린 뒤 이름표가 [photo]를 가리키게 하는 쓰기([commit])를 보내고, 결과에 따라 파일을 정리한다.
/// [FirebaseMemberPhotoRepository.save]의 뒷부분이다. Firebase 없이 시험하려고 읽기·쓰기·지우기를 함수로 받는다.
///
/// 확정되면 [replaced](마지막으로 실행된 트랜잭션이 본 바꾸기 전 사진)가 내 파일일 때 지운다. 그 자리에 앞서 앉았던
/// 사람이 남긴 파일은 규칙이 지우지 못하게 해서 운영 정리로 남긴다.
///
/// 실패로 끝나면 종류에 관계없이 새 파일을 지우지 않는다. 실패 경로에는 [deleteObject]를 부르는 곳이 없다.
/// SDK는 트랜잭션을 다시 실행하므로(커밋 응답이 `deadline-exceeded` 등으로 끝난 경우 포함) 마지막 시도의 오류로는
/// 앞선 시도의 커밋이 없었다고 확정할 수 없다. 앞선 시도가 이름표를 새 사진으로 옮긴 뒤 마지막 시도가 권한 거부로
/// 끝날 수도 있다. 남은 파일(최대 512 KiB)은 규칙이 읽지 못하게 하고 운영에서 치운다(docs/firestore.md).
/// 반대로 살아 있는 사진의 파일을 지우면 이름표가 없는 파일을 가리켜 두 사람 화면에 첫 글자가 뜨고 되돌릴 수 없다.
///
/// 권한 거부(`permission-denied`)와 트랜잭션 안에서 권한이 없어진 것을 본 경우는 [MemberPhotoWriteFailure.notAllowed]로 알린다.
/// 그 밖의 실패(경합·조건 실패, 응답 유실, 연결 끊김)는 앞선 커밋이 나중에 확정될 수 있어, 서버를 한 번 읽어([readCurrent])
/// 이름표가 새 사진을 가리키면 성공으로 보고, 아니거나 읽지 못하면 [MemberPhotoWriteFailure.unconfirmed]로 알린다.
/// 확인 읽기([_readLanded]·[_requireLanded])는 성공·실패를 판정해 화면에 알리는 데만 쓰고, 파일을 지울지는 정하지 않는다.
/// 예상 밖 실패(FirebaseException이 아닌 것)는 그대로 던진다.
Future<void> commitMemberPhotoSave({
  required MemberPhoto photo,
  required Future<void> Function() commit,
  required MemberPhoto? Function() replaced,
  required Future<MemberPhoto?> Function() readCurrent,
  required Future<void> Function(MemberPhoto photo) deleteObject,
}) async {
  bool landed(MemberPhoto? current) => current == photo;
  try {
    await commit();
  } on MemberPhotoWriteException {
    // 트랜잭션 안에서 자리 권한이 없어진 것을 봤다. 앞선 시도가 적용됐을 수 있어 새 파일은 남긴다.
    if (!await _readLanded(readCurrent, landed)) rethrow;
  } on SettingsWriteException catch (e) {
    if (e.reason != SettingsWriteFailure.offline) rethrow;
    // 답을 못 받았을 뿐 서버에서는 바뀌었거나 나중에 바뀔 수 있다.
    await _requireLanded(readCurrent, landed);
  } on FirebaseException catch (e) {
    if (e.code == 'permission-denied') {
      // 마지막 시도가 거절됐을 뿐 앞선 시도가 커밋됐을 수 있어 새 파일은 남긴다.
      throw const MemberPhotoWriteException(MemberPhotoWriteFailure.notAllowed);
    }
    // 경합·조건 실패나 응답 유실. 앞선 커밋이 나중에 확정될 수 있어 '못 바꿨다'고 하지 않는다. 새 파일은 남긴다.
    await _requireLanded(readCurrent, landed);
  }
  // 확정된 뒤 이름표가 옮겨 간 바꾸기 전 내 파일만 지운다. 실패 경로가 아닌 유일한 지우기다.
  final previous = replaced();
  if (previous != null &&
      previous.uid == photo.uid &&
      previous.revision != photo.revision) {
    await deleteObject(previous);
  }
}

/// [uid]가 이름표의 사진을 지우는 쓰기([commit])를 보내고, 확정되면 지운 사진([removed]가 마지막으로 실행된
/// 트랜잭션이 본 사진)의 파일을 지운다. [FirebaseMemberPhotoRepository.remove]의 뒷부분이다.
///
/// 이름표에서 먼저 지우고 파일은 그 뒤에 지운다. 파일을 못 지워도 이름표를 되돌리지 않는다(남은 파일은 규칙이 읽지 못하게 한다).
/// 답을 받지 못했으면(저장과 같은 기준, [_outcomeUnknown]) 서버를 한 번 읽어 이름표가 지운 사진을 더는 가리키지 않으면
/// 확정된 것으로 보고 파일까지 지운다. 아직 가리키거나 읽지 못하면 늦게 확정될 수 있어 [MemberPhotoWriteFailure.unconfirmed]로 알린다.
/// 트랜잭션이 사진을 보지 못했으면 지운 것이 없어 받은 실패를 그대로 알린다(보내기 전에 연결이 끊겼으면
/// [MemberPhotoWriteFailure.offline]).
Future<void> commitMemberPhotoRemove({
  required String uid,
  required Future<void> Function() commit,
  required MemberPhoto? Function() removed,
  required Future<MemberPhoto?> Function() readCurrent,
  required Future<void> Function(MemberPhoto photo) deleteObject,
}) async {
  try {
    await commit();
  } on SettingsWriteException catch (e) {
    if (e.reason != SettingsWriteFailure.offline) rethrow;
    final photo = removed();
    if (photo == null) {
      throw const MemberPhotoWriteException(MemberPhotoWriteFailure.offline);
    }
    await _requireLanded(readCurrent, (current) => current != photo);
  } on FirebaseException catch (e) {
    if (e.code == 'permission-denied') {
      throw const MemberPhotoWriteException(MemberPhotoWriteFailure.notAllowed);
    }
    final photo = removed();
    if (!_outcomeUnknown(e) || photo == null) rethrow;
    await _requireLanded(readCurrent, (current) => current != photo);
  }
  final photo = removed();
  if (photo != null && photo.uid == uid) await deleteObject(photo);
}

// 서버가 이번 시도를 거절했다고 답한 오류 코드. 사진 지우기가 받은 실패를 그대로 알릴지 정하는 데 쓴다.
// 연결 끊김(unavailable·deadline-exceeded)은 runSettingsWrite가 SettingsWriteFailure.offline으로 바꿔서 여기 오지 않는다.
const _refusedCodes = {
  'permission-denied',
  'aborted',
  'failed-precondition',
  'invalid-argument',
};

// 이름표 쓰기가 서버에 확정됐는지 응답으로는 알 수 없는 실패인지(internal 등 응답 유실). 사진 지우기가 쓴다.
// [_refusedCodes] 밖의 코드는 모두 여기에 든다.
bool _outcomeUnknown(FirebaseException e) => !_refusedCodes.contains(e.code);

// 실패로 끝난 이름표 쓰기가 서버에 닿았는지 한 번 읽어 본다. 읽지 못하면(시간 초과·읽기 실패) false.
// 성공·실패를 판정해 화면에 알리는 데만 쓴다. 이 결과로 새 파일을 지울지 정하지 않는다(사진 바꾸기는 실패하면 새 파일을 늘 남긴다).
Future<bool> _readLanded(
  Future<MemberPhoto?> Function() readCurrent,
  bool Function(MemberPhoto? current) landed,
) async {
  try {
    return landed(await readCurrent());
  } on TimeoutException {
    return false;
  } on FirebaseException {
    return false;
  }
}

// 답을 받지 못한 이름표 쓰기가 서버에 닿았는지 한 번 읽어 본다. [landed]면 그대로 끝내고,
// 아니거나 읽지 못하면 확인하지 못한 것이다.
Future<void> _requireLanded(
  Future<MemberPhoto?> Function() readCurrent,
  bool Function(MemberPhoto? current) landed,
) async {
  if (!await _readLanded(readCurrent, landed)) {
    throw const MemberPhotoWriteException(MemberPhotoWriteFailure.unconfirmed);
  }
}
