import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { ledgerPhotoPrefix, memberPhotoPrefixes } from './photos.js';

describe('memberPhotoPrefixes', () => {
  test('앱이 올리는 경로와 같은 두 자리의 폴더를 돌려준다', () => {
    assert.deepEqual(memberPhotoPrefixes('ledger1', 'user1'), [
      'ledger-profile-images/ledger1/owner/user1/',
      'ledger-profile-images/ledger1/partner/user1/',
    ]);
  });

  test("'/'로 끝나 이 id로 시작하는 다른 사람의 파일은 걸리지 않는다", () => {
    const other = 'ledger-profile-images/ledger1/owner/user12/0/avatar.png';
    assert.equal(
      memberPhotoPrefixes('ledger1', 'user1').some((prefix) => other.startsWith(prefix)),
      false,
    );
  });

  test("비었거나 '/'가 든 id는 받지 않는다", () => {
    assert.throws(() => memberPhotoPrefixes('ledger1', ''));
    assert.throws(() => memberPhotoPrefixes('', 'user1'));
    assert.throws(() => memberPhotoPrefixes('ledger1', 'a/b'));
  });
});

describe('ledgerPhotoPrefix', () => {
  test("가계부 폴더 하나를 '/'로 끝나게 돌려준다", () => {
    assert.equal(ledgerPhotoPrefix('ledger1'), 'ledger-profile-images/ledger1/');
  });

  test("비었거나 '/'가 든 id는 받지 않는다", () => {
    assert.throws(() => ledgerPhotoPrefix(''));
    assert.throws(() => ledgerPhotoPrefix('a/b'));
  });
});
