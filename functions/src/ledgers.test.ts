import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import {
  becameEmpty,
  hasNoMembers,
  isMember,
  joinOf,
  leaveNoticesOf,
  leftUidsOf,
  slotOf,
} from './ledgers.js';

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

describe('isMember', () => {
  test('지금 구성원 목록에 있을 때만 true', () => {
    assert.equal(isMember({ memberUids: ['owner', 'partner'] }, 'partner'), true);
    // 알림을 보내기 전에 나갔거나 탈퇴했다. 관리자 칸에 옛 uid가 남아 있어도 구성원이 아니다.
    assert.equal(isMember({ memberUids: ['owner'] }, 'partner'), false);
    assert.equal(isMember({ ownerUid: 'owner', memberUids: [] }, 'owner'), false);
  });

  test('가계부가 지워졌거나 구성원 목록이 없으면 false', () => {
    assert.equal(isMember(undefined, 'owner'), false);
    assert.equal(isMember({}, 'owner'), false);
    assert.equal(isMember({ memberUids: 'owner' }, 'owner'), false);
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

describe('leaveNoticesOf', () => {
  const both = { ownerUid: 'owner', memberUids: ['owner', 'partner'] };

  test('초대로 들어온 사람이 나가면 남은 관리자에게 상대가 나갔다고 알린다', () => {
    assert.deepEqual(leaveNoticesOf(both, { ownerUid: 'owner', memberUids: ['owner'] }), [
      { uid: 'owner', type: 'memberLeft' },
    ]);
  });

  test('관리자가 나가며 넘겨 남은 사람이 관리자가 됐으면 관리자가 됐다고 알린다', () => {
    assert.deepEqual(leaveNoticesOf(both, { ownerUid: 'partner', memberUids: ['partner'] }), [
      { uid: 'partner', type: 'becameOwner' },
    ]);
  });

  test('혼자 쓰던 관리자가 나가 구성원이 비면 보내지 않는다', () => {
    assert.deepEqual(
      leaveNoticesOf({ ownerUid: 'owner', memberUids: ['owner'] }, { ownerUid: 'owner', memberUids: [] }),
      [],
    );
  });

  test('들어오기·이름 바꾸기처럼 구성원이 줄지 않으면 보내지 않는다', () => {
    assert.deepEqual(leaveNoticesOf({ ownerUid: 'owner', memberUids: ['owner'] }, both), []);
    assert.deepEqual(leaveNoticesOf(both, { ...both, name: '새 이름' }), []);
  });

  test('한 번에 두 명이 줄거나 남은 사람이 다른 사람으로 바뀌었으면 보내지 않는다', () => {
    const three = { ownerUid: 'owner', memberUids: ['owner', 'partner', 'third'] };
    assert.deepEqual(leaveNoticesOf(three, { ownerUid: 'owner', memberUids: ['owner'] }), []);
    assert.deepEqual(leaveNoticesOf(both, { ownerUid: 'other', memberUids: ['other'] }), []);
  });

  test('문서나 구성원 목록이 없으면 보내지 않는다', () => {
    assert.deepEqual(leaveNoticesOf(undefined, { ownerUid: 'owner', memberUids: ['owner'] }), []);
    assert.deepEqual(leaveNoticesOf(both, undefined), []);
    assert.deepEqual(leaveNoticesOf(both, { ownerUid: 'owner' }), []);
  });
});

describe('leftUidsOf', () => {
  test('나가기·내보내기·관리자 넘기기에서 빠진 사람을 돌려준다', () => {
    assert.deepEqual(leftUidsOf({ memberUids: ['owner', 'partner'] }, { memberUids: ['owner'] }), ['partner']);
    assert.deepEqual(leftUidsOf({ memberUids: ['owner', 'partner'] }, { memberUids: ['partner'] }), ['owner']);
  });

  test('혼자 쓰던 관리자가 나가 구성원이 비어도 돌려준다', () => {
    assert.deepEqual(leftUidsOf({ memberUids: ['owner'] }, { ownerUid: 'owner', memberUids: [] }), ['owner']);
  });

  test('들어오기·이름 바꾸기처럼 빠진 사람이 없으면 빈 목록', () => {
    assert.deepEqual(leftUidsOf({ memberUids: ['owner'] }, { memberUids: ['owner', 'partner'] }), []);
    assert.deepEqual(leftUidsOf({ memberUids: ['owner'] }, { memberUids: ['owner'], name: '새 이름' }), []);
  });

  test('문서나 구성원 목록이 없으면 누가 나갔는지 알 수 없어 빈 목록', () => {
    assert.deepEqual(leftUidsOf(undefined, { memberUids: [] }), []);
    assert.deepEqual(leftUidsOf({ memberUids: ['owner'] }, undefined), []);
    assert.deepEqual(leftUidsOf({ memberUids: ['owner'] }, {}), []);
  });
});

describe('slotOf', () => {
  const both = { ownerUid: 'a', memberUids: ['a', 'b'] };

  test('관리자는 owner, 초대로 들어온 사람은 partner 자리다', () => {
    assert.equal(slotOf(both, 'a'), 'owner');
    assert.equal(slotOf(both, 'b'), 'partner');
  });

  test('관리자를 넘겨받아 관리자가 partner 자리에 있으면 다른 사람이 owner 자리다', () => {
    assert.equal(slotOf({ ...both, ownerSlot: 'partner' }, 'a'), 'partner');
    assert.equal(slotOf({ ...both, ownerSlot: 'partner' }, 'b'), 'owner');
  });

  test('구성원이 아니거나 문서가 없으면 null', () => {
    assert.equal(slotOf(both, 'c'), null);
    assert.equal(slotOf(undefined, 'a'), null);
  });
});
