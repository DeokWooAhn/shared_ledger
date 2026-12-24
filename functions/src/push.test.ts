import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { notificationData, pushNotificationOf, staleTokens, tokensOf } from './push.js';

describe('pushNotificationOf', () => {
  test('종류마다 정해진 문구를 보낸다. 잠금 화면에 보이므로 사용자 입력값 자리가 없다', () => {
    const title = '심플 공유 가계부';
    assert.deepEqual(pushNotificationOf('memberJoined'), { title, body: '상대가 가계부에 들어왔어요.' });
    assert.deepEqual(pushNotificationOf('memberLeft'), { title, body: '상대가 가계부에서 나갔어요.' });
    assert.deepEqual(pushNotificationOf('becameOwner'), { title, body: '상대가 나가서 관리자가 됐어요.' });
  });
});

describe('notificationData', () => {
  test('종류·가계부·보낸 때와 90일 뒤 지울 때만 적는다', () => {
    const at = new Date('2026-10-15T00:00:00Z');
    assert.deepEqual(notificationData({ type: 'memberLeft', ledgerId: 'ledger-1', at }), {
      type: 'memberLeft',
      ledgerId: 'ledger-1',
      at,
      expireAt: new Date('2027-01-13T00:00:00Z'),
    });
  });
});

describe('tokensOf', () => {
  test('문자열 토큰만 꺼낸다', () => {
    assert.deepEqual(tokensOf({ fcmTokens: ['token-a', 3, null, 'token-b'] }), ['token-a', 'token-b']);
  });

  test('문서나 목록이 없으면 빈 목록', () => {
    assert.deepEqual(tokensOf(undefined), []);
    assert.deepEqual(tokensOf({}), []);
    assert.deepEqual(tokensOf({ fcmTokens: 'token-a' }), []);
  });
});

describe('staleTokens', () => {
  test('FCM이 등록되지 않았거나 잘못됐다고 한 토큰만 고른다', () => {
    const tokens = ['ok', 'gone', 'bad', 'busy'];
    const results = [
      { success: true },
      { success: false, error: { code: 'messaging/registration-token-not-registered' } },
      { success: false, error: { code: 'messaging/invalid-registration-token' } },
      // 잠깐 실패한 것은 다음에 다시 보낸다.
      { success: false, error: { code: 'messaging/internal-error' } },
    ];
    assert.deepEqual(staleTokens(tokens, results), ['gone', 'bad']);
  });

  test('모두 보냈으면 지울 것이 없다', () => {
    assert.deepEqual(staleTokens(['a', 'b'], [{ success: true }, { success: true }]), []);
  });
});
