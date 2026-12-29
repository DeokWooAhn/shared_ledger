/**
 * 가계부 문서(`ledgers/{ledgerId}`)를 보고 판단하는 규칙. Firebase 없이 테스트한다(ledgers.test.ts).
 */

import type { NotificationType } from './push.js';

/** 가계부 문서의 구성원 uid 목록. 목록이 아니면 null. */
function memberUidsOf(data: Record<string, unknown> | undefined): unknown[] | null {
  const memberUids = data?.['memberUids'];
  return Array.isArray(memberUids) ? memberUids : null;
}

/**
 * 이번 고치기로 구성원이 비었는지. 혼자 쓰던 관리자가 나가면(규칙의 ownerClosesAlone, 탈퇴 포함) 구성원 목록을 비운다.
 *
 * 앞에도 비어 있었으면(이미 지우는 중인 가계부를 다시 고친 경우) 다시 지우지 않는다. 목록이 없는 문서는 건드리지 않는다.
 */
export function becameEmpty(
  before: Record<string, unknown> | undefined,
  after: Record<string, unknown> | undefined,
): boolean {
  const beforeUids = memberUidsOf(before);
  const afterUids = memberUidsOf(after);
  return beforeUids !== null && beforeUids.length > 0 && afterUids !== null && afterUids.length === 0;
}

/** 지금 문서의 구성원이 비어 있는지. 지우기 바로 전에 다시 확인한다. */
export function hasNoMembers(data: Record<string, unknown> | undefined): boolean {
  const memberUids = memberUidsOf(data);
  return memberUids !== null && memberUids.length === 0;
}

/** [uid]가 지금 문서의 구성원인지. 가계부가 지워졌거나 목록이 없으면 아니다. 알림을 남기기 바로 전에 확인한다. */
export function isMember(data: Record<string, unknown> | undefined, uid: string): boolean {
  return memberUidsOf(data)?.includes(uid) ?? false;
}

/** 이번 고치기로 누가 들어왔고, 누구에게 알릴지. */
export interface Join {
  /** 들어온 사람. */
  joinedUid: string;
  /** 들어오기 전부터 있던 구성원. 규칙상 초대 코드를 만든 관리자 한 명이다. */
  recipientUids: string[];
}

/**
 * 초대 코드로 누가 들어왔는지(2026-12-09). 참여는 구성원을 정확히 한 명 늘린다(규칙의 joinsWithInvite).
 *
 * 앞의 구성원이 모두 그대로 있고 한 명만 새로 생겼을 때만 돌려준다. 나가기·관리자 넘기기·이름 바꾸기처럼
 * 구성원이 늘지 않았거나, 알릴 사람이 없으면(앞이 비어 있던 가계부) null이다.
 */
export function joinOf(
  before: Record<string, unknown> | undefined,
  after: Record<string, unknown> | undefined,
): Join | null {
  const beforeUids = memberUidsOf(before)?.filter((uid) => typeof uid === 'string');
  const afterUids = memberUidsOf(after)?.filter((uid) => typeof uid === 'string');
  if (beforeUids === undefined || afterUids === undefined) return null;
  if (beforeUids.length === 0 || afterUids.length !== beforeUids.length + 1) return null;
  if (!beforeUids.every((uid) => afterUids.includes(uid))) return null;
  const added = afterUids.filter((uid) => !beforeUids.includes(uid));
  if (added.length !== 1) return null;
  return { joinedUid: added[0] as string, recipientUids: beforeUids as string[] };
}

/** 나갔다는 알림 하나: 받을 사람과 종류. */
export interface LeaveNotice {
  uid: string;
  type: Extract<NotificationType, 'memberLeft' | 'becameOwner'>;
}

/**
 * 누가 나갔을 때 남은 사람에게 보낼 알림(2026-12-24). 나가기는 구성원을 정확히 한 명 줄인다.
 *
 * 관리자가 나가며 넘겨서 남은 사람이 관리자가 됐으면 `becameOwner`, 아니면 `memberLeft`다.
 * 구성원이 줄지 않았거나, 남은 사람이 앞의 구성원이 아니거나, 아무도 남지 않았으면(deleteClosedLedger의 일) 빈 목록이다.
 */
export function leaveNoticesOf(
  before: Record<string, unknown> | undefined,
  after: Record<string, unknown> | undefined,
): LeaveNotice[] {
  const beforeUids = memberUidsOf(before)?.filter((uid) => typeof uid === 'string');
  const afterUids = memberUidsOf(after)?.filter((uid) => typeof uid === 'string');
  if (beforeUids === undefined || afterUids === undefined) return [];
  if (afterUids.length !== beforeUids.length - 1) return [];
  if (!afterUids.every((uid) => beforeUids.includes(uid))) return [];
  const newOwner = after?.['ownerUid'] === before?.['ownerUid'] ? undefined : after?.['ownerUid'];
  return afterUids.map((uid) => ({ uid, type: uid === newOwner ? 'becameOwner' : 'memberLeft' }));
}

/**
 * 이번 고치기로 가계부에서 빠진 사람의 uid(2026-12-28). 스스로 나가기, 내보내기, 탈퇴, 혼자 쓰던 관리자의 나가기가 모두 든다.
 * 들어오기·이름 바꾸기처럼 빠진 사람이 없거나 앞뒤 어느 쪽이든 구성원 목록이 없으면 빈 목록이다.
 */
export function leftUidsOf(
  before: Record<string, unknown> | undefined,
  after: Record<string, unknown> | undefined,
): string[] {
  const beforeUids = memberUidsOf(before)?.filter((uid) => typeof uid === 'string');
  const afterUids = memberUidsOf(after);
  if (beforeUids === undefined || afterUids === null) return [];
  return beforeUids.filter((uid) => !afterUids.includes(uid));
}

/** 이름표 자리. Firestore 이름표 문서 id(`members/owner`, `members/partner`)와 같다. */
export type MemberSlot = 'owner' | 'partner';

/**
 * [data] 가계부에서 [uid]가 앉은 이름표 자리(2026-12-29). 관리자는 `ownerSlot`(없으면 owner), 다른 사람은 나머지 자리다.
 * 구성원이 아니면 null이다. 앱의 Ledger.slotOf, `firestore.rules`의 ownProfileSlot과 같다.
 */
export function slotOf(data: Record<string, unknown> | undefined, uid: string): MemberSlot | null {
  if (!isMember(data, uid)) return null;
  const ownerSlot: MemberSlot = data?.['ownerSlot'] === 'partner' ? 'partner' : 'owner';
  if (data?.['ownerUid'] === uid) return ownerSlot;
  return ownerSlot === 'owner' ? 'partner' : 'owner';
}
