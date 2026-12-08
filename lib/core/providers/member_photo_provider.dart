import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../domain/model/member.dart';
import 'providers.dart';
import 'usecases.dart';

/// 사진 하나를 찾는 열쇠: 이름표 자리와 그 이름표가 가리키는 사진(가계부·올린 사람·revision).
typedef MemberPhotoKey = ({MemberSlot slot, MemberPhoto photo});

/// 이름표 사진의 PNG. 없거나 받을 수 없으면 null이고, 아바타는 이름 첫 글자를 그린다.
///
/// 같은 열쇠의 아바타(내역 목록의 줄마다, 통계, 변경 기록, 설정)는 받은 것 하나를 같이 쓴다.
/// 그 자리 이름표가 지금 가리키는 사진은 보는 아바타가 없어도 남긴다(keepAlive). 스크롤로 화면을 벗어났다 돌아올 때마다
/// 다시 받으면 Storage 전송과 규칙이 부르는 Firestore 읽기 2건이 그때마다 다시 든다.
/// 이름표가 다른 사진을 가리키게 되면(사진을 바꾸거나 지움, 다른 가계부) 남기기를 풀어서, 보는 아바타가 없어지면
/// 지난 사진의 바이트를 내보낸다(autoDispose). 사진을 여러 번 바꿔도 자리마다 지금 사진 하나만 남는다.
///
/// 로그인한 사람, 지금 가계부, 그 자리에 앉은 사람을 보고 있어서 로그아웃하거나 다른 가계부로 옮기거나
/// 사진을 올린 사람이 그 자리에서 나가면 null이 된다(이전 가계부의 사진을 그리지 않는다).
/// 연결 문제로 받지 못하면 실패하고 Riverpod이 다시 시도한다.
final memberPhotoProvider = FutureProvider.autoDispose
    .family<Uint8List?, MemberPhotoKey>((ref, key) {
      // 이름표가 이 사진을 가리키는 동안만 남긴다. 아바타가 이름표보다 먼저 새 사진을 볼 수 있어서
      // 한 번 풀었어도 다시 가리키면 다시 남긴다. 이름표를 읽기 전(불러오는 중·실패)에는 모르므로 그대로 둔다.
      KeepAliveLink? keep = ref.keepAlive();
      ref.listen(membersProvider, (_, members) {
        final current = members.value;
        if (current == null) return;
        if (memberIn(current, key.slot).photo == key.photo) {
          keep ??= ref.keepAlive();
        } else {
          keep?.close();
          keep = null;
        }
      }, fireImmediately: true);
      final uid = ref.watch(authUserProvider.select((user) => user.value?.uid));
      final seat = ref.watch(
        currentLedgerProvider.select(
          (ledger) => ledger == null
              ? null
              : (ledgerId: ledger.id, occupant: ledger.uidOf(key.slot)),
        ),
      );
      if (uid == null ||
          seat == null ||
          seat.ledgerId != key.photo.ledgerId ||
          seat.occupant != key.photo.uid) {
        return null;
      }
      return ref
          .watch(memberPhotoUseCasesProvider)
          .loadMemberPhoto(slot: key.slot, photo: key.photo);
    });
