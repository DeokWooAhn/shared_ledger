/**
 * 프로필 사진 파일의 경로 규칙. Firebase 없이 테스트한다(photos.test.ts).
 */

/** 프로필 사진 파일을 두는 맨 위 폴더. `storage.rules`와 앱의 `memberPhotoFolder`와 같다. */
const memberPhotoFolder = 'ledger-profile-images';

/** 이름표 자리. 앱의 `MemberSlot`과 같다. */
const memberSlots = ['owner', 'partner'];

// 경로 한 칸에 넣을 수 있는 id인지. 비었거나 '/'가 들면 다른 가계부나 다른 사람의 파일까지 고를 수 있어 막는다.
function requirePathSegment(id: string): string {
  if (id === '' || id.includes('/')) throw new Error('경로에 쓸 수 없는 id');
  return id;
}

/**
 * [ledgerId] 가계부에 [uid]가 올린 사진 파일의 접두사들. 앉았던 자리를 따지지 않고 두 자리를 모두 돌려준다.
 * 접두사는 늘 '/'로 끝난다. 아니면 이 id로 시작하는 다른 id의 파일까지 걸린다.
 */
export function memberPhotoPrefixes(ledgerId: string, uid: string): string[] {
  const ledger = requirePathSegment(ledgerId);
  const member = requirePathSegment(uid);
  return memberSlots.map((slot) => `${memberPhotoFolder}/${ledger}/${slot}/${member}/`);
}

/** [ledgerId] 가계부의 사진 파일 전체의 접두사. 구성원이 비어 지우는 가계부에만 쓴다. */
export function ledgerPhotoPrefix(ledgerId: string): string {
  return `${memberPhotoFolder}/${requirePathSegment(ledgerId)}/`;
}
