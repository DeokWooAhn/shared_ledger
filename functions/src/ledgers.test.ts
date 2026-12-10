import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { becameEmpty, hasNoMembers, joinOf } from './ledgers.js';

describe('becameEmpty', () => {
  test('혼자 쓰던 관리자가 나가 구성원이 비면 true', () => {
    assert.equal(becameEmpty({ memberUids: ['owner'] }, { memberUids: [] }), true);
  });

  test('관리자를 넘기거나 상대가 나가 한 명이 남으면 false', () => {
    assert.equal(becameEmpty({ memberUids: ['owner', 'partner'] }, { memberUids: ['partner'] }), false);
    assert.equal(becameEmpty({ memberUids: ['owner', 'partner'] }, { memberUids: ['owner'] }), false);
  });

  test('이름 바꾸기처럼 구성원이 그대로면 false', () => {
    assert.equal(becameEmpty({ memberUids: ['owner'] }, { memberUids: ['owner'] }), false);
  });

  test('이미 비어 있던 가계부를 다시 고쳤거나 목록이 없으면 false', () => {
    assert.equal(becameEmpty({ memberUids: [] }, { memberUids: [] }), false);
    assert.equal(becameEmpty(undefined, { memberUids: [] }), false);
    assert.equal(becameEmpty({ memberUids: ['owner'] }, {}), false);
    assert.equal(becameEmpty({ memberUids: ['owner'] }, undefined), false);
  });
});

describe('hasNoMembers', () => {
  test('구성원 목록이 비어 있을 때만 true', () => {
    assert.equal(hasNoMembers({ memberUids: [] }), true);
    assert.equal(hasNoMembers({ memberUids: ['owner'] }), false);
    // 문서가 이미 지워졌거나 목록이 없으면 지울 것이 없다.
    assert.equal(hasNoMembers(undefined), false);
    assert.equal(hasNoMembers({}), false);
  });
});

describe('joinOf', () => {
  test('혼자인 가계부에 한 명이 들어오면 들어온 사람과 관리자를 돌려준다', () => {
    assert.deepEqual(joinOf({ memberUids: ['owner'] }, { memberUids: ['owner', 'partner'] }), {
      joinedUid: 'partner',
      recipientUids: ['owner'],
    });
  });

  test('나가기·관리자 넘기기·이름 바꾸기처럼 구성원이 늘지 않으면 null', () => {
    assert.equal(joinOf({ memberUids: ['owner', 'partner'] }, { memberUids: ['owner'] }), null);
    assert.equal(joinOf({ memberUids: ['owner', 'partner'] }, { memberUids: ['partner'] }), null);
    assert.equal(joinOf({ memberUids: ['owner'] }, { memberUids: ['owner'] }), null);
  });

  test('한 명이 나가고 다른 사람이 들어온 것처럼 앞의 구성원이 바뀌었으면 null', () => {
    assert.equal(joinOf({ memberUids: ['owner'] }, { memberUids: ['other', 'partner'] }), null);
  });

  test('알릴 사람이 없거나 목록이 없으면 null', () => {
    assert.equal(joinOf({ memberUids: [] }, { memberUids: ['partner'] }), null);
    assert.equal(joinOf(undefined, { memberUids: ['owner', 'partner'] }), null);
    assert.equal(joinOf({ memberUids: ['owner'] }, undefined), null);
    assert.equal(joinOf({ memberUids: ['owner'] }, {}), null);
  });
});
