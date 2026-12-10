import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { joinNotification, staleTokens, tokensOf } from './push.js';

describe('joinNotification', () => {
  test('잠금 화면에 보이는 문구에 사용자 입력값 자리가 없다', () => {
    assert.deepEqual(joinNotification, {
      title: '심플 공유 가계부',
      body: '상대가 가계부에 들어왔어요.',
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
