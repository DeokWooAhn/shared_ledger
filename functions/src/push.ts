/**
 * 푸시 알림을 보낼 때 쓰는 규칙. Firebase 없이 테스트한다(push.test.ts).
 */

/** 알림의 종류. 알림 내역 문서의 `type`이고, 앱의 `NotificationType`(lib/domain/model/app_notification.dart)이 읽는다. */
export type NotificationType = 'memberJoined' | 'memberLeft' | 'becameOwner';

const bodies: Record<NotificationType, string> = {
  memberJoined: '가계부에 들어왔어요.',
  memberLeft: '가계부에서 나갔어요.',
  becameOwner: '나가서 관리자가 됐어요.',
};

/** 이름을 모를 때 부르는 말. 새 가계부의 상대 이름표 기본값(앱의 defaultPartnerName)과 같다. */
const unknownPartnerName = '상대';

/** 이름표 이름 길이 제한. 앱의 memberNameMaxLength, `firestore.rules`의 validMember와 같다. */
const memberNameMaxLength = 10;

/**
 * 이름표나 로그인 계정에서 읽은 값을 알림에 쓸 닉네임으로 바꾼다. 문자열이 아니거나 비었거나 기본값('상대')이면 null이다.
 * 앱의 suggestedNickname처럼 UTF-16 단위로 [memberNameMaxLength]자까지 두고, 이모지는 반으로 가르지 않는다.
 */
export function nicknameOf(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  let name = '';
  for (const char of value.trim()) {
    if (name.length + char.length > memberNameMaxLength) break;
    name += char;
  }
  name = name.trim();
  return name === '' || name === unknownPartnerName ? null : name;
}

/** '하늘님이', 이름을 모르면 '상대가'. 앱의 partnerSubject(lib/domain/model/member.dart)와 같다. */
function subjectOf(memberName: string | null): string {
  if (memberName === null) return `${unknownPartnerName}가`;
  return memberName.endsWith('님') ? `${memberName}이` : `${memberName}님이`;
}

/**
 * [type] 알림의 제목과 문구. [memberName]은 들어오거나 나간 상대의 닉네임이고, 모르면 null이다.
 * 잠금 화면에 보이므로 닉네임 말고 가계부 이름·제목·금액 같은 다른 입력값은 넣지 않는다(닉네임은 2026-12-29 사용자 결정).
 */
export function pushNotificationOf(
  type: NotificationType,
  memberName: string | null,
): { title: string; body: string } {
  return { title: '심플 공유 가계부', body: `${subjectOf(memberName)} ${bodies[type]}` };
}

/** 알림 내역을 두는 기간(일). 지나면 Firestore TTL 정책이 지운다(`expireAt`). */
const notificationRetentionDays = 90;

/** 알림 내역 문서(`users/{uid}/notifications/{id}`). [at]은 보낸 때다. */
export interface NotificationData {
  type: NotificationType;
  ledgerId: string;
  /** 보낼 때의 상대 닉네임. 몰랐으면 없다. 이름표는 다음에 들어온 사람이 이어받으므로 여기에 남긴다. */
  memberName?: string;
  at: Date;
  expireAt: Date;
}

/** 알림 내역 문서에 넣을 값. 상대 닉네임 말고 가계부 이름·제목·금액은 넣지 않는다. */
export function notificationData({
  type,
  ledgerId,
  memberName,
  at,
}: {
  type: NotificationType;
  ledgerId: string;
  memberName: string | null;
  at: Date;
}): NotificationData {
  return {
    type,
    ledgerId,
    ...(memberName === null ? {} : { memberName }),
    at,
    expireAt: new Date(at.getTime() + notificationRetentionDays * 24 * 60 * 60 * 1000),
  };
}

/** 알림 토큰 문서(`users/{uid}`)의 토큰 목록. 문자열이 아닌 값은 건너뛴다. 문서나 목록이 없으면 빈 목록. */
export function tokensOf(data: Record<string, unknown> | undefined): string[] {
  const tokens = data?.['fcmTokens'];
  return Array.isArray(tokens) ? tokens.filter((token) => typeof token === 'string') : [];
}

/** 다시 보내도 소용없는 토큰이라고 FCM이 알려 주는 오류. 앱을 지웠거나 로그아웃하며 토큰을 지운 기기다. */
const staleTokenErrors = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

/** 보낸 결과 하나. firebase-admin의 SendResponse에서 쓰는 부분만. */
export interface SendResult {
  success: boolean;
  error?: { code: string };
}

/**
 * [tokens]에 차례로 보낸 [results]를 보고 지울 토큰을 고른다. 네트워크 오류처럼 잠깐 실패한 토큰은 남긴다.
 */
export function staleTokens(tokens: string[], results: SendResult[]): string[] {
  return tokens.filter((_, i) => {
    const result = results[i];
    return result !== undefined && !result.success && staleTokenErrors.has(result.error?.code ?? '');
  });
}
