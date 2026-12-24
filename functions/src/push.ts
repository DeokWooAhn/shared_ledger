/**
 * 푸시 알림을 보낼 때 쓰는 규칙. Firebase 없이 테스트한다(push.test.ts).
 */

/** 알림의 종류. 알림 내역 문서의 `type`이고, 앱의 `NotificationType`(lib/domain/model/app_notification.dart)이 읽는다. */
export type NotificationType = 'memberJoined' | 'memberLeft' | 'becameOwner';

const bodies: Record<NotificationType, string> = {
  memberJoined: '상대가 가계부에 들어왔어요.',
  memberLeft: '상대가 가계부에서 나갔어요.',
  becameOwner: '상대가 나가서 관리자가 됐어요.',
};

/**
 * [type] 알림의 제목과 문구. 잠금 화면에 보이므로 이름·가계부 이름 같은 사용자 입력값을 넣지 않는다.
 * 들어온 직후 상대 이름표는 아직 기본값('상대')이라 넣을 이름도 없다.
 */
export function pushNotificationOf(type: NotificationType): { title: string; body: string } {
  return { title: '심플 공유 가계부', body: bodies[type] };
}

/** 알림 내역을 두는 기간(일). 지나면 Firestore TTL 정책이 지운다(`expireAt`). */
const notificationRetentionDays = 90;

/** 알림 내역 문서(`users/{uid}/notifications/{id}`). [at]은 보낸 때다. */
export interface NotificationData {
  type: NotificationType;
  ledgerId: string;
  at: Date;
  expireAt: Date;
}

/** 알림 내역 문서에 넣을 값. 이름·가계부 이름·제목·금액은 넣지 않는다. */
export function notificationData({ type, ledgerId, at }: Omit<NotificationData, 'expireAt'>): NotificationData {
  return {
    type,
    ledgerId,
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
