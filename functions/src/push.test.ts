import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { nicknameOf, notificationData, pushNotificationOf, staleTokens, tokensOf } from './push.js';

describe('pushNotificationOf', () => {
  const title = '심플 공유 가계부';

  test('종류마다 상대의 닉네임을 넣은 문구를 보낸다', () => {
    assert.deepEqual(pushNotificationOf('memberJoined', '하늘'), { title, body: '하늘님이 가계부에 들어왔어요.' });
    assert.deepEqual(pushNotificationOf('memberLeft', '하늘'), { title, body: '하늘님이 가계부에서 나갔어요.' });
    assert.deepEqual(pushNotificationOf('becameOwner', '하늘'), { title, body: '하늘님이 나가서 관리자가 됐어요.' });
  });

  test("닉네임을 모르면 '상대'로 보낸다", () => {
    assert.deepEqual(pushNotificationOf('memberJoined', null), { title, body: '상대가 가계부에 들어왔어요.' });
    assert.deepEqual(pushNotificationOf('memberLeft', null), { title, body: '상대가 가계부에서 나갔어요.' });
    assert.deepEqual(pushNotificationOf('becameOwner', null), { title, body: '상대가 나가서 관리자가 됐어요.' });
  });

  test("이미 '님'으로 끝나는 닉네임에는 한 번 더 붙이지 않는다", () => {
    assert.equal(pushNotificationOf('memberLeft', '달님').body, '달님이 가계부에서 나갔어요.');
  });
});

describe('nicknameOf', () => {
  test('앞뒤 공백을 빼고 10자까지만 쓴다. 이모지는 반으로 가르지 않는다', () => {
    assert.equal(nicknameOf(' 하늘 '), '하늘');
    assert.equal(nicknameOf('가나다라마바사아자차카'), '가나다라마바사아자차');
    assert.equal(nicknameOf('가나다라마바사아자😀'), '가나다라마바사아자');
  });

  test("비었거나 문자열이 아니거나 기본값('상대')이면 null", () => {
    for (const value of ['', '  ', '상대', ' 상대 ', undefined, null, 3]) assert.equal(nicknameOf(value), null);
  });
});

describe('notificationData', () => {
  const at = new Date('2026-10-15T00:00:00Z');
  const expireAt = new Date('2027-01-13T00:00:00Z');

  test('종류·가계부·상대 닉네임·보낸 때와 90일 뒤 지울 때만 적는다', () => {
    assert.deepEqual(notificationData({ type: 'memberLeft', ledgerId: 'ledger-1', memberName: '하늘', at }), {
      type: 'memberLeft',
      ledgerId: 'ledger-1',
      memberName: '하늘',
      at,
      expireAt,
    });
  });

  test('닉네임을 모르면 필드를 넣지 않는다', () => {
    assert.deepEqual(notificationData({ type: 'memberLeft', ledgerId: 'ledger-1', memberName: null, at }), {
      type: 'memberLeft',
      ledgerId: 'ledger-1',
      at,
      expireAt,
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
