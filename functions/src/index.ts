import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { getStorage } from 'firebase-admin/storage';
import { setGlobalOptions } from 'firebase-functions';
import { onDocumentUpdated } from 'firebase-functions/firestore';
import * as logger from 'firebase-functions/logger';
import { defineSecret } from 'firebase-functions/params';
import { onSchedule } from 'firebase-functions/scheduler';

import { deletionFeedbackCutoff } from './feedback.js';
import {
  type HolidayDays,
  HolidayApiError,
  apiErrorMessage,
  holidaysFromResponse,
  restDayUrl,
  sameDays,
  yearInKorea,
} from './holidays.js';
import {
  becameEmpty,
  hasNoMembers,
  isMember,
  joinOf,
  leaveNoticesOf,
  leftUidsOf,
  slotOf,
} from './ledgers.js';
import { ledgerPhotoPrefix, memberPhotoPrefixes } from './photos.js';
import {
  type NotificationType,
  nicknameOf,
  notificationData,
  pushNotificationOf,
  staleTokens,
  tokensOf,
} from './push.js';

// Firestore와 같은 서울 지역에서 돌린다. 하루 한 번 도는 함수와 드물게 일하는 트리거뿐이라 인스턴스는 하나면 된다.
setGlobalOptions({ region: 'asia-northeast3', maxInstances: 1 });
initializeApp();

/**
 * 공공데이터포털 일반 인증키(Encoding·Decoding 둘 다 된다). `firebase functions:secrets:set HOLIDAY_API_KEY`로 넣고,
 * 넣은 뒤에는 함수를 다시 배포해야 새 버전을 쓴다. 저장소와 로그에 두지 않는다.
 */
const holidayApiKey = defineSecret('HOLIDAY_API_KEY');

/**
 * 매일 새벽 4시(한국 시간)에 올해와 내년 공휴일을 특일 API에서 받아 `holidays/{연도}`에 쓴다.
 *
 * - 임시공휴일·선거일처럼 해 중간에 생기는 공휴일도 다음 날 새벽이면 앱에 들어간다.
 * - 아직 발표 전이라 비어 있는 해(보통 내년 상반기)는 쓰지 않는다. 받은 값이 지금 문서와 같으면 다시 쓰지 않는다.
 * - 한 해라도 받지 못하면 그해는 건드리지 않고(지난번 값을 그대로 둔다) 오류로 남긴다. 다음 날 다시 받는다.
 */
export const syncHolidays = onSchedule(
  {
    schedule: 'every day 04:00',
    timeZone: 'Asia/Seoul',
    secrets: [holidayApiKey],
    timeoutSeconds: 120,
  },
  async () => {
    const thisYear = yearInKorea(new Date());
    const failed: number[] = [];
    for (const year of [thisYear, thisYear + 1]) {
      try {
        await syncYear(year, holidayApiKey.value());
      } catch (error) {
        failed.push(year);
        logger.error('공휴일을 받지 못함', { year, error: String(error) });
      }
    }
    if (failed.length > 0) {
      throw new Error(`공휴일 동기화 실패: ${failed.join(', ')}`);
    }
  },
);

async function syncYear(year: number, serviceKey: string): Promise<void> {
  const days: HolidayDays = {};
  for (let month = 1; month <= 12; month++) {
    const response = await fetch(restDayUrl(serviceKey, year, month), {
      signal: AbortSignal.timeout(10_000),
    });
    if (!response.ok) {
      throw new HolidayApiError(
        `HTTP ${response.status} ${apiErrorMessage(await response.text())}`,
      );
    }
    Object.assign(days, holidaysFromResponse(await response.text()));
  }
  if (Object.keys(days).length === 0) {
    logger.info('아직 발표 전이라 건너뜀', { year });
    return;
  }
  const doc = getFirestore().doc(`holidays/${year}`);
  const current = (await doc.get()).get('days') as HolidayDays | undefined;
  if (sameDays(current, days)) return;
  await doc.set({ days, updatedAt: FieldValue.serverTimestamp() });
  logger.info('공휴일을 고침', { year, count: Object.keys(days).length });
}

/** 탈퇴 사유를 한 번에 지우는 문서 수. Firestore 묶음 쓰기 한도(500) 안에서 정했다. */
const deletionFeedbackBatchSize = 400;

/**
 * 매일 새벽 4시 30분(한국 시간)에 남긴 지 1년 지난 탈퇴 사유(`deletionFeedback`)를 지운다(2026-12-29).
 *
 * - 문서에 지울 때(`expireAt`)가 없어 TTL 정책을 쓸 수 없다. 넣으려면 앱과 보안 규칙을 같이 바꿔야 해서 `createdAt`으로 찾아 지운다.
 * - 실패해도 다시 시도하지 않는다. 남은 것은 다음 날 같은 조건으로 지운다.
 * - 직접 적은 이유(`detail`)는 읽지 않고(`select()`), 로그에는 건수만 남긴다.
 */
export const deleteOldDeletionFeedback = onSchedule(
  { schedule: 'every day 04:30', timeZone: 'Asia/Seoul' },
  async () => {
    const db = getFirestore();
    const old = db
      .collection('deletionFeedback')
      .where('createdAt', '<=', Timestamp.fromDate(deletionFeedbackCutoff(new Date())))
      .select()
      .limit(deletionFeedbackBatchSize);
    let count = 0;
    for (;;) {
      const { docs } = await old.get();
      if (docs.length === 0) break;
      const batch = db.batch();
      for (const doc of docs) batch.delete(doc.ref);
      await batch.commit();
      count += docs.length;
      if (docs.length < deletionFeedbackBatchSize) break;
    }
    if (count > 0) logger.info('1년 지난 탈퇴 사유를 지움', { count });
  },
);

/**
 * 혼자 쓰던 관리자가 나가 구성원이 빈 가계부를 하위 문서(설정·항목·변경 기록)까지 지운다(2026-11-10).
 *
 * - 앱은 가계부 문서를 지울 수 없다(규칙의 `allow delete: if false`). 문서만 지우면 하위 컬렉션이 남기 때문이다.
 *   대신 구성원 목록을 비우면(규칙의 `ownerClosesAlone`, 탈퇴할 때도 같다) 이 함수가 관리자 권한으로 통째로 지운다.
 * - 구성원이 빈 가계부는 규칙이 읽기·쓰기·참여를 모두 막아서, 지워지기 전에도 아무도 볼 수 없다.
 * - 그 가계부의 초대 코드도 지운다. 남은 코드로는 어차피 들어올 수 없지만(규칙), 쓸모없는 문서를 남기지 않는다.
 * - 가계부 문서는 고칠 때마다(달 더하기, 이름 바꾸기, 참여) 이 함수를 깨우지만, 구성원이 비지 않았으면 바로 끝난다.
 * - 실패하면 다시 시도한다(`retry`). 이미 지웠으면 지울 것이 없어 끝난다.
 * - 가계부 id는 만든 사람의 uid로 시작해서 로그에 남기지 않는다.
 */
export const deleteClosedLedger = onDocumentUpdated(
  { document: 'ledgers/{ledgerId}', retry: true, timeoutSeconds: 540 },
  async (event) => {
    if (!becameEmpty(event.data?.before.data(), event.data?.after.data())) return;
    const db = getFirestore();
    const ledger = db.doc(`ledgers/${event.params.ledgerId}`);
    // 다시 시도하는 사이에 이미 지웠으면 지울 것이 없다.
    if (!hasNoMembers((await ledger.get()).data())) return;
    const invites = await db.collection('invites').where('ledgerId', '==', ledger.id).get();
    await Promise.all(invites.docs.map((invite) => invite.ref.delete()));
    await db.recursiveDelete(ledger);
    logger.info('구성원이 빈 가계부를 지움', { invites: invites.size });
  },
);

/**
 * 가계부에서 나간 사람의 프로필 사진 파일을 지운다(2026-12-28). 나가기·내보내기·탈퇴·가계부 닫기가 모두 구성원 목록을 줄이므로
 * 여기 한 곳에서 처리한다. 앱이 지우면 나간 뒤에는 권한이 없고, 도중에 앱이 꺼지면 파일이 남는다.
 *
 * - 구성원이 비었거나 가계부가 이미 지워졌으면([deleteClosedLedger]가 먼저 끝난 경우) 그 가계부의 사진을 모두 지운다.
 *   전에 나간 사람이 남긴 파일까지 정리된다.
 * - 지우기 바로 전에 가계부를 다시 읽는다. 함수가 늦게 깨는 사이 그 사람이 다시 들어왔으면 지금 쓰는 사진일 수 있어 건너뛴다.
 * - 이름표의 사진 포인터는 그대로 둔다. 나간 사람의 사진은 원래 규칙이 막아 첫 글자로 보이고, 새로 들어온 사람이 자기 사진으로 바꾼다.
 * - 실패하면 다시 시도한다(`retry`). 이미 지웠으면 지울 것이 없어 끝난다.
 * - 경로에 uid와 가계부 id가 들어 있어 로그에 남기지 않는다.
 */
export const deleteLeftMemberPhotos = onDocumentUpdated(
  { document: 'ledgers/{ledgerId}', retry: true },
  async (event) => {
    const leftUids = leftUidsOf(event.data?.before.data(), event.data?.after.data());
    if (leftUids.length === 0) return;
    const { ledgerId } = event.params;
    const ledger = await getFirestore().doc(`ledgers/${ledgerId}`).get();
    const closed = !ledger.exists || hasNoMembers(ledger.data());
    const prefixes = closed
      ? [ledgerPhotoPrefix(ledgerId)]
      : leftUids
          .filter((uid) => !isMember(ledger.data(), uid))
          .flatMap((uid) => memberPhotoPrefixes(ledgerId, uid));
    const bucket = getStorage().bucket();
    await Promise.all(prefixes.map((prefix) => bucket.deleteFiles({ prefix })));
    logger.info('나간 사람의 프로필 사진을 지움', { closed, prefixes: prefixes.length });
  },
);

/**
 * 초대 코드로 상대가 들어오면, 먼저 있던 구성원(초대 코드를 만든 관리자)에게 알린다(2026-12-09). 보내는 방법은 [notify].
 *
 * - 가계부 문서를 고칠 때마다 깨지만, 구성원이 한 명 늘지 않았으면 바로 끝난다.
 * - 이름은 로그인 계정의 닉네임을 쓴다. 들어온 직후의 이름표는 아직 기본값('상대')이거나 전에 나간 사람의 이름이다.
 * - 다시 시도하지 않는다. 한 번 못 받아도 앱을 열면 상대가 보인다.
 */
export const notifyMemberJoined = onDocumentUpdated(
  { document: 'ledgers/{ledgerId}' },
  async (event) => {
    const join = joinOf(event.data?.before.data(), event.data?.after.data());
    if (join === null) return;
    const memberName = await readNickname(
      async () => (await getAuth().getUser(join.joinedUid)).displayName,
    );
    for (const uid of join.recipientUids) {
      await notify({
        uid,
        type: 'memberJoined',
        memberName,
        ledgerId: event.params.ledgerId,
        eventId: event.id,
      });
    }
  },
);

/**
 * 상대가 나가면 남은 사람에게 알린다(2026-12-24). 관리자가 나가며 넘겨받았으면 관리자가 됐다고 알린다.
 *
 * - 가계부 문서를 고칠 때마다 깨지만, 구성원이 한 명 줄지 않았거나 아무도 남지 않았으면 바로 끝난다.
 * - 이름은 나간 사람이 앉아 있던 이름표에서 읽는다. 나가도 이름표는 남고, 탈퇴했으면 로그인 계정은 이미 없을 수 있다.
 * - 다시 시도하지 않는다([notifyMemberJoined]와 같다).
 */
export const notifyMemberLeft = onDocumentUpdated(
  { document: 'ledgers/{ledgerId}' },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    const notices = leaveNoticesOf(before, after);
    if (notices.length === 0) return;
    const { ledgerId } = event.params;
    const [leftUid] = leftUidsOf(before, after);
    const slot = leftUid === undefined ? null : slotOf(before, leftUid);
    const memberName =
      slot === null
        ? null
        : await readNickname(async () =>
            (await getFirestore().doc(`ledgers/${ledgerId}/members/${slot}`).get()).get('name'),
          );
    for (const { uid, type } of notices) {
      await notify({ uid, type, memberName, ledgerId, eventId: event.id });
    }
  },
);

/**
 * [read]로 상대의 닉네임을 읽는다. 읽지 못하거나 쓸 수 없는 이름이면 null이고, 알림은 '상대'로 보낸다.
 * 이름 때문에 알림이 빠지지 않게 실패를 넘어간다. 오류 글에는 uid가 들어 있을 수 있어 코드만 로그에 남긴다.
 */
async function readNickname(read: () => Promise<unknown>): Promise<string | null> {
  try {
    return nicknameOf(await read());
  } catch (error) {
    const code = error instanceof Error && 'code' in error ? String(error.code) : 'unknown';
    logger.warn('상대 닉네임을 읽지 못해 이름 없이 알림', { code });
    return null;
  }
}

/**
 * [uid]의 알림 내역(`users/{uid}/notifications`)에 [type] 알림을 남기고, 그 사람의 기기에 푸시를 보낸다.
 *
 * - 내역을 먼저 남긴다. 토큰이 없어도(알림을 켜지 않은 사람) 앱의 알림 화면에서 볼 수 있다.
 * - 받는 사람이 **지금** 그 가계부의 구성원일 때만 남기고 보낸다. 함수는 가계부가 바뀐 뒤 늦게 깰 수 있어, 그사이 나가거나 탈퇴했을 수 있다.
 *   탈퇴는 가계부에서 나간 다음 알림 내역을 지운다. 구성원인지를 같은 트랜잭션에서 읽으므로, 나가기 전에 만든 것은 그때 지워지고
 *   나간 뒤에는 만들어지지 않아 지워진 계정의 알림 내역이 남지 않는다.
 * - 문서 id가 [eventId]라서 같은 이벤트가 두 번 와도 한 번만 남는다. 이미 있으면 푸시도 다시 보내지 않는다.
 * - 트랜잭션 함수는 다시 실행될 수 있어 그 안에서 보내지 않고, 끝난 뒤 한 번만 보낸다.
 * - 토큰은 `users/{uid}.fcmTokens`에 있다. FCM이 등록되지 않은 토큰이라고 하면(앱을 지웠거나 로그아웃한 기기) 지운다.
 * - uid·닉네임·토큰·가계부 id는 로그에 남기지 않는다.
 */
async function notify({
  uid,
  type,
  memberName,
  ledgerId,
  eventId,
}: {
  uid: string;
  type: NotificationType;
  memberName: string | null;
  ledgerId: string;
  eventId: string;
}): Promise<void> {
  const db = getFirestore();
  const ledger = db.doc(`ledgers/${ledgerId}`);
  const user = db.doc(`users/${uid}`);
  const notification = user.collection('notifications').doc(eventId);
  const data = notificationData({ type, ledgerId, memberName, at: new Date() });
  const outcome = await db.runTransaction(async (transaction) => {
    const [ledgerNow, existing] = await Promise.all([
      transaction.get(ledger),
      transaction.get(notification),
    ]);
    if (!isMember(ledgerNow.data(), uid)) return 'notMember';
    if (existing.exists) return 'alreadySaved';
    transaction.create(notification, data);
    return 'saved';
  });
  if (outcome === 'notMember') {
    logger.info('받는 사람이 이제 구성원이 아니라 건너뜀', { type });
    return;
  }
  if (outcome === 'alreadySaved') {
    logger.info('이미 남긴 알림이라 건너뜀', { type });
    return;
  }
  const tokens = tokensOf((await user.get()).data());
  if (tokens.length === 0) {
    logger.info('알림을 남김', { type, sent: 0, stale: 0 });
    return;
  }
  const response = await getMessaging().sendEachForMulticast({
    tokens,
    notification: pushNotificationOf(type, memberName),
    // iOS는 소리를 따로 적어야 울린다. Android는 기본 채널이 소리를 낸다.
    apns: { payload: { aps: { sound: 'default' } } },
  });
  const stale = staleTokens(tokens, response.responses);
  if (stale.length > 0) {
    await user.update({ fcmTokens: FieldValue.arrayRemove(...stale) });
  }
  logger.info('알림을 남기고 보냄', { type, sent: response.successCount, stale: stale.length });
}
