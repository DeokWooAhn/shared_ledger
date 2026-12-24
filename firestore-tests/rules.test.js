// Firestore 보안 규칙 테스트. 에뮬레이터에서만 돈다 (demo- 프로젝트라 실제 프로젝트에 닿지 않음).
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';

const OWNER = 'owner-uid';
const EDITOR = 'editor-uid';
const VIEWER = 'viewer-uid';
const OUTSIDER = 'outsider-uid';
const NEWCOMER = 'newcomer-uid';

// 한 가계부에는 두 명까지 들어온다.
const LEDGER = 'ledger-1'; // 관리자 + 편집자 (가득 참)
const VIEWER_LEDGER = 'ledger-viewer'; // 관리자 + 보기 전용
const SOLO_LEDGER = 'ledger-solo'; // 관리자 혼자
const OTHER_LEDGER = 'ledger-2'; // OUTSIDER 혼자
const MONTH = '2026-10';
const DAY = 24 * 60 * 60 * 1000;

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-shared-ledger',
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await seed(async (db) => {
    await setDoc(ledgerRef(db), ledgerData(OWNER, { [EDITOR]: 'editor' }));
    await setDoc(ledgerRef(db, VIEWER_LEDGER), ledgerData(OWNER, { [VIEWER]: 'viewer' }));
    await setDoc(ledgerRef(db, SOLO_LEDGER), ledgerData(OWNER, {}));
    await setDoc(ledgerRef(db, OTHER_LEDGER), ledgerData(OUTSIDER, {}));
  });
});

function firestoreAs(uid) {
  const context = uid ? env.authenticatedContext(uid) : env.unauthenticatedContext();
  return context.firestore();
}

function seed(callback) {
  return env.withSecurityRulesDisabled((context) => callback(context.firestore()));
}

function ledgerRef(db, id = LEDGER) {
  return doc(db, 'ledgers', id);
}

// 앱이 새 가계부에 쓰는 ID 모양(newLedgerId): uid + '_' + 자동 ID 20자.
function ownLedgerId(uid, tag) {
  return `${uid}_${tag.padEnd(20, '0')}`;
}

function ledgerData(ownerUid, roles, name = '우리 가계부') {
  return {
    name,
    ownerUid,
    roles,
    memberUids: [ownerUid, ...Object.keys(roles)],
    createdAt: Timestamp.fromMillis(0),
    updatedAt: Timestamp.fromMillis(0),
  };
}

function newLedger(ownerUid, fields = {}) {
  return {
    name: '새 가계부',
    ownerUid,
    roles: {},
    memberUids: [ownerUid],
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...fields,
  };
}

function entryRef(db, { type = 'extras', id = 'entry-1', month = MONTH, ledger = LEDGER } = {}) {
  return doc(db, 'ledgers', ledger, 'months', month, type, id);
}

// 종류마다 앱이 쓰는 필드(docs/firestore.md의 항목 표). 날짜·메모는 선택이라 뺐다.
const ENTRY_FIELDS = {
  incomes: { memberId: 'owner', title: '용돈', amount: 100000 },
  fixedIncomes: { memberId: 'owner', title: '월급', amount: 3000000, dueOn: '2026-10-25' },
  planned: { memberId: 'owner', title: '관리비', categoryId: 'c1', paymentMethodId: 'p1', amount: 200000 },
  extras: { memberId: 'owner', title: '장보기', paymentMethodId: 'card', amount: 10000 },
  cardBills: { memberId: 'owner', cardId: 'card', amount: 500000 },
};

function newEntryOf(type, uid, fields = {}) {
  return {
    ...ENTRY_FIELDS[type],
    createdBy: uid,
    updatedBy: uid,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    ...fields,
  };
}

// 추가지출 한 건.
function newEntry(uid, fields = {}) {
  return newEntryOf('extras', uid, fields);
}

function seedEntry({ ledger = LEDGER, ...fields } = {}) {
  return seed((db) =>
    setDoc(entryRef(db, { ledger }), {
      ...newEntry(OWNER),
      createdAt: Timestamp.fromMillis(1000),
      updatedAt: Timestamp.fromMillis(1000),
      ...fields,
    }),
  );
}

function activityRef(db, { id = 'log-1', ledger = LEDGER } = {}) {
  return doc(db, 'ledgers', ledger, 'activity', id);
}

// 앱의 newActivityData(lib/core/data/activity_repository.dart)와 같은 필드. 1년 뒤 TTL 정책이 지운다.
function newActivity(uid, fields = {}) {
  return {
    actorUid: uid,
    at: serverTimestamp(),
    action: 'entry.create',
    summary: "10월 추가지출 '장보기' 10,000원",
    expireAt: Timestamp.fromMillis(Date.now() + 365 * DAY),
    ...fields,
  };
}

function inviteRef(db, code) {
  return doc(db, 'invites', code);
}

// 참여 테스트용 초대. 기본은 자리가 남은 OTHER_LEDGER.
function seedInvite(code, fields = {}) {
  return seed((db) =>
    setDoc(inviteRef(db, code), {
      ledgerId: OTHER_LEDGER,
      role: 'editor',
      createdBy: OUTSIDER,
      createdAt: Timestamp.now(),
      expiresAt: Timestamp.fromMillis(Date.now() + 3 * DAY),
      ...fields,
    }),
  );
}

// 관리자가 나가며 [heir]에게 관리자를 넘기는 값. [ownerSlot]은 새 관리자가 앉은 이름표 자리다.
function handOver(heir, ownerSlot) {
  return {
    ownerUid: heir,
    roles: {},
    memberUids: [heir],
    ownerSlot,
    updatedAt: serverTimestamp(),
  };
}

// 혼자 쓰던 관리자가 나가는 값. 구성원을 비우면 함수가 가계부를 지운다.
function closeAlone() {
  return { memberUids: [], updatedAt: serverTimestamp() };
}

function joinUpdate(uid, role, code) {
  return {
    [`roles.${uid}`]: role,
    memberUids: arrayUnion(uid),
    inviteCode: code,
    updatedAt: serverTimestamp(),
  };
}

describe('가계부 만들기와 읽기', () => {
  test('로그인하면 자기를 관리자로 하는 가계부를 만들 수 있다', async () => {
    await assertSucceeds(setDoc(ledgerRef(firestoreAs(NEWCOMER), ownLedgerId(NEWCOMER, 'ledger1')), newLedger(NEWCOMER)));
  });

  test('다른 사람을 관리자로 하거나 구성원을 미리 넣어서 만들 수 없다', async () => {
    const db = firestoreAs(NEWCOMER);
    await assertFails(
      setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'a')), newLedger(NEWCOMER, { ownerUid: OUTSIDER, memberUids: [OUTSIDER] })),
    );
    await assertFails(
      setDoc(
        ledgerRef(db, ownLedgerId(NEWCOMER, 'b')),
        newLedger(NEWCOMER, { roles: { [OUTSIDER]: 'editor' }, memberUids: [NEWCOMER, OUTSIDER] }),
      ),
    );
  });

  test('한 달의 시작일(monthStartDay)은 없거나 2~28 정수로만 만든다', async () => {
    // 앱의 newLedgerData는 달력대로(1)면 쓰지 않고, 월급날부터면 2~28을 쓴다(2026-12-15).
    const db = firestoreAs(NEWCOMER);
    await assertSucceeds(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'payday2')), newLedger(NEWCOMER, { monthStartDay: 2 })));
    await assertSucceeds(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'payday28')), newLedger(NEWCOMER, { monthStartDay: 28 })));
    for (const [tag, monthStartDay] of [
      ['zero', 0],
      ['over', 29],
      ['text', '25'],
      ['half', 25.5],
    ]) {
      await assertFails(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, tag)), newLedger(NEWCOMER, { monthStartDay })));
    }
  });

  test('로그인하지 않으면 가계부를 만들 수 없다', async () => {
    await assertFails(setDoc(ledgerRef(firestoreAs(null), 'anon_ledger'), newLedger('anon')));
  });

  test('구성원은 가계부를 읽을 수 있고, 구성원이 아니면 읽을 수 없다', async () => {
    for (const uid of [OWNER, EDITOR]) {
      await assertSucceeds(getDoc(ledgerRef(firestoreAs(uid))));
    }
    await assertFails(getDoc(ledgerRef(firestoreAs(OUTSIDER))));
  });

  test('내가 속한 가계부만 목록으로 조회할 수 있다', async () => {
    const db = firestoreAs(EDITOR);
    const mine = await assertSucceeds(
      getDocs(query(collection(db, 'ledgers'), where('memberUids', 'array-contains', EDITOR))),
    );
    if (mine.size !== 1) throw new Error(`가계부 1개를 기대했지만 ${mine.size}개`);
    await assertFails(getDocs(collection(db, 'ledgers')));
  });
});

describe('구성원 관리', () => {
  test('관리자는 이름과 역할을 바꾸고 구성원을 내보낼 수 있다', async () => {
    const db = firestoreAs(OWNER);
    await assertSucceeds(
      updateDoc(ledgerRef(db), {
        name: '새 이름',
        [`roles.${EDITOR}`]: 'viewer',
        updatedAt: serverTimestamp(),
      }),
    );
    await assertSucceeds(
      updateDoc(ledgerRef(db), {
        [`roles.${EDITOR}`]: deleteField(),
        memberUids: arrayRemove(EDITOR),
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('관리자도 자리가 남은 가계부에 구성원을 직접 추가할 수 없다 (초대로만)', async () => {
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(OWNER), SOLO_LEDGER), {
        [`roles.${NEWCOMER}`]: 'editor',
        memberUids: arrayUnion(NEWCOMER),
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('관리자를 늘리거나 관리자를 바꿀 수 없다', async () => {
    const db = firestoreAs(OWNER);
    await assertFails(
      updateDoc(ledgerRef(db), { [`roles.${EDITOR}`]: 'owner', updatedAt: serverTimestamp() }),
    );
    await assertFails(updateDoc(ledgerRef(db), { ownerUid: EDITOR, updatedAt: serverTimestamp() }));
  });

  test('편집자는 이름을, 보기 전용은 자기 역할을 바꿀 수 없다', async () => {
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(EDITOR)), { name: '바꾼 이름', updatedAt: serverTimestamp() }),
    );
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(VIEWER), VIEWER_LEDGER), {
        [`roles.${VIEWER}`]: 'editor',
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('편집자와 보기 전용은 스스로 가계부에서 나갈 수 있다', async () => {
    for (const [uid, ledger] of [
      [EDITOR, LEDGER],
      [VIEWER, VIEWER_LEDGER],
    ]) {
      await assertSucceeds(
        updateDoc(ledgerRef(firestoreAs(uid), ledger), {
          [`roles.${uid}`]: deleteField(),
          memberUids: arrayRemove(uid),
          updatedAt: serverTimestamp(),
        }),
      );
    }
  });

  test('관리자가 나가면 남은 사람에게 관리자를 넘기고, 새 관리자의 이름표 자리를 적는다', async () => {
    // 앱의 ledgerLeaveUpdate(lib/data/ledger/firestore_ledger_repository.dart)와 같은 필드다.
    for (const [ledger, heir] of [
      [LEDGER, EDITOR],
      [VIEWER_LEDGER, VIEWER],
    ]) {
      await assertSucceeds(updateDoc(ledgerRef(firestoreAs(OWNER), ledger), handOver(heir, 'partner')));
    }
    const after = await getDoc(ledgerRef(firestoreAs(VIEWER), VIEWER_LEDGER));
    if (after.get('ownerUid') !== VIEWER) throw new Error('보기 전용이던 사람이 관리자가 돼야 한다');
    // 나간 사람은 더 읽을 수 없다.
    await assertFails(getDoc(ledgerRef(firestoreAs(OWNER), VIEWER_LEDGER)));
  });

  test('넘겨받은 관리자가 다시 넘길 때는 관리자 자리가 처음 자리(owner)로 돌아간다', async () => {
    await seed((db) =>
      setDoc(ledgerRef(db), { ...ledgerData(EDITOR, { [OWNER]: 'editor' }), ownerSlot: 'partner' }),
    );
    await assertFails(updateDoc(ledgerRef(firestoreAs(EDITOR)), handOver(OWNER, 'partner')));
    await assertSucceeds(updateDoc(ledgerRef(firestoreAs(EDITOR)), handOver(OWNER, 'owner')));
  });

  test('관리자를 넘길 때 남은 구성원이 아닌 사람에게 주거나, 자리를 틀리게 적거나, 다른 칸을 같이 바꿀 수 없다', async () => {
    const db = firestoreAs(OWNER);
    await assertFails(updateDoc(ledgerRef(db), handOver(OUTSIDER, 'partner')));
    await assertFails(updateDoc(ledgerRef(db), handOver(EDITOR, 'owner')));
    await assertFails(updateDoc(ledgerRef(db), { ...handOver(EDITOR, 'partner'), ownerSlot: deleteField() }));
    await assertFails(updateDoc(ledgerRef(db), { ...handOver(EDITOR, 'partner'), name: '바꾼 이름' }));
    // 넘기면서 내가 남을 수는 없다.
    await assertFails(
      updateDoc(ledgerRef(db), { ...handOver(EDITOR, 'partner'), memberUids: [EDITOR, OWNER] }),
    );
  });

  test('편집자는 관리자를 가져갈 수 없다', async () => {
    await assertFails(updateDoc(ledgerRef(firestoreAs(EDITOR)), handOver(EDITOR, 'partner')));
  });

  test('혼자 쓰던 관리자가 나가면 구성원이 비고, 그 뒤로는 아무도 읽거나 쓰거나 들어올 수 없다', async () => {
    const db = firestoreAs(OWNER);
    // 상대가 있으면 비울 수 없다(넘겨야 한다).
    await assertFails(updateDoc(ledgerRef(db), closeAlone()));
    await assertFails(updateDoc(ledgerRef(firestoreAs(OUTSIDER), SOLO_LEDGER), closeAlone()));
    await seedInvite('CLOSED0001', { ledgerId: SOLO_LEDGER, createdBy: OWNER });
    await assertSucceeds(updateDoc(ledgerRef(db, SOLO_LEDGER), closeAlone()));

    await assertFails(getDoc(ledgerRef(db, SOLO_LEDGER)));
    await assertFails(setDoc(entryRef(db, { ledger: SOLO_LEDGER }), newEntry(OWNER)));
    // 옛 관리자가 자기를 다시 넣거나, 이름을 바꾸거나, 초대 코드를 만들 수 없다.
    await assertFails(
      updateDoc(ledgerRef(db, SOLO_LEDGER), { memberUids: [OWNER], updatedAt: serverTimestamp() }),
    );
    await assertFails(
      updateDoc(ledgerRef(db, SOLO_LEDGER), { name: '되살리기', updatedAt: serverTimestamp() }),
    );
    await assertFails(
      setDoc(inviteRef(db, 'CLOSED0002'), {
        ledgerId: SOLO_LEDGER,
        role: 'editor',
        createdBy: OWNER,
        createdAt: serverTimestamp(),
        expiresAt: Timestamp.fromMillis(Date.now() + 3 * DAY),
      }),
    );
    // 나가기 전에 만든 초대 코드가 남아 있어도 들어올 수 없다.
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(NEWCOMER), SOLO_LEDGER), joinUpdate(NEWCOMER, 'editor', 'CLOSED0001')),
    );
  });

  test('혼자 나갈 때 다른 칸을 같이 바꿀 수 없다', async () => {
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(OWNER), SOLO_LEDGER), { ...closeAlone(), name: '마지막 이름' }),
    );
  });

  // 앱의 ledgerRenameUpdate(lib/core/data/ledger_repository.dart)와 같은 필드로 바꾼다.
  test('가계부 이름을 바꿀 때도 1~40자다', async () => {
    const rename = (name) => updateDoc(ledgerRef(firestoreAs(OWNER)), { name, updatedAt: serverTimestamp() });
    await assertSucceeds(rename('가'.repeat(40)));
    await assertFails(rename('가'.repeat(41)));
    await assertFails(rename(''));
  });

  // 가계부 문서만 지우면 하위 내역이 남아, 같은 ID로 새로 만든 사람이 읽을 수 있었다.
  test('관리자도 가계부 문서를 지울 수 없다', async () => {
    await assertFails(deleteDoc(ledgerRef(firestoreAs(EDITOR))));
    await assertFails(deleteDoc(ledgerRef(firestoreAs(OWNER))));
  });

  test('만든 사람 uid로 시작하는 ID(uid_무작위)로만 가계부를 만들 수 있다', async () => {
    const db = firestoreAs(NEWCOMER);
    await assertFails(setDoc(ledgerRef(db, 'aB3dE5gH7jK9mN1pQ3sT'), newLedger(NEWCOMER)));
    await assertFails(setDoc(ledgerRef(db, ownLedgerId(OUTSIDER, 'ledger')), newLedger(NEWCOMER)));
    await assertFails(setDoc(ledgerRef(db, NEWCOMER), newLedger(NEWCOMER)));
    // 뒤는 자동 ID 모양(영숫자 20자)이어야 한다.
    await assertFails(setDoc(ledgerRef(db, `${NEWCOMER}_short`), newLedger(NEWCOMER)));
    await assertFails(setDoc(ledgerRef(db, `${NEWCOMER}_aB3dE5gH7jK9mN1pQ_sT`), newLedger(NEWCOMER)));
    await assertSucceeds(setDoc(ledgerRef(db, `${NEWCOMER}_aB3dE5gH7jK9mN1pQ3sT`), newLedger(NEWCOMER)));
  });

  test('uid에 밑줄이 있어도 자기 uid로 시작하는 ID로 가계부를 만들 수 있고, 앞부분이 겹치는 남의 uid로는 못 만든다', async () => {
    await assertSucceeds(
      setDoc(ledgerRef(firestoreAs('user_one'), ownLedgerId('user_one', 'x')), newLedger('user_one')),
    );
    // 'user'는 'user_one_…'을 자기 uid('user') + '_' + 나머지로 볼 수 없다(뒤 20자에 밑줄이 들어간다).
    await assertFails(
      setDoc(ledgerRef(firestoreAs('user'), ownLedgerId('user_one', 'y')), newLedger('user')),
    );
  });

  test('예전 규칙으로 지워져 하위 문서만 남은 옛 ID는 이름표가 없어도 다시 만들 수 없어 남은 내역을 읽지 못한다', async () => {
    // 이름표(members/owner)가 생기기 전에 만든 옛 가계부가 지워져 항목만 남은 경우.
    await seed(async (db) => {
      await setDoc(entryRef(db, { ledger: 'oldRandomId20charsXy' }), newEntry(OWNER));
    });

    const db = firestoreAs(OUTSIDER);
    await assertFails(setDoc(ledgerRef(db, 'oldRandomId20charsXy'), newLedger(OUTSIDER)));
    await assertFails(getDoc(entryRef(db, { ledger: 'oldRandomId20charsXy' })));
    // 내 uid로 시작하는 새 ID는 지금처럼 관리자 이름표와 함께 만들 수 있다.
    const fresh = ownLedgerId(OUTSIDER, 'fresh');
    const batch = writeBatch(db);
    batch.set(ledgerRef(db, fresh), newLedger(OUTSIDER));
    batch.set(doc(db, 'ledgers', fresh, 'members', 'owner'), {
      name: '새 관리자',
      createdBy: OUTSIDER,
      updatedBy: OUTSIDER,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    await assertSucceeds(batch.commit());
  });
});

describe('한 달 나누기 (monthStartDay)', () => {
  // 앱의 ledgerMonthStartDayUpdate(lib/data/ledger/firestore_ledger_repository.dart)와 같은 필드다.
  function setStartDay(value) {
    return { monthStartDay: value, updatedAt: serverTimestamp() };
  }

  test('관리자는 2~28로 바꾸고, 1로 쓰거나 필드를 지워 달력대로로 돌린다', async () => {
    const db = firestoreAs(OWNER);
    await assertSucceeds(updateDoc(ledgerRef(db), setStartDay(25)));
    await assertSucceeds(updateDoc(ledgerRef(db), setStartDay(28)));
    await assertSucceeds(updateDoc(ledgerRef(db), setStartDay(deleteField())));
    await assertSucceeds(updateDoc(ledgerRef(db), setStartDay(2)));
    await assertSucceeds(updateDoc(ledgerRef(db), setStartDay(1)));
  });

  test('관리자도 1~28 밖의 값이나 숫자가 아닌 값으로는 바꿀 수 없다', async () => {
    const db = firestoreAs(OWNER);
    for (const value of [0, 29, '25', 25.5, null]) {
      await assertFails(updateDoc(ledgerRef(db), setStartDay(value)));
    }
  });

  test('편집자와 보기 전용은 한 달 나누기를 바꿀 수 없다', async () => {
    await assertFails(updateDoc(ledgerRef(firestoreAs(EDITOR)), setStartDay(25)));
    await assertFails(updateDoc(ledgerRef(firestoreAs(VIEWER), VIEWER_LEDGER), setStartDay(25)));
    await assertFails(updateDoc(ledgerRef(firestoreAs(OUTSIDER)), setStartDay(25)));
  });

  test('월급날 기준 가계부도 관리자가 이름을 바꿀 수 있고, 편집자는 스스로 나갈 수 있다', async () => {
    await seed((db) => setDoc(ledgerRef(db), { ...ledgerData(OWNER, { [EDITOR]: 'editor' }), monthStartDay: 25 }));
    await assertSucceeds(
      updateDoc(ledgerRef(firestoreAs(OWNER)), { name: '새 이름', updatedAt: serverTimestamp() }),
    );
    await assertSucceeds(
      updateDoc(ledgerRef(firestoreAs(EDITOR)), {
        [`roles.${EDITOR}`]: deleteField(),
        memberUids: arrayRemove(EDITOR),
        updatedAt: serverTimestamp(),
      }),
    );
  });
});

describe('초대', () => {
  function newInvite(uid, fields = {}) {
    return {
      ledgerId: SOLO_LEDGER,
      role: 'editor',
      createdBy: uid,
      createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 3 * DAY),
      ...fields,
    };
  }

  test('관리자만 초대 코드를 만들 수 있다', async () => {
    await assertSucceeds(setDoc(inviteRef(firestoreAs(OWNER), 'INVITE0001'), newInvite(OWNER)));
    await assertFails(setDoc(inviteRef(firestoreAs(EDITOR), 'INVITE0002'), newInvite(EDITOR)));
  });

  test('두 명이 다 찬 가계부에는 초대 코드를 만들 수 없다', async () => {
    await assertFails(
      setDoc(inviteRef(firestoreAs(OWNER), 'INVITE0003'), newInvite(OWNER, { ledgerId: LEDGER })),
    );
  });

  test('유효기간은 7일을 넘길 수 없고, 너무 짧은 코드는 쓸 수 없다', async () => {
    const db = firestoreAs(OWNER);
    await assertFails(
      setDoc(
        inviteRef(db, 'INVITE0004'),
        newInvite(OWNER, { expiresAt: Timestamp.fromMillis(Date.now() + 8 * DAY) }),
      ),
    );
    await assertFails(setDoc(inviteRef(db, 'abc'), newInvite(OWNER)));
  });

  test('초대 코드로 초대에 적힌 역할로 참여할 수 있다', async () => {
    await seedInvite('JOINCODE01', { role: 'viewer' });
    await assertSucceeds(
      updateDoc(ledgerRef(firestoreAs(NEWCOMER), OTHER_LEDGER), joinUpdate(NEWCOMER, 'viewer', 'JOINCODE01')),
    );
  });

  test('초대보다 높은 역할로는 참여할 수 없다', async () => {
    await seedInvite('JOINCODE02', { role: 'viewer' });
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(NEWCOMER), OTHER_LEDGER), joinUpdate(NEWCOMER, 'editor', 'JOINCODE02')),
    );
  });

  test('만료된 초대로는 참여할 수 없다', async () => {
    await seedInvite('JOINCODE03', { expiresAt: Timestamp.fromMillis(Date.now() - DAY) });
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(NEWCOMER), OTHER_LEDGER), joinUpdate(NEWCOMER, 'editor', 'JOINCODE03')),
    );
  });

  test('다른 가계부의 초대 코드로는 참여할 수 없다', async () => {
    await seedInvite('JOINCODE04', { ledgerId: SOLO_LEDGER, createdBy: OWNER });
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(NEWCOMER), OTHER_LEDGER), joinUpdate(NEWCOMER, 'editor', 'JOINCODE04')),
    );
  });

  test('두 명이 다 찬 가계부에는 초대 코드가 있어도 참여할 수 없다', async () => {
    // 자리가 있을 때 만든 초대가 남아 있는 경우.
    await seedInvite('JOINCODE05', { ledgerId: LEDGER, createdBy: OWNER });
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(NEWCOMER), LEDGER), joinUpdate(NEWCOMER, 'editor', 'JOINCODE05')),
    );
  });

  test('관리자를 넘기고 나간 사람은 자기가 만든 옛 초대 코드로 다시 들어올 수 없다', async () => {
    // OWNER가 혼자일 때 만든 코드로 EDITOR가 들어온 뒤, OWNER가 EDITOR에게 관리자를 넘기고 나간 경우.
    await seedInvite('OLDCODE001', { ledgerId: LEDGER, createdBy: OWNER });
    await assertSucceeds(updateDoc(ledgerRef(firestoreAs(OWNER)), handOver(EDITOR, 'partner')));
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(OWNER)), joinUpdate(OWNER, 'editor', 'OLDCODE001')),
    );
    // 새 관리자가 만든 코드로는 들어올 수 있다.
    await seedInvite('NEWCODE001', { ledgerId: LEDGER, createdBy: EDITOR });
    await assertSucceeds(
      updateDoc(ledgerRef(firestoreAs(OWNER)), joinUpdate(OWNER, 'editor', 'NEWCODE001')),
    );
  });

  test('초대 코드는 한 건씩만 읽을 수 있고 목록 조회는 막힌다', async () => {
    await seedInvite('JOINCODE06');
    const db = firestoreAs(NEWCOMER);
    await assertSucceeds(getDoc(inviteRef(db, 'JOINCODE06')));
    await assertFails(getDocs(collection(db, 'invites')));
  });

  test('관리자는 초대를 지울 수 있고, 다른 사람은 지울 수 없다', async () => {
    await seedInvite('JOINCODE07', { ledgerId: SOLO_LEDGER, createdBy: OWNER });
    await assertFails(deleteDoc(inviteRef(firestoreAs(EDITOR), 'JOINCODE07')));
    await assertSucceeds(deleteDoc(inviteRef(firestoreAs(OWNER), 'JOINCODE07')));
  });
});

describe('가계부 항목', () => {
  test('편집자는 항목을 추가하고, 관리자는 그 항목을 고칠 수 있다', async () => {
    await assertSucceeds(setDoc(entryRef(firestoreAs(EDITOR)), newEntry(EDITOR)));
    await assertSucceeds(
      updateDoc(entryRef(firestoreAs(OWNER)), {
        amount: 12000,
        updatedBy: OWNER,
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('보기 전용은 항목을 읽을 수 있지만 쓸 수 없다', async () => {
    await seedEntry({ ledger: VIEWER_LEDGER });
    const db = firestoreAs(VIEWER);
    await assertSucceeds(getDoc(entryRef(db, { ledger: VIEWER_LEDGER })));
    await assertFails(setDoc(entryRef(db, { ledger: VIEWER_LEDGER, id: 'entry-2' }), newEntry(VIEWER)));
    await assertFails(
      updateDoc(entryRef(db, { ledger: VIEWER_LEDGER }), {
        amount: 1,
        updatedBy: VIEWER,
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('다른 가계부 사람은 항목을 읽을 수도 쓸 수도 없다', async () => {
    await seedEntry();
    const db = firestoreAs(OUTSIDER);
    await assertFails(getDoc(entryRef(db)));
    await assertFails(getDocs(collection(db, 'ledgers', LEDGER, 'months', MONTH, 'extras')));
    await assertFails(setDoc(entryRef(db, { id: 'entry-2' }), newEntry(OUTSIDER)));
  });

  test('작성자와 시간을 위조할 수 없다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(entryRef(db), newEntry(EDITOR, { createdBy: OWNER })));
    await assertFails(setDoc(entryRef(db), newEntry(EDITOR, { createdAt: Timestamp.now() })));
  });

  test('고칠 때 처음 작성 기록을 바꾸거나 수정자를 남의 이름으로 둘 수 없다', async () => {
    await seedEntry({ createdBy: EDITOR, updatedBy: EDITOR });
    const db = firestoreAs(OWNER);
    await assertFails(
      updateDoc(entryRef(db), { createdBy: OWNER, updatedBy: OWNER, updatedAt: serverTimestamp() }),
    );
    await assertFails(updateDoc(entryRef(db), { amount: 5000, updatedAt: serverTimestamp() }));
  });

  test('금액은 0 이상의 정수여야 하고, 기본 월 지출만 비워 둘 수 있다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(entryRef(db, { id: 'a' }), newEntry(EDITOR, { amount: -1 })));
    await assertFails(setDoc(entryRef(db, { id: 'b' }), newEntry(EDITOR, { amount: '1000' })));
    await assertFails(setDoc(entryRef(db, { id: 'c' }), newEntry(EDITOR, { amount: 10.5 })));
    await assertFails(setDoc(entryRef(db, { id: 'd' }), newEntry(EDITOR, { amount: null })));
    await assertSucceeds(
      setDoc(entryRef(db, { type: 'planned', id: 'template-1' }), newEntryOf('planned', EDITOR, { amount: null })),
    );
  });

  test('휴지통에 넣은 항목만 완전히 지울 수 있다', async () => {
    await seedEntry();
    const db = firestoreAs(EDITOR);
    await assertFails(deleteDoc(entryRef(db)));
    await assertSucceeds(
      updateDoc(entryRef(db), {
        deletedAt: serverTimestamp(),
        updatedBy: EDITOR,
        updatedAt: serverTimestamp(),
      }),
    );
    await assertSucceeds(deleteDoc(entryRef(db)));
  });

  test('달 id가 yyyy-MM 형식이 아니면 항목을 만들 수 없다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(entryRef(db, { month: '2026-13' }), newEntry(EDITOR)));
    await assertFails(setDoc(entryRef(db, { month: '202610' }), newEntry(EDITOR)));
  });

  test('휴지통에서 꺼낼 때는 deletedAt 필드를 지운다', async () => {
    await seedEntry({ deletedAt: Timestamp.fromMillis(2000) });
    await assertSucceeds(
      updateDoc(entryRef(firestoreAs(EDITOR)), {
        deletedAt: deleteField(),
        updatedBy: EDITOR,
        updatedAt: serverTimestamp(),
      }),
    );
  });

  // 앱의 trashEntryUpdate·restoreEntryUpdate와 같다. purgeAt이 지나면 TTL 정책이 지운다.
  test('휴지통에 넣을 때 자동으로 지울 때(purgeAt)를 같이 적고, 꺼낼 때 같이 지운다', async () => {
    await seedEntry();
    const ref = entryRef(firestoreAs(EDITOR));
    await assertSucceeds(
      updateDoc(ref, {
        deletedAt: serverTimestamp(),
        purgeAt: Timestamp.fromMillis(Date.now() + 30 * DAY),
        updatedBy: EDITOR,
        updatedAt: serverTimestamp(),
      }),
    );
    await assertSucceeds(
      updateDoc(ref, {
        deletedAt: deleteField(),
        purgeAt: deleteField(),
        updatedBy: EDITOR,
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('휴지통이 아닌 항목에는 자동으로 지울 때를 적을 수 없다', async () => {
    const purgeAt = Timestamp.fromMillis(Date.now() + 30 * DAY);
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(entryRef(db), newEntry(EDITOR, { purgeAt })));
    await assertSucceeds(
      setDoc(entryRef(db, { id: 'entry-trashed' }), newEntry(EDITOR, { deletedAt: serverTimestamp(), purgeAt })),
    );

    await seedEntry();
    await assertFails(updateDoc(entryRef(db), { purgeAt, updatedBy: EDITOR, updatedAt: serverTimestamp() }));
  });

  test('꺼내면서 자동으로 지울 때를 남겨 둘 수 없다', async () => {
    await seedEntry({
      deletedAt: Timestamp.fromMillis(2000),
      purgeAt: Timestamp.fromMillis(Date.now() + 30 * DAY),
    });
    const ref = entryRef(firestoreAs(EDITOR));
    await assertFails(updateDoc(ref, { deletedAt: deleteField(), updatedBy: EDITOR, updatedAt: serverTimestamp() }));
  });

  test('자동으로 지울 때는 시각(timestamp)만 받는다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(
      setDoc(entryRef(db), newEntry(EDITOR, { deletedAt: serverTimestamp(), purgeAt: '2026-11-22' })),
    );
  });

  describe('종류별 필드', () => {
    test('네 종류 모두 앱이 쓰는 필드로 날짜·메모까지 넣어 만들 수 있다', async () => {
      const db = firestoreAs(EDITOR);
      const dates = { incomes: 'receivedOn', planned: 'paidOn', extras: 'spentOn', cardBills: 'paidOn' };
      for (const [type, dateField] of Object.entries(dates)) {
        await assertSucceeds(
          setDoc(entryRef(db, { type }), newEntryOf(type, EDITOR, { [dateField]: '2026-10-25', memo: '메모' })),
        );
      }
    });

    test('그 종류가 받지 않는 필드가 있으면 만들 수 없다', async () => {
      const db = firestoreAs(EDITOR);
      await assertFails(setDoc(entryRef(db), newEntry(EDITOR, { categoryId: 'c1' })));
      await assertFails(setDoc(entryRef(db), newEntry(EDITOR, { receivedOn: '2026-10-25' })));
      await assertFails(setDoc(entryRef(db), newEntry(EDITOR, { note: '모르는 필드' })));
      await assertFails(setDoc(entryRef(db, { type: 'cardBills' }), newEntryOf('cardBills', EDITOR, { title: '카드값' })));
    });

    test('누가는 owner·partner 이름표 자리만 받는다', async () => {
      const db = firestoreAs(EDITOR);
      await assertSucceeds(setDoc(entryRef(db, { id: 'a' }), newEntry(EDITOR, { memberId: 'partner' })));
      await assertFails(setDoc(entryRef(db, { id: 'b' }), newEntry(EDITOR, { memberId: EDITOR })));
      await assertFails(setDoc(entryRef(db, { id: 'c' }), newEntry(EDITOR, { memberId: null })));
    });

    test('종류마다 꼭 필요한 분류·결제수단·카드 칸이 있어야 한다', async () => {
      const db = firestoreAs(EDITOR);
      for (const [type, field] of [
        ['planned', 'categoryId'],
        ['planned', 'paymentMethodId'],
        ['extras', 'paymentMethodId'],
        ['cardBills', 'cardId'],
      ]) {
        await assertFails(setDoc(entryRef(db, { type, id: field }), newEntryOf(type, EDITOR, { [field]: null })));
        await assertFails(setDoc(entryRef(db, { type, id: field }), newEntryOf(type, EDITOR, { [field]: '' })));
      }
    });

    test('고정 수입은 받은 날·예정일을 받고 금액을 꼭 적으며, 분류·결제수단은 받지 않는다', async () => {
      const db = firestoreAs(EDITOR);
      const ref = (id) => entryRef(db, { type: 'fixedIncomes', id });
      await assertSucceeds(setDoc(ref('a'), newEntryOf('fixedIncomes', EDITOR, { receivedOn: '2026-10-25' })));
      await assertFails(setDoc(ref('b'), newEntryOf('fixedIncomes', EDITOR, { amount: null })));
      await assertFails(setDoc(ref('c'), newEntryOf('fixedIncomes', EDITOR, { paymentMethodId: 'p1' })));
      await assertFails(setDoc(ref('d'), newEntryOf('fixedIncomes', EDITOR, { dueOn: '2026/10/25' })));
      // 추가 수입(incomes)에는 예정일이 없다.
      await assertFails(
        setDoc(entryRef(db, { type: 'incomes', id: 'e' }), newEntryOf('incomes', EDITOR, { dueOn: '2026-10-25' })),
      );
      // 보기 전용은 고정 수입을 쓸 수 없다.
      await assertFails(
        setDoc(
          entryRef(firestoreAs(VIEWER), { type: 'fixedIncomes', id: 'f', ledger: VIEWER_LEDGER }),
          newEntryOf('fixedIncomes', VIEWER),
        ),
      );
    });

    test('제목은 1~40자여야 한다', async () => {
      const db = firestoreAs(EDITOR);
      await assertSucceeds(setDoc(entryRef(db, { id: 'a' }), newEntry(EDITOR, { title: '가'.repeat(40) })));
      // 규칙의 size()는 UTF-16 단위로 센다. 이모지는 한 개가 두 칸이라 20개까지다(앱도 String.length로 센다).
      await assertSucceeds(setDoc(entryRef(db, { id: 'b' }), newEntry(EDITOR, { title: '🍚'.repeat(20) })));
      await assertFails(setDoc(entryRef(db, { id: 'f' }), newEntry(EDITOR, { title: '🍚'.repeat(21) })));
      await assertFails(setDoc(entryRef(db, { id: 'c' }), newEntry(EDITOR, { title: '가'.repeat(41) })));
      await assertFails(setDoc(entryRef(db, { id: 'd' }), newEntry(EDITOR, { title: '' })));
      await assertFails(setDoc(entryRef(db, { type: 'incomes', id: 'e' }), newEntryOf('incomes', EDITOR, { title: null })));
    });

    test('메모는 200자까지 받는다', async () => {
      const db = firestoreAs(EDITOR);
      await assertSucceeds(setDoc(entryRef(db, { id: 'a' }), newEntry(EDITOR, { memo: '가'.repeat(200) })));
      await assertFails(setDoc(entryRef(db, { id: 'b' }), newEntry(EDITOR, { memo: '가'.repeat(201) })));
      await assertFails(setDoc(entryRef(db, { id: 'c' }), newEntry(EDITOR, { memo: 3 })));
    });

    test('날짜는 yyyy-MM-dd 문자열이어야 한다', async () => {
      const db = firestoreAs(EDITOR);
      await assertSucceeds(setDoc(entryRef(db, { id: 'a' }), newEntry(EDITOR, { spentOn: '2026-10-18' })));
      await assertFails(setDoc(entryRef(db, { id: 'b' }), newEntry(EDITOR, { spentOn: '2026/10/18' })));
      await assertFails(setDoc(entryRef(db, { id: 'c' }), newEntry(EDITOR, { spentOn: Timestamp.now() })));
    });

    test('고칠 때도 고친 뒤의 문서를 같은 기준으로 본다', async () => {
      await seedEntry();
      const db = firestoreAs(EDITOR);
      const edit = (fields) => updateDoc(entryRef(db), { ...fields, updatedBy: EDITOR, updatedAt: serverTimestamp() });
      await assertSucceeds(edit({ title: '마트', memo: '우유', spentOn: '2026-10-18' }));
      await assertSucceeds(edit({ memo: deleteField(), spentOn: deleteField() }));
      await assertFails(edit({ memberId: 'someone' }));
      await assertFails(edit({ title: deleteField() }));
      await assertFails(edit({ cardId: 'card' }));
    });

    test('기본 월 지출은 고정 지출에서 옮긴 예정일(dueOn)을 받는다', async () => {
      const db = firestoreAs(EDITOR);
      await assertSucceeds(
        setDoc(entryRef(db, { type: 'planned', id: 'a' }), newEntryOf('planned', EDITOR, { dueOn: '2026-10-31' })),
      );
      await assertFails(
        setDoc(entryRef(db, { type: 'planned', id: 'b' }), newEntryOf('planned', EDITOR, { dueOn: '2026/10/31' })),
      );
      await assertFails(
        setDoc(entryRef(db, { type: 'planned', id: 'c' }), newEntryOf('planned', EDITOR, { dueOn: 31 })),
      );
    });

    test('예정일은 기본 월 지출만 받는다', async () => {
      await assertFails(setDoc(entryRef(firestoreAs(EDITOR)), newEntry(EDITOR, { dueOn: '2026-10-31' })));
    });
  });

  // 앱의 autoSettleUpdate와 같다(2026-12-11). 예정일이 되면 지급한 날·받은 날을 예정일로 넣고 autoSettled를 남긴다.
  describe('예정일 자동 완료(autoSettled)', () => {
    const DATE_FIELD = {
      incomes: 'receivedOn',
      fixedIncomes: 'receivedOn',
      planned: 'paidOn',
      extras: 'spentOn',
      cardBills: 'paidOn',
    };

    function seedOf(type, ledger = LEDGER) {
      return seed((db) =>
        setDoc(entryRef(db, { type, ledger }), {
          ...newEntryOf(type, OWNER, type === 'planned' ? { dueOn: '2026-10-25' } : {}),
          createdAt: Timestamp.fromMillis(1000),
          updatedAt: Timestamp.fromMillis(1000),
        }),
      );
    }

    function settle(uid, type, fields = {}, ledger = LEDGER) {
      return updateDoc(entryRef(firestoreAs(uid), { type, ledger }), {
        [DATE_FIELD[type]]: '2026-10-25',
        autoSettled: true,
        updatedBy: uid,
        updatedAt: serverTimestamp(),
        ...fields,
      });
    }

    test('고정 지출·고정 수입은 자동 완료로 고칠 수 있다', async () => {
      for (const type of ['planned', 'fixedIncomes']) {
        await seedOf(type);
        await assertSucceeds(settle(EDITOR, type));
      }
    });

    test('다른 종류(추가 수입·추가 지출·신용카드 지출)에는 autoSettled를 쓸 수 없다', async () => {
      for (const type of ['incomes', 'extras', 'cardBills']) {
        await seedOf(type);
        await assertFails(settle(EDITOR, type));
        // 같은 고치기에서 autoSettled만 빼면 된다(막힌 까닭이 그 필드임을 보인다).
        await assertSucceeds(settle(EDITOR, type, { autoSettled: deleteField() }));
      }
    });

    test('autoSettled는 참·거짓만 받는다', async () => {
      await seedOf('planned');
      await assertFails(settle(EDITOR, 'planned', { autoSettled: 'true' }));
      await assertFails(settle(EDITOR, 'planned', { autoSettled: 1 }));
      await assertFails(settle(EDITOR, 'planned', { autoSettled: null }));
      await assertSucceeds(settle(EDITOR, 'planned', { autoSettled: false }));
    });

    test('사람이 완료를 꺼도 autoSettled는 남겨 둘 수 있다', async () => {
      await seedOf('fixedIncomes');
      await assertSucceeds(settle(EDITOR, 'fixedIncomes'));
      await assertSucceeds(
        updateDoc(entryRef(firestoreAs(OWNER), { type: 'fixedIncomes' }), {
          receivedOn: deleteField(),
          updatedBy: OWNER,
          updatedAt: serverTimestamp(),
        }),
      );
      const saved = await getDoc(entryRef(firestoreAs(OWNER), { type: 'fixedIncomes' }));
      if (saved.data().autoSettled !== true) throw new Error('autoSettled가 남아야 한다');
    });

    test('보기 전용은 자동 완료할 수 없다', async () => {
      for (const type of ['planned', 'fixedIncomes']) {
        await seedOf(type, VIEWER_LEDGER);
        await assertFails(settle(VIEWER, type, {}, VIEWER_LEDGER));
      }
    });
  });

  describe('고정 지출로 만든 그달 기본 지출', () => {
    // 문서 id가 고정 지출(템플릿) id다. 두 사람이 동시에 그달을 처음 열어도 같은 문서라 하나만 생긴다.
    const plannedRef = (db, id = 'template-1', ledger = LEDGER) => entryRef(db, { type: 'planned', id, ledger });
    const fromTemplate = (uid) => newEntryOf('planned', uid, { dueOn: '2026-10-25' });

    test('편집자는 없는 기본 지출을 템플릿 id로 만들 수 있다', async () => {
      await assertSucceeds(setDoc(plannedRef(firestoreAs(EDITOR)), fromTemplate(EDITOR)));
    });

    test('이미 있는 기본 지출을 새로 만드는 값으로 덮어쓸 수 없다', async () => {
      // 상대가 먼저 만들고 금액까지 고친 문서. 같은 id로 다시 만들려는 쓰기는 고치기로 검사돼 작성 기록이 달라 막힌다.
      await seed((db) =>
        setDoc(plannedRef(db), {
          ...fromTemplate(OWNER),
          amount: 210000,
          createdAt: Timestamp.fromMillis(1000),
          updatedAt: Timestamp.fromMillis(2000),
        }),
      );
      await assertFails(setDoc(plannedRef(firestoreAs(EDITOR)), fromTemplate(EDITOR)));
    });

    test('보기 전용은 그달 기본 지출을 만들 수 없다', async () => {
      await assertFails(setDoc(plannedRef(firestoreAs(VIEWER), 'template-1', VIEWER_LEDGER), fromTemplate(VIEWER)));
    });
  });
});

describe('고정 지출 템플릿', () => {
  function templateRef(db, { ledger = LEDGER, id = 'template-1' } = {}) {
    return doc(db, 'ledgers', ledger, 'templates', id);
  }

  // 앱이 쓰는 필드(lib/core/data/templates_repository.dart의 newTemplateData). 금액은 비우면 금액 미정이다.
  function newTemplate(uid, fields = {}) {
    return {
      title: '관리비',
      amount: 200000,
      categoryId: 'c1',
      paymentMethodId: 'p1',
      memberId: 'owner',
      dueDay: 25,
      createdBy: uid,
      updatedBy: uid,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...fields,
    };
  }

  function seedTemplate(fields = {}) {
    return seed((db) =>
      setDoc(templateRef(db), {
        ...newTemplate(OWNER),
        createdAt: Timestamp.fromMillis(1000),
        updatedAt: Timestamp.fromMillis(1000),
        ...fields,
      }),
    );
  }

  test('편집자와 관리자는 앱이 쓰는 필드로 고정 지출을 만들 수 있다', async () => {
    await assertSucceeds(setDoc(templateRef(firestoreAs(EDITOR)), newTemplate(EDITOR)));
    await assertSucceeds(
      setDoc(templateRef(firestoreAs(OWNER), { ledger: VIEWER_LEDGER }), newTemplate(OWNER, { memberId: 'partner' })),
    );
  });

  test('고정 수입(kind: income)은 분류·결제수단 없이 만들고, 금액은 꼭 적는다', async () => {
    const income = (fields = {}) => {
      const { categoryId, paymentMethodId, ...rest } = newTemplate(EDITOR, { kind: 'income', title: '월급', amount: 3000000 });
      return { ...rest, ...fields };
    };
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(templateRef(db, { id: 'salary' }), income()));
    const { amount, ...unpriced } = income();
    await assertFails(setDoc(templateRef(db, { id: 'salary-2' }), unpriced));
    // 고정 수입에는 분류·결제수단을 넣을 수 없다.
    await assertFails(setDoc(templateRef(db, { id: 'salary-3' }), income({ categoryId: 'c1' })));
    // 모르는 종류는 고정 지출로 보고, 고정 지출에는 kind를 넣을 수 없다.
    await assertFails(setDoc(templateRef(db, { id: 'salary-4' }), newTemplate(EDITOR, { kind: 'expense' })));
  });

  test('쉬는 날 처리(dueDayOff)는 없거나 after·none만 받는다 (고정 지출·고정 수입)', async () => {
    // 앱은 처음 값(그 전 영업일)이면 쓰지 않는다(2026-12-15).
    const income = (fields = {}) => {
      const { categoryId, paymentMethodId, ...rest } = newTemplate(EDITOR, { kind: 'income', title: '월급', amount: 3000000 });
      return { ...rest, ...fields };
    };
    const db = firestoreAs(EDITOR);
    for (const value of ['after', 'none']) {
      await assertSucceeds(setDoc(templateRef(db, { id: `planned-${value}` }), newTemplate(EDITOR, { dueDayOff: value })));
      await assertSucceeds(setDoc(templateRef(db, { id: `income-${value}` }), income({ dueDayOff: value })));
    }
    for (const [id, value] of [
      ['before', 'before'],
      ['other', 'sideways'],
      ['number', 1],
      ['null', null],
    ]) {
      await assertFails(setDoc(templateRef(db, { id: `planned-${id}` }), newTemplate(EDITOR, { dueDayOff: value })));
      await assertFails(setDoc(templateRef(db, { id: `income-${id}` }), income({ dueDayOff: value })));
    }
  });

  test('고칠 때 쉬는 날 처리를 바꾸거나 지울 수 있다', async () => {
    await seedTemplate({ dueDayOff: 'after' });
    const db = firestoreAs(EDITOR);
    await assertSucceeds(
      updateDoc(templateRef(db), { dueDayOff: 'none', updatedBy: EDITOR, updatedAt: serverTimestamp() }),
    );
    await assertSucceeds(
      updateDoc(templateRef(db), { dueDayOff: deleteField(), updatedBy: EDITOR, updatedAt: serverTimestamp() }),
    );
    await assertFails(
      updateDoc(templateRef(db), { dueDayOff: 'later', updatedBy: EDITOR, updatedAt: serverTimestamp() }),
    );
  });

  test('금액을 비우면 금액 미정 고정 지출이 된다', async () => {
    const { amount, ...unpriced } = newTemplate(EDITOR);
    await assertSucceeds(setDoc(templateRef(firestoreAs(EDITOR)), unpriced));
  });

  test('보기 전용과 다른 가계부 사람은 고정 지출을 만들 수 없다', async () => {
    await assertFails(setDoc(templateRef(firestoreAs(VIEWER), { ledger: VIEWER_LEDGER }), newTemplate(VIEWER)));
    await assertFails(setDoc(templateRef(firestoreAs(OUTSIDER)), newTemplate(OUTSIDER)));
  });

  test('받지 않는 필드가 있으면 만들 수 없다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(templateRef(db), newTemplate(EDITOR, { memo: '메모' })));
    await assertFails(setDoc(templateRef(db), newTemplate(EDITOR, { paidOn: '2026-10-25' })));
  });

  test('예정일은 1~31 정수만 받는다 (31은 말일)', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(templateRef(db, { id: 'a' }), newTemplate(EDITOR, { dueDay: 1 })));
    await assertSucceeds(setDoc(templateRef(db, { id: 'b' }), newTemplate(EDITOR, { dueDay: 31 })));
    for (const [id, dueDay] of [
      ['c', 0],
      ['d', 32],
      ['e', '25'],
      ['f', 10.5],
      ['g', null],
    ]) {
      await assertFails(setDoc(templateRef(db, { id }), newTemplate(EDITOR, { dueDay })));
    }
  });

  test('금액은 0 이상의 정수다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(templateRef(db, { id: 'a' }), newTemplate(EDITOR, { amount: 0 })));
    await assertFails(setDoc(templateRef(db, { id: 'b' }), newTemplate(EDITOR, { amount: -1 })));
    await assertFails(setDoc(templateRef(db, { id: 'c' }), newTemplate(EDITOR, { amount: '1000' })));
  });

  test('누가는 owner·partner 이름표 자리만 받는다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(templateRef(db, { id: 'a' }), newTemplate(EDITOR, { memberId: EDITOR })));
    await assertFails(setDoc(templateRef(db, { id: 'b' }), newTemplate(EDITOR, { memberId: null })));
  });

  test('제목은 1~40자, 분류·결제수단은 비지 않은 문자열이어야 한다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(templateRef(db, { id: 'a' }), newTemplate(EDITOR, { title: '가'.repeat(40) })));
    for (const [id, field, value] of [
      ['b', 'title', '가'.repeat(41)],
      ['c', 'title', ''],
      ['d', 'categoryId', ''],
      ['e', 'categoryId', null],
      ['f', 'paymentMethodId', ''],
      ['g', 'paymentMethodId', 7],
    ]) {
      await assertFails(setDoc(templateRef(db, { id }), newTemplate(EDITOR, { [field]: value })));
    }
  });

  test('고칠 때도 고친 뒤의 문서를 같은 기준으로 본다', async () => {
    await seedTemplate();
    const db = firestoreAs(EDITOR);
    const edit = (fields) => updateDoc(templateRef(db), { ...fields, updatedBy: EDITOR, updatedAt: serverTimestamp() });
    await assertSucceeds(edit({ amount: 210000, dueDay: 31 }));
    await assertSucceeds(edit({ amount: deleteField() }));
    await assertFails(edit({ dueDay: 0 }));
    await assertFails(edit({ title: deleteField() }));
  });

  test('반복 설정의 종류(고정 지출·고정 수입)는 바꿀 수 없다', async () => {
    await seedTemplate();
    const db = firestoreAs(EDITOR);
    // 고정 지출을 고정 수입으로: 분류·결제수단을 지우고 kind를 붙여도 막는다.
    await assertFails(
      updateDoc(templateRef(db), {
        kind: 'income',
        categoryId: deleteField(),
        paymentMethodId: deleteField(),
        updatedBy: EDITOR,
        updatedAt: serverTimestamp(),
      }),
    );
    const { categoryId, paymentMethodId, ...salary } = newTemplate(OWNER, { kind: 'income', title: '월급', amount: 3000000 });
    await seed((owner) =>
      setDoc(templateRef(owner, { id: 'salary' }), {
        ...salary,
        createdAt: Timestamp.fromMillis(1000),
        updatedAt: Timestamp.fromMillis(1000),
      }),
    );
    const salaryEdit = (fields) =>
      updateDoc(templateRef(db, { id: 'salary' }), { ...fields, updatedBy: EDITOR, updatedAt: serverTimestamp() });
    await assertSucceeds(salaryEdit({ amount: 3200000 }));
    await assertFails(salaryEdit({ kind: deleteField(), categoryId: 'c1', paymentMethodId: 'p1' }));
  });

  test('편집자는 고정 지출을 지울 수 있고, 보기 전용은 지울 수 없다', async () => {
    await seed((db) =>
      setDoc(templateRef(db, { ledger: VIEWER_LEDGER }), {
        ...newTemplate(OWNER),
        createdAt: Timestamp.fromMillis(1000),
        updatedAt: Timestamp.fromMillis(1000),
      }),
    );
    await seedTemplate();
    await assertFails(deleteDoc(templateRef(firestoreAs(VIEWER), { ledger: VIEWER_LEDGER })));
    await assertSucceeds(deleteDoc(templateRef(firestoreAs(EDITOR))));
  });
});

describe('신용카드 할부', () => {
  function installmentRef(db, { ledger = LEDGER, id = 'inst-1' } = {}) {
    return doc(db, 'ledgers', ledger, 'installments', id);
  }

  // 앱이 쓰는 필드(lib/data/installments/firestore_installments_repository.dart의 newInstallmentData).
  // 수수료와 무이자 회차 수는 0이면 넣지 않는다.
  function newInstallment(uid, fields = {}) {
    return {
      title: '냉장고',
      amount: 1200000,
      months: 6,
      startMonth: '2026-10',
      paymentMethodId: 'p1',
      memberId: 'owner',
      createdBy: uid,
      updatedBy: uid,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...fields,
    };
  }

  function seedInstallment(fields = {}) {
    return seed((db) =>
      setDoc(installmentRef(db), {
        ...newInstallment(OWNER),
        createdAt: Timestamp.fromMillis(1000),
        updatedAt: Timestamp.fromMillis(1000),
        ...fields,
      }),
    );
  }

  test('편집자와 관리자는 앱이 쓰는 필드로 할부를 만들 수 있다', async () => {
    await assertSucceeds(setDoc(installmentRef(firestoreAs(EDITOR)), newInstallment(EDITOR)));
    await assertSucceeds(
      setDoc(installmentRef(firestoreAs(OWNER), { ledger: VIEWER_LEDGER }), newInstallment(OWNER, { memberId: 'partner' })),
    );
  });

  test('수수료와 무이자 회차 수를 함께 적을 수 있다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(installmentRef(db, { id: 'a' }), newInstallment(EDITOR, { fee: 30000, freeMonths: 2 })));
    await assertSucceeds(setDoc(installmentRef(db, { id: 'b' }), newInstallment(EDITOR, { fee: 0 })));
  });

  test('보기 전용과 다른 가계부 사람은 할부를 만들 수 없다', async () => {
    await assertFails(setDoc(installmentRef(firestoreAs(VIEWER), { ledger: VIEWER_LEDGER }), newInstallment(VIEWER)));
    await assertFails(setDoc(installmentRef(firestoreAs(OUTSIDER)), newInstallment(OUTSIDER)));
  });

  test('받지 않는 필드가 있으면 만들 수 없다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(installmentRef(db), newInstallment(EDITOR, { memo: '메모' })));
    await assertFails(setDoc(installmentRef(db), newInstallment(EDITOR, { categoryId: 'c1' })));
    await assertFails(setDoc(installmentRef(db), newInstallment(EDITOR, { dueDay: 25 })));
  });

  test('할부 개월 수는 2~36 정수만 받는다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(installmentRef(db, { id: 'a' }), newInstallment(EDITOR, { months: 2 })));
    await assertSucceeds(setDoc(installmentRef(db, { id: 'b' }), newInstallment(EDITOR, { months: 36 })));
    for (const [id, months] of [
      ['c', 1],
      ['d', 37],
      ['e', '6'],
      ['f', 6.5],
      ['g', null],
    ]) {
      await assertFails(setDoc(installmentRef(db, { id }), newInstallment(EDITOR, { months })));
    }
  });

  test('시작 달은 yyyy-MM 문자열이어야 한다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(installmentRef(db, { id: 'a' }), newInstallment(EDITOR, { startMonth: '2026-01' })));
    for (const [id, startMonth] of [
      ['b', '2026-13'],
      ['c', '2026-1'],
      ['d', '2026-10-01'],
      ['e', 202610],
      ['f', null],
    ]) {
      await assertFails(setDoc(installmentRef(db, { id }), newInstallment(EDITOR, { startMonth })));
    }
  });

  test('금액과 수수료는 0 이상의 정수다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(installmentRef(db, { id: 'a' }), newInstallment(EDITOR, { amount: 0 })));
    await assertFails(setDoc(installmentRef(db, { id: 'b' }), newInstallment(EDITOR, { amount: -1 })));
    await assertFails(setDoc(installmentRef(db, { id: 'c' }), newInstallment(EDITOR, { amount: '1000' })));
    await assertFails(setDoc(installmentRef(db, { id: 'd' }), newInstallment(EDITOR, { fee: -1 })));
    await assertFails(setDoc(installmentRef(db, { id: 'e' }), newInstallment(EDITOR, { fee: 1.5 })));
  });

  test('무이자 회차 수는 0 이상이고 할부 개월 수보다 작아야 한다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(installmentRef(db, { id: 'a' }), newInstallment(EDITOR, { fee: 30000, freeMonths: 5 })));
    await assertFails(setDoc(installmentRef(db, { id: 'b' }), newInstallment(EDITOR, { fee: 30000, freeMonths: 6 })));
    await assertFails(setDoc(installmentRef(db, { id: 'c' }), newInstallment(EDITOR, { freeMonths: -1 })));
  });

  test('누가는 owner·partner 이름표 자리만 받고, 제목은 1~40자, 결제수단은 비지 않은 문자열이다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(installmentRef(db, { id: 'a' }), newInstallment(EDITOR, { title: '가'.repeat(40) })));
    for (const [id, field, value] of [
      ['b', 'memberId', EDITOR],
      ['c', 'memberId', null],
      ['d', 'title', '가'.repeat(41)],
      ['e', 'title', ''],
      ['f', 'paymentMethodId', ''],
      ['g', 'paymentMethodId', 7],
    ]) {
      await assertFails(setDoc(installmentRef(db, { id }), newInstallment(EDITOR, { [field]: value })));
    }
  });

  test('할부는 고칠 수 없다 (앱은 더하고 그만하기만 한다)', async () => {
    await seedInstallment();
    await assertFails(
      updateDoc(installmentRef(firestoreAs(EDITOR)), { amount: 1300000, updatedBy: EDITOR, updatedAt: serverTimestamp() }),
    );
  });

  test('편집자는 할부를 그만할 수 있고, 보기 전용은 그만할 수 없다', async () => {
    await seed((db) =>
      setDoc(installmentRef(db, { ledger: VIEWER_LEDGER }), {
        ...newInstallment(OWNER),
        createdAt: Timestamp.fromMillis(1000),
        updatedAt: Timestamp.fromMillis(1000),
      }),
    );
    await seedInstallment();
    await assertFails(deleteDoc(installmentRef(firestoreAs(VIEWER), { ledger: VIEWER_LEDGER })));
    await assertSucceeds(deleteDoc(installmentRef(firestoreAs(EDITOR))));
  });

  test('구성원은 모두 할부를 읽고, 다른 가계부 사람은 읽을 수 없다', async () => {
    await seedInstallment();
    await assertSucceeds(getDoc(installmentRef(firestoreAs(VIEWER), { ledger: VIEWER_LEDGER })));
    await assertSucceeds(getDocs(collection(firestoreAs(EDITOR), 'ledgers', LEDGER, 'installments')));
    await assertFails(getDocs(collection(firestoreAs(OUTSIDER), 'ledgers', LEDGER, 'installments')));
  });
});

describe('분류와 결제수단', () => {
  function settingRef(db, collectionName, { ledger = LEDGER, id = 'new' } = {}) {
    return doc(db, 'ledgers', ledger, collectionName, id);
  }

  // 앱이 쓰는 필드(lib/core/data/settings_repository.dart의 newCategoryData·newPaymentMethodData).
  // 숨김(hidden)은 숨기거나 다시 보이게 할 때만 쓴다.
  function newCategory(uid, fields = {}) {
    return {
      name: '경조사',
      countsAsSaving: false,
      order: 4,
      createdBy: uid,
      updatedBy: uid,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...fields,
    };
  }

  function newMethod(uid, fields = {}) {
    return {
      name: '하늘 카드',
      kind: 'card',
      order: 2,
      createdBy: uid,
      updatedBy: uid,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...fields,
    };
  }

  // 두 가계부(편집자·보기 전용)에 분류 c1과 결제수단 p1을 넣어 둔다.
  function seedSettings() {
    return seed(async (db) => {
      for (const ledger of [LEDGER, VIEWER_LEDGER]) {
        const written = { createdAt: Timestamp.fromMillis(1000), updatedAt: Timestamp.fromMillis(1000) };
        await setDoc(settingRef(db, 'categories', { ledger, id: 'c1' }), { ...newCategory(OWNER), ...written });
        await setDoc(settingRef(db, 'paymentMethods', { ledger, id: 'p1' }), { ...newMethod(OWNER), ...written });
      }
    });
  }

  function edit(uid, collectionName, fields, { ledger = LEDGER, id } = {}) {
    return updateDoc(settingRef(firestoreAs(uid), collectionName, { ledger, id }), {
      ...fields,
      updatedBy: uid,
      updatedAt: serverTimestamp(),
    });
  }

  test('편집자와 관리자는 앱이 쓰는 필드로 분류와 결제수단을 만들 수 있다', async () => {
    const editor = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(settingRef(editor, 'categories'), newCategory(EDITOR, { countsAsSaving: true })));
    await assertSucceeds(setDoc(settingRef(editor, 'paymentMethods'), newMethod(EDITOR)));
    const owner = firestoreAs(OWNER);
    await assertSucceeds(setDoc(settingRef(owner, 'categories', { ledger: VIEWER_LEDGER }), newCategory(OWNER)));
    await assertSucceeds(
      setDoc(settingRef(owner, 'paymentMethods', { ledger: VIEWER_LEDGER }), newMethod(OWNER, { kind: 'account' })),
    );
  });

  test('보기 전용과 다른 가계부 사람은 분류와 결제수단을 만들 수 없다', async () => {
    const viewer = firestoreAs(VIEWER);
    await assertFails(setDoc(settingRef(viewer, 'categories', { ledger: VIEWER_LEDGER }), newCategory(VIEWER)));
    await assertFails(setDoc(settingRef(viewer, 'paymentMethods', { ledger: VIEWER_LEDGER }), newMethod(VIEWER)));
    const outsider = firestoreAs(OUTSIDER);
    await assertFails(setDoc(settingRef(outsider, 'categories'), newCategory(OUTSIDER)));
    await assertFails(setDoc(settingRef(outsider, 'paymentMethods'), newMethod(OUTSIDER)));
  });

  test('받지 않는 필드가 있으면 만들 수 없다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(settingRef(db, 'categories'), newCategory(EDITOR, { kind: 'card' })));
    await assertFails(setDoc(settingRef(db, 'paymentMethods'), newMethod(EDITOR, { countsAsSaving: false })));
  });

  test('이름은 1~20자다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(settingRef(db, 'categories', { id: 'a' }), newCategory(EDITOR, { name: '가'.repeat(20) })));
    await assertSucceeds(setDoc(settingRef(db, 'paymentMethods', { id: 'a' }), newMethod(EDITOR, { name: '가'.repeat(20) })));
    for (const [id, name] of [
      ['b', '가'.repeat(21)],
      ['c', ''],
      ['d', 7],
    ]) {
      await assertFails(setDoc(settingRef(db, 'categories', { id }), newCategory(EDITOR, { name })));
      await assertFails(setDoc(settingRef(db, 'paymentMethods', { id }), newMethod(EDITOR, { name })));
    }
  });

  test('저축 집계는 참·거짓, 순서는 0 이상의 정수, 숨김은 참·거짓만 받는다', async () => {
    const db = firestoreAs(EDITOR);
    await assertSucceeds(setDoc(settingRef(db, 'categories', { id: 'a' }), newCategory(EDITOR, { hidden: true, order: 0 })));
    await assertSucceeds(setDoc(settingRef(db, 'paymentMethods', { id: 'a' }), newMethod(EDITOR, { hidden: false })));
    for (const [id, fields] of [
      ['b', { countsAsSaving: 'true' }],
      ['c', { countsAsSaving: null }],
      ['d', { order: -1 }],
      ['e', { order: '1' }],
      ['f', { order: null }],
      ['g', { hidden: 'true' }],
      ['h', { hidden: null }],
    ]) {
      await assertFails(setDoc(settingRef(db, 'categories', { id }), newCategory(EDITOR, fields)));
    }
    await assertFails(setDoc(settingRef(db, 'paymentMethods', { id: 'i' }), newMethod(EDITOR, { order: 1.5 })));
    await assertFails(setDoc(settingRef(db, 'paymentMethods', { id: 'j' }), newMethod(EDITOR, { hidden: 1 })));
  });

  test('결제수단 종류는 통장·자동이체·카드만 받는다', async () => {
    const db = firestoreAs(EDITOR);
    for (const [id, kind] of [
      ['a', 'account'],
      ['b', 'autoTransfer'],
      ['c', 'card'],
    ]) {
      await assertSucceeds(setDoc(settingRef(db, 'paymentMethods', { id }), newMethod(EDITOR, { kind })));
    }
    await assertFails(setDoc(settingRef(db, 'paymentMethods', { id: 'd' }), newMethod(EDITOR, { kind: 'cash' })));
    await assertFails(setDoc(settingRef(db, 'paymentMethods', { id: 'e' }), newMethod(EDITOR, { kind: null })));
  });

  test('편집자는 이름·저축 집계를 고치고 숨기거나 다시 보이게 할 수 있다', async () => {
    await seedSettings();
    await assertSucceeds(edit(EDITOR, 'categories', { name: '경조사비', countsAsSaving: true }, { id: 'c1' }));
    await assertSucceeds(edit(EDITOR, 'categories', { hidden: true }, { id: 'c1' }));
    await assertSucceeds(edit(EDITOR, 'categories', { hidden: false }, { id: 'c1' }));
    await assertSucceeds(edit(EDITOR, 'paymentMethods', { name: '바다 카드' }, { id: 'p1' }));
    await assertSucceeds(edit(EDITOR, 'paymentMethods', { hidden: true }, { id: 'p1' }));
  });

  test('고칠 때도 같은 기준으로 본다', async () => {
    await seedSettings();
    await assertFails(edit(EDITOR, 'categories', { name: '가'.repeat(21) }, { id: 'c1' }));
    await assertFails(edit(EDITOR, 'categories', { countsAsSaving: deleteField() }, { id: 'c1' }));
    await assertFails(edit(EDITOR, 'paymentMethods', { hidden: 'yes' }, { id: 'p1' }));
  });

  test('결제수단 종류는 바꿀 수 없다 (카드인지에 따라 지난 달 계산이 달라진다)', async () => {
    await seedSettings();
    await assertSucceeds(edit(EDITOR, 'paymentMethods', { name: '하늘 카드', kind: 'card' }, { id: 'p1' }));
    await assertFails(edit(EDITOR, 'paymentMethods', { kind: 'account' }, { id: 'p1' }));
  });

  test('보기 전용은 분류와 결제수단을 고칠 수 없다', async () => {
    await seedSettings();
    await assertFails(edit(VIEWER, 'categories', { hidden: true }, { ledger: VIEWER_LEDGER, id: 'c1' }));
    await assertFails(edit(VIEWER, 'paymentMethods', { hidden: true }, { ledger: VIEWER_LEDGER, id: 'p1' }));
    await assertSucceeds(edit(OWNER, 'categories', { hidden: true }, { ledger: VIEWER_LEDGER, id: 'c1' }));
    await assertSucceeds(edit(OWNER, 'paymentMethods', { hidden: true }, { ledger: VIEWER_LEDGER, id: 'p1' }));
  });

  test('이름표·분류는 지울 수 없다 (숨기기만 한다)', async () => {
    await seedSettings();
    await seed((db) =>
      setDoc(doc(db, 'ledgers', LEDGER, 'members', 'partner'), {
        name: '바다',
        createdBy: OWNER,
        updatedBy: OWNER,
        createdAt: Timestamp.fromMillis(0),
        updatedAt: Timestamp.fromMillis(0),
      }),
    );
    for (const uid of [OWNER, EDITOR]) {
      const db = firestoreAs(uid);
      await assertFails(deleteDoc(settingRef(db, 'categories', { id: 'c1' })));
      await assertFails(deleteDoc(settingRef(db, 'members', { id: 'partner' })));
    }
  });

  // 어디에도 쓰지 않았는지는 규칙이 볼 수 없어서 앱이 확인한 뒤 지운다(2026-12-16).
  test('관리자와 편집자는 결제수단을 지울 수 있다', async () => {
    await seedSettings();
    await assertSucceeds(deleteDoc(settingRef(firestoreAs(EDITOR), 'paymentMethods', { id: 'p1' })));
    await assertSucceeds(
      deleteDoc(settingRef(firestoreAs(OWNER), 'paymentMethods', { ledger: VIEWER_LEDGER, id: 'p1' })),
    );
  });

  test('보기 전용과 다른 가계부 사람은 결제수단을 지울 수 없다', async () => {
    await seedSettings();
    await assertFails(
      deleteDoc(settingRef(firestoreAs(VIEWER), 'paymentMethods', { ledger: VIEWER_LEDGER, id: 'p1' })),
    );
    await assertFails(deleteDoc(settingRef(firestoreAs(OUTSIDER), 'paymentMethods', { id: 'p1' })));
    await assertFails(deleteDoc(settingRef(firestoreAs(null), 'paymentMethods', { id: 'p1' })));
  });

  // 앱이 결제수단을 지우기 전에 쓴 적이 있는지 서버에 묻는 질의(EntriesRepository.paymentMethodInUse).
  test('구성원은 결제수단을 쓴 반복 설정·할부·그달 항목을 질의할 수 있고, 다른 사람은 못 한다', async () => {
    function usedBy(db, ledger, path, field) {
      return getDocs(
        query(collection(db, 'ledgers', ledger, ...path), where(field, '==', 'p1'), limit(1)),
      );
    }
    const places = [
      [['templates'], 'paymentMethodId'],
      [['installments'], 'paymentMethodId'],
      [['months', MONTH, 'planned'], 'paymentMethodId'],
      [['months', MONTH, 'extras'], 'paymentMethodId'],
      [['months', MONTH, 'cardBills'], 'cardId'],
    ];
    for (const [path, field] of places) {
      await assertSucceeds(usedBy(firestoreAs(EDITOR), LEDGER, path, field));
      await assertSucceeds(usedBy(firestoreAs(VIEWER), VIEWER_LEDGER, path, field));
      await assertFails(usedBy(firestoreAs(OUTSIDER), LEDGER, path, field));
    }
  });
});

describe('가계부 설정', () => {
  function category(uid) {
    return {
      name: '소비',
      countsAsSaving: false,
      order: 0,
      createdBy: uid,
      updatedBy: uid,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    };
  }

  test('편집자와 관리자는 분류를 만들 수 있다', async () => {
    await assertSucceeds(
      setDoc(doc(firestoreAs(EDITOR), 'ledgers', LEDGER, 'categories', 'living'), category(EDITOR)),
    );
    await assertSucceeds(
      setDoc(doc(firestoreAs(OWNER), 'ledgers', VIEWER_LEDGER, 'categories', 'living'), category(OWNER)),
    );
  });

  test('보기 전용은 분류를 만들 수 없다', async () => {
    await assertFails(
      setDoc(doc(firestoreAs(VIEWER), 'ledgers', VIEWER_LEDGER, 'categories', 'saving'), category(VIEWER)),
    );
  });

  function setting(uid, fields = {}) {
    return {
      createdBy: uid,
      updatedBy: uid,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...fields,
    };
  }

  function settingRef(db, ledger, collectionName, id) {
    return doc(db, 'ledgers', ledger, collectionName, id);
  }

  test('가계부를 만들면서 이름표·분류·결제수단을 한 번의 일괄 쓰기로 넣을 수 있다', async () => {
    const db = firestoreAs(NEWCOMER);
    const LEDGER_ID = ownLedgerId(NEWCOMER, 'ledger2');
    const batch = writeBatch(db);
    batch.set(ledgerRef(db, LEDGER_ID), newLedger(NEWCOMER));
    batch.set(settingRef(db, LEDGER_ID, 'members', 'owner'), setting(NEWCOMER, { name: '하늘' }));
    batch.set(settingRef(db, LEDGER_ID, 'members', 'partner'), setting(NEWCOMER, { name: '상대' }));
    batch.set(
      settingRef(db, LEDGER_ID, 'categories', 'c1'),
      setting(NEWCOMER, { name: '소비', countsAsSaving: false, order: 0 }),
    );
    batch.set(
      settingRef(db, LEDGER_ID, 'paymentMethods', 'p1'),
      setting(NEWCOMER, { name: '공동 통장', kind: 'account', order: 0 }),
    );
    await assertSucceeds(batch.commit());
  });

  test('가계부 문서 없이 설정만 일괄로 넣을 수는 없다', async () => {
    const db = firestoreAs(NEWCOMER);
    const batch = writeBatch(db);
    batch.set(settingRef(db, 'no-ledger', 'members', 'owner'), setting(NEWCOMER, { name: '하늘' }));
    await assertFails(batch.commit());
  });

  test('남의 가계부에는 일괄 쓰기로도 설정을 넣을 수 없다', async () => {
    const db = firestoreAs(OUTSIDER);
    const batch = writeBatch(db);
    batch.set(settingRef(db, LEDGER, 'categories', 'c1'), setting(OUTSIDER, { name: '소비', countsAsSaving: false, order: 0 }));
    await assertFails(batch.commit());
  });

  test('이름표 문서는 owner·partner 두 장만 만들 수 있다', async () => {
    const db = firestoreAs(OWNER);
    await assertSucceeds(setDoc(settingRef(db, SOLO_LEDGER, 'members', 'partner'), setting(OWNER, { name: '바다' })));
    await assertFails(setDoc(settingRef(db, SOLO_LEDGER, 'members', 'third'), setting(OWNER, { name: '바다' })));
  });

  // 길이 검사는 만들 때와 고칠 때 모두 한다. 막히는 경우는 통과하는 경우와 이름만 다르다.
  test('이름표 이름은 10자까지 만들 수 있다', async () => {
    const db = firestoreAs(OWNER);
    await assertSucceeds(setDoc(settingRef(db, SOLO_LEDGER, 'members', 'owner'), setting(OWNER, { name: '가'.repeat(10) })));
  });

  test('이름표 이름이 비었거나 11자면 만들 수 없다', async () => {
    const db = firestoreAs(OWNER);
    const ref = settingRef(db, SOLO_LEDGER, 'members', 'owner');
    await assertFails(setDoc(ref, setting(OWNER, { name: '' })));
    await assertFails(setDoc(ref, setting(OWNER, { name: '가'.repeat(11) })));
  });

  test('이름표 이름을 고칠 때도 1~10자다', async () => {
    await seed((db) =>
      setDoc(settingRef(db, SOLO_LEDGER, 'members', 'owner'), {
        name: '하늘',
        createdBy: OWNER,
        updatedBy: OWNER,
        createdAt: Timestamp.fromMillis(0),
        updatedAt: Timestamp.fromMillis(0),
      }),
    );
    const ref = settingRef(firestoreAs(OWNER), SOLO_LEDGER, 'members', 'owner');
    const rename = (name) => updateDoc(ref, { name, updatedBy: OWNER, updatedAt: serverTimestamp() });

    await assertSucceeds(rename('가'.repeat(10)));
    await assertFails(rename(''));
    await assertFails(rename('가'.repeat(11)));
  });

  // 앱의 memberRenameUpdate(lib/core/data/settings_repository.dart)와 같은 필드로 바꾼다.
  test('이름은 자기 자리만 고친다. 보기 전용도 자기 이름은 고치고 상대 자리는 아무도 못 고친다', async () => {
    await seed(async (db) => {
      for (const [ledger, slot] of [
        [LEDGER, 'owner'],
        [LEDGER, 'partner'],
        [VIEWER_LEDGER, 'partner'],
      ]) {
        await setDoc(settingRef(db, ledger, 'members', slot), {
          name: '하늘',
          createdBy: OWNER,
          updatedBy: OWNER,
          createdAt: Timestamp.fromMillis(0),
          updatedAt: Timestamp.fromMillis(0),
        });
      }
    });
    const rename = (uid, ledger, slot) =>
      updateDoc(settingRef(firestoreAs(uid), ledger, 'members', slot), {
        name: '바다',
        updatedBy: uid,
        updatedAt: serverTimestamp(),
      });

    // 편집자는 partner 자리에 앉아 있다. 관리자 자리는 건드리지 못한다.
    await assertFails(rename(EDITOR, LEDGER, 'owner'));
    await assertSucceeds(rename(EDITOR, LEDGER, 'partner'));
    await assertSucceeds(rename(OWNER, LEDGER, 'owner'));
    // 보기 전용은 금액·항목은 못 쓰지만 자기 이름표는 고친다. 관리자도 그 자리는 못 고친다.
    await assertSucceeds(rename(VIEWER, VIEWER_LEDGER, 'partner'));
    await assertFails(rename(OWNER, VIEWER_LEDGER, 'partner'));
  });

  // 이름표가 없던 옛 가계부에서는 이름이나 사진을 처음 바꿀 때 이름표를 새로 만든다(고치기가 아니라 만들기다).
  // 만들기는 좁히지 않아서 관리자·편집자는 두 자리 모두 만들 수 있지만(가계부를 만들 때 한꺼번에 쓴다,
  // 위의 '이름표 문서는 owner·partner 두 장만 만들 수 있다'), 보기 전용은 자기 자리만 만든다.
  test('이름표가 없으면 보기 전용도 자기 자리를 만들고, 상대 자리와 사진 주인이 다른 포인터는 막는다', async () => {
    const REVISION = '0123456789abcdef0123456789abcdef';
    const create = (uid, ledger, slot, fields = {}) =>
      setDoc(
        settingRef(firestoreAs(uid), ledger, 'members', slot),
        setting(uid, { name: '바다', ...fields }),
      );

    // 보기 전용으로 들어온 VIEWER는 partner 자리다. 상대(owner) 자리는 사진이 없어도, 내 사진이어도 만들지 못한다.
    // 아래 두 성공과 자리 하나만 다르다.
    await assertFails(create(VIEWER, VIEWER_LEDGER, 'owner'));
    await assertFails(
      create(VIEWER, VIEWER_LEDGER, 'owner', { photo: { uid: VIEWER, revision: REVISION } }),
    );
    // 사진을 함께 넣어 만들 때 포인터의 uid는 나여야 한다(성공과 uid 하나만 다르다).
    await assertFails(
      create(VIEWER, VIEWER_LEDGER, 'partner', { photo: { uid: OWNER, revision: REVISION } }),
    );
    await assertFails(create(OUTSIDER, VIEWER_LEDGER, 'partner'));
    // 사진 없이도, 내 사진과 함께도 자기 자리는 만든다. 앞의 거부들은 문서를 남기지 않아 둘 다 만들기다.
    await assertSucceeds(
      create(VIEWER, VIEWER_LEDGER, 'partner', { photo: { uid: VIEWER, revision: REVISION } }),
    );
    // 두 번째도 만들기가 되게 규칙 밖에서 지운다(이름표는 규칙으로 지울 수 없다).
    await seed((db) => deleteDoc(doc(db, 'ledgers', VIEWER_LEDGER, 'members', 'partner')));
    await assertSucceeds(create(VIEWER, VIEWER_LEDGER, 'partner'));
  });

  // 변경 기록 만들기는 canWriteIn이라, 보기 전용이 이름표와 변경 기록을 한 번에 쓰면 이름 바꾸기까지 통째로 실패한다.
  // 앱은 이제 누구든 이름표를 바꿀 때 기록을 남기지 않지만(2026-12-24), 옛 버전은 관리자·편집자일 때 남긴다.
  // 이 테스트는 기록을 같이 쓰면 왜 막히는지를 붙잡아 둔다.
  test('보기 전용이 자기 이름을 바꾸며 변경 기록까지 남기면 통째로 막힌다 (기록 없이 쓰면 된다)', async () => {
    // 일괄 쓰기의 문서는 모두 같은 Firestore 인스턴스에서 와야 한다. db를 한 번만 만든다.
    const db = firestoreAs(VIEWER);
    const member = settingRef(db, VIEWER_LEDGER, 'members', 'partner');

    const withLog = writeBatch(db);
    withLog.set(member, setting(VIEWER, { name: '바다' }));
    withLog.set(
      activityRef(db, { ledger: VIEWER_LEDGER }),
      newActivity(VIEWER, { action: 'member.rename', summary: '이름을 바꿨어요' }),
    );
    await assertFails(withLog.commit());

    // 기록만 빼면 같은 쓰기가 통과한다(앱이 하는 일).
    const withoutLog = writeBatch(db);
    withoutLog.set(member, setting(VIEWER, { name: '바다' }));
    await assertSucceeds(withoutLog.commit());
  });

  test('이름표는 앱이 쓰는 필드만 받는다', async () => {
    const ref = settingRef(firestoreAs(OWNER), SOLO_LEDGER, 'members', 'owner');
    await assertFails(setDoc(ref, setting(OWNER, { name: '하늘', nickname: '하늘이' })));
    await assertSucceeds(setDoc(ref, setting(OWNER, { name: '하늘' })));
  });
});

// 이름표의 프로필 사진(photo: {uid, revision}). 앱의 memberPhotoSetUpdate·memberPhotoRemoveUpdate·newMemberPhotoData
// (lib/data/settings/firestore_settings_repository.dart)와 같은 필드로 쓴다. 사진 파일 자체는 storage_rules.js가 본다.
describe('이름표 프로필 사진', () => {
  const REV_A = '0123456789abcdef0123456789abcdef';
  const REV_B = 'fedcba9876543210fedcba9876543210';
  // 관리자를 넘겨받은 EDITOR가 partner 자리의 관리자이고, 나중에 초대로 들어온 NEWCOMER가 owner 자리의 편집자다.
  const HANDED_LEDGER = 'ledger-handed';
  // 혼자 쓰던 관리자가 나가 구성원이 빈 가계부.
  const CLOSED_LEDGER = 'ledger-closed';

  function memberRef(db, ledger, slot) {
    return doc(db, 'ledgers', ledger, 'members', slot);
  }

  function seedMember(ledger, slot, fields = {}) {
    return seed((db) =>
      setDoc(memberRef(db, ledger, slot), {
        name: '하늘',
        createdBy: OWNER,
        updatedBy: OWNER,
        createdAt: Timestamp.fromMillis(0),
        updatedAt: Timestamp.fromMillis(0),
        ...fields,
      }),
    );
  }

  function setPhoto(uid, ledger, slot, photo = { uid, revision: REV_B }) {
    return updateDoc(memberRef(firestoreAs(uid), ledger, slot), {
      photo,
      updatedBy: uid,
      updatedAt: serverTimestamp(),
    });
  }

  function removePhoto(uid, ledger, slot) {
    return updateDoc(memberRef(firestoreAs(uid), ledger, slot), {
      photo: deleteField(),
      updatedBy: uid,
      updatedAt: serverTimestamp(),
    });
  }

  function newMember(uid, fields = {}) {
    return {
      name: '상대',
      createdBy: uid,
      updatedBy: uid,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
      ...fields,
    };
  }

  beforeEach(async () => {
    await seed(async (db) => {
      await setDoc(ledgerRef(db, HANDED_LEDGER), {
        ...ledgerData(EDITOR, { [NEWCOMER]: 'editor' }),
        ownerSlot: 'partner',
      });
      await setDoc(ledgerRef(db, CLOSED_LEDGER), { ...ledgerData(OWNER, {}), memberUids: [] });
    });
    for (const ledger of [LEDGER, VIEWER_LEDGER, SOLO_LEDGER, HANDED_LEDGER, CLOSED_LEDGER]) {
      await seedMember(ledger, 'owner');
      await seedMember(ledger, 'partner', { name: '바다' });
    }
  });

  test('관리자와 편집자는 자기 자리 이름표에 사진을 넣고, 바꾸고, 지울 수 있다', async () => {
    await assertSucceeds(setPhoto(OWNER, LEDGER, 'owner'));
    await assertSucceeds(setPhoto(OWNER, LEDGER, 'owner', { uid: OWNER, revision: REV_A }));
    await assertSucceeds(removePhoto(OWNER, LEDGER, 'owner'));
    await assertSucceeds(setPhoto(EDITOR, LEDGER, 'partner'));
    await assertSucceeds(removePhoto(EDITOR, LEDGER, 'partner'));
  });

  test('다른 자리의 사진은 넣거나 바꾸거나 지울 수 없다', async () => {
    await seedMember(LEDGER, 'owner', { photo: { uid: OWNER, revision: REV_A } });
    await assertFails(setPhoto(EDITOR, LEDGER, 'owner'));
    await assertFails(setPhoto(EDITOR, LEDGER, 'owner', { uid: OWNER, revision: REV_B }));
    await assertFails(removePhoto(EDITOR, LEDGER, 'owner'));
    await assertFails(setPhoto(OWNER, LEDGER, 'partner'));
    // 같은 사람이 자기 자리에서는 된다.
    await assertSucceeds(setPhoto(EDITOR, LEDGER, 'partner'));
  });

  test('사진 포인터의 uid는 쓰는 사람 자신이어야 한다', async () => {
    await assertFails(setPhoto(OWNER, LEDGER, 'owner', { uid: EDITOR, revision: REV_A }));
    await assertSucceeds(setPhoto(OWNER, LEDGER, 'owner', { uid: OWNER, revision: REV_A }));
  });

  test('사진 포인터는 uid와 32자리 소문자 16진수 revision 두 키만 받는다', async () => {
    for (const photo of [
      null,
      'https://example.com/avatar.png',
      'ledger-profile-images/ledger-1/owner/owner-uid/rev/avatar.png',
      { uid: OWNER, revision: REV_A, url: 'https://example.com/avatar.png' },
      { uid: OWNER },
      { revision: REV_A },
      { uid: OWNER, revision: REV_A.toUpperCase() },
      { uid: OWNER, revision: REV_A.slice(1) },
      { uid: OWNER, revision: `${REV_A}0` },
      { uid: OWNER, revision: 12345 },
    ]) {
      await assertFails(setPhoto(OWNER, LEDGER, 'owner', photo));
    }
    await assertSucceeds(setPhoto(OWNER, LEDGER, 'owner', { uid: OWNER, revision: REV_A }));
  });

  test('경로에 쓸 수 없는 모양의 uid로는 사진을 넣을 수 없다', async () => {
    const SLASHED = 'bad/uid';
    await seed((db) => setDoc(ledgerRef(db, 'ledger-slashed'), ledgerData(SLASHED, {})));
    await seedMember('ledger-slashed', 'owner');
    await assertFails(setPhoto(SLASHED, 'ledger-slashed', 'owner'));
    // 같은 가계부에서 사진 말고 이름은 바꿀 수 있다(uid 모양 때문에 막힌 것이다).
    await assertSucceeds(
      updateDoc(memberRef(firestoreAs(SLASHED), 'ledger-slashed', 'owner'), {
        name: '바다',
        updatedBy: SLASHED,
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('사진을 바꾸면서 이름 같은 다른 칸을 같이 바꿀 수 없다', async () => {
    const ref = memberRef(firestoreAs(OWNER), LEDGER, 'owner');
    await assertFails(
      updateDoc(ref, {
        name: '구름',
        photo: { uid: OWNER, revision: REV_A },
        updatedBy: OWNER,
        updatedAt: serverTimestamp(),
      }),
    );
    await assertSucceeds(setPhoto(OWNER, LEDGER, 'owner', { uid: OWNER, revision: REV_A }));
  });

  test('보기 전용은 자기 사진을 넣고, 다른 가계부 사람과 로그인하지 않은 사람은 넣을 수 없다', async () => {
    // 보기 전용도 자기 자리의 사진은 자기 것이다(2026-12-08).
    await assertSucceeds(setPhoto(VIEWER, VIEWER_LEDGER, 'partner'));
    await assertFails(setPhoto(OUTSIDER, LEDGER, 'partner'));
    await assertFails(
      updateDoc(memberRef(firestoreAs(null), LEDGER, 'partner'), {
        photo: { uid: EDITOR, revision: REV_A },
        updatedBy: EDITOR,
        updatedAt: serverTimestamp(),
      }),
    );
    // 같은 가계부의 관리자는 자기 자리에 넣을 수 있다.
    await assertSucceeds(setPhoto(OWNER, VIEWER_LEDGER, 'owner'));
  });

  test('자기 이름을 바꿔도 그 자리의 사진은 그대로 남는다', async () => {
    await seedMember(LEDGER, 'owner', { photo: { uid: OWNER, revision: REV_A } });
    await seedMember(LEDGER, 'partner', { name: '바다', photo: { uid: EDITOR, revision: REV_B } });
    const rename = (uid, slot) =>
      updateDoc(memberRef(firestoreAs(uid), LEDGER, slot), {
        name: '구름',
        updatedBy: uid,
        updatedAt: serverTimestamp(),
      });
    await assertSucceeds(rename(OWNER, 'owner'));
    await assertSucceeds(rename(EDITOR, 'partner'));
    const owner = await getDoc(memberRef(firestoreAs(EDITOR), LEDGER, 'owner'));
    if (owner.data().photo?.revision !== REV_A) {
      throw new Error('이름을 바꾸며 사진 포인터가 바뀌었다');
    }
  });

  test('관리자를 넘겨받아 partner 자리에 앉은 관리자는 partner 자리의 사진만 바꾼다', async () => {
    await assertSucceeds(setPhoto(EDITOR, HANDED_LEDGER, 'partner'));
    await assertFails(setPhoto(EDITOR, HANDED_LEDGER, 'owner'));
  });

  test('나간 사람이 남긴 자리에 새로 들어온 편집자는 남은 사진을 자기 사진으로 바꾸고, 나간 사람은 지우지 못한다', async () => {
    await seedMember(HANDED_LEDGER, 'owner', { photo: { uid: OWNER, revision: REV_A } });
    await assertFails(removePhoto(OWNER, HANDED_LEDGER, 'owner'));
    await assertFails(setPhoto(NEWCOMER, HANDED_LEDGER, 'partner'));
    await assertSucceeds(setPhoto(NEWCOMER, HANDED_LEDGER, 'owner'));
  });

  test('구성원이 빈 가계부에서는 옛 관리자도 사진을 바꿀 수 없다', async () => {
    await assertFails(setPhoto(OWNER, CLOSED_LEDGER, 'owner'));
    await assertSucceeds(setPhoto(OWNER, SOLO_LEDGER, 'owner'));
  });

  test('이름표가 없던 옛 가계부는 자기 자리 이름표를 사진과 함께 처음 만들 수 있다', async () => {
    await seed(async (db) => {
      await deleteDoc(memberRef(db, LEDGER, 'owner'));
      await deleteDoc(memberRef(db, LEDGER, 'partner'));
    });
    const photo = (uid) => ({ photo: { uid, revision: REV_A } });
    await assertFails(setDoc(memberRef(firestoreAs(EDITOR), LEDGER, 'owner'), newMember(EDITOR, photo(EDITOR))));
    await assertFails(setDoc(memberRef(firestoreAs(EDITOR), LEDGER, 'partner'), newMember(EDITOR, photo(OWNER))));
    await assertSucceeds(setDoc(memberRef(firestoreAs(EDITOR), LEDGER, 'partner'), newMember(EDITOR, photo(EDITOR))));
    await assertSucceeds(setDoc(memberRef(firestoreAs(OWNER), LEDGER, 'owner'), newMember(OWNER, photo(OWNER))));
  });

  test('가계부를 만드는 일괄 쓰기에서도 사진은 만든 사람의 자리에만 넣을 수 있다', async () => {
    const db = firestoreAs(NEWCOMER);
    const make = (slotWithPhoto, tag) => {
      const id = ownLedgerId(NEWCOMER, tag);
      const batch = writeBatch(db);
      batch.set(ledgerRef(db, id), newLedger(NEWCOMER));
      for (const slot of ['owner', 'partner']) {
        batch.set(
          memberRef(db, id, slot),
          newMember(NEWCOMER, slot === slotWithPhoto ? { photo: { uid: NEWCOMER, revision: REV_A } } : {}),
        );
      }
      return batch.commit();
    };
    await assertFails(make('partner', 'photo1'));
    await assertSucceeds(make('owner', 'photo2'));
    await assertSucceeds(make(null, 'photo3'));
  });

  test('사진이 있는 이름표도 구성원만 읽는다', async () => {
    await seedMember(VIEWER_LEDGER, 'owner', { photo: { uid: OWNER, revision: REV_A } });
    await assertSucceeds(getDoc(memberRef(firestoreAs(VIEWER), VIEWER_LEDGER, 'owner')));
    await assertFails(getDoc(memberRef(firestoreAs(OUTSIDER), VIEWER_LEDGER, 'owner')));
  });
});

describe('변경 기록', () => {
  test('변경 기록은 자기 이름으로 추가만 할 수 있다', async () => {
    const db = firestoreAs(EDITOR);
    const ref = activityRef(db);
    await assertFails(setDoc(activityRef(db, { id: 'log-0' }), newActivity(OWNER)));
    await assertSucceeds(setDoc(ref, newActivity(EDITOR)));
    await assertFails(updateDoc(ref, { summary: '고친 기록' }));
    await assertFails(deleteDoc(ref));
  });

  test('시간은 서버 시간이어야 한다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(activityRef(db), newActivity(EDITOR, { at: Timestamp.fromMillis(0) })));
  });

  // 앱은 기기 시각 + 365일을 적는다. 오프라인에서 더한 항목은 나중에 올라가므로 하한은 '요청보다 뒤'로 넉넉히 둔다.
  test('사라질 때는 요청 시각보다 뒤이고 400일 이내여야 한다', async () => {
    const db = firestoreAs(EDITOR);
    const write = (id, millis) =>
      setDoc(activityRef(db, { id }), newActivity(EDITOR, { expireAt: Timestamp.fromMillis(Date.now() + millis) }));
    await assertSucceeds(write('log-1', DAY));
    await assertSucceeds(write('log-2', 399 * DAY));
    await assertFails(write('log-3', -DAY));
    await assertFails(write('log-4', 401 * DAY));
  });

  test('사라질 때(expireAt)가 꼭 있어야 하고 시각(timestamp)만 받는다', async () => {
    const db = firestoreAs(EDITOR);
    const { expireAt, ...withoutExpiry } = newActivity(EDITOR);
    await assertFails(setDoc(activityRef(db, { id: 'log-0' }), withoutExpiry));
    await assertFails(setDoc(activityRef(db, { id: 'log-1' }), newActivity(EDITOR, { expireAt: '2027-10-23' })));
    await assertSucceeds(setDoc(activityRef(db, { id: 'log-2' }), newActivity(EDITOR, { expireAt })));
  });

  test('받지 않는 필드가 있으면 남길 수 없다', async () => {
    const db = firestoreAs(EDITOR);
    await assertFails(setDoc(activityRef(db), newActivity(EDITOR, { amount: 10000 })));
  });

  test('동작은 영문.영문 형식으로 40자까지 받는다', async () => {
    const db = firestoreAs(EDITOR);
    const write = (id, action) => setDoc(activityRef(db, { id }), newActivity(EDITOR, { action }));
    await assertSucceeds(write('log-1', 'paymentMethod.rename'));
    await assertSucceeds(write('log-2', `entry.${'a'.repeat(34)}`));
    await assertFails(write('log-3', `entry.${'a'.repeat(35)}`));
    await assertFails(write('log-4', 'entry'));
    await assertFails(write('log-5', '항목.추가'));
    await assertFails(write('log-6', 1));
  });

  test('요약은 1~200자다', async () => {
    const db = firestoreAs(EDITOR);
    const write = (id, summary) => setDoc(activityRef(db, { id }), newActivity(EDITOR, { summary }));
    await assertSucceeds(write('log-1', '가'.repeat(200)));
    await assertFails(write('log-2', '가'.repeat(201)));
    await assertFails(write('log-3', ''));
  });

  test('보기 전용과 다른 가계부 사람은 남길 수 없다', async () => {
    await assertSucceeds(setDoc(activityRef(firestoreAs(OWNER), { ledger: VIEWER_LEDGER }), newActivity(OWNER)));
    await assertFails(
      setDoc(activityRef(firestoreAs(VIEWER), { id: 'log-2', ledger: VIEWER_LEDGER }), newActivity(VIEWER)),
    );
    await assertFails(setDoc(activityRef(firestoreAs(OUTSIDER), { id: 'log-3' }), newActivity(OUTSIDER)));
  });

  test('구성원은 보기 전용도 최근 기록을 정해진 개수만큼 읽을 수 있고, 다른 가계부 사람은 읽을 수 없다', async () => {
    await seed((db) =>
      setDoc(activityRef(db, { ledger: VIEWER_LEDGER }), {
        ...newActivity(OWNER),
        at: Timestamp.fromMillis(1000),
      }),
    );
    const recent = (uid) =>
      getDocs(
        query(
          collection(firestoreAs(uid), 'ledgers', VIEWER_LEDGER, 'activity'),
          orderBy('at', 'desc'),
          limit(50),
        ),
      );
    await assertSucceeds(recent(VIEWER));
    await assertSucceeds(recent(OWNER));
    await assertFails(recent(OUTSIDER));
  });

  // 앱은 항목 추가를 기다리지 않는 일괄 쓰기로 해서, 오프라인에서도 기록이 같이 쌓이고 서버가 거부하면 둘 다 빠진다.
  test('항목 추가와 변경 기록을 한 번의 일괄 쓰기로 남기고, 쓸 수 없는 사람이면 둘 다 거부된다', async () => {
    const add = (uid) => {
      const db = firestoreAs(uid);
      const batch = writeBatch(db);
      batch.set(entryRef(db, { ledger: VIEWER_LEDGER, id: `entry-${uid}` }), newEntry(uid));
      batch.set(activityRef(db, { ledger: VIEWER_LEDGER, id: `log-${uid}` }), newActivity(uid));
      return batch.commit();
    };
    await assertSucceeds(add(OWNER));
    await assertFails(add(VIEWER));
  });
});

describe('공휴일', () => {
  function holidayRef(db, year = '2026') {
    return doc(db, 'holidays', year);
  }

  // 공휴일은 Cloud Functions(syncHolidays)가 관리자 권한으로 쓴다. 앱은 읽기만 한다.
  test('로그인한 사람은 누구나 읽고, 로그인하지 않으면 읽을 수 없다', async () => {
    await seed((db) => setDoc(holidayRef(db), { days: { '2026-10-03': '개천절' } }));

    await assertSucceeds(getDoc(holidayRef(firestoreAs(OUTSIDER))));
    await assertSucceeds(getDoc(holidayRef(firestoreAs(VIEWER))));
    await assertFails(getDoc(holidayRef(firestoreAs(null))));
  });

  test('앱에서는 관리자도 공휴일을 쓰거나 지울 수 없고, 목록도 읽을 수 없다', async () => {
    await seed((db) => setDoc(holidayRef(db), { days: { '2026-10-03': '개천절' } }));
    const db = firestoreAs(OWNER);

    await assertFails(setDoc(holidayRef(db, '2027'), { days: { '2027-01-01': '신정' } }));
    await assertFails(updateDoc(holidayRef(db), { days: {} }));
    await assertFails(deleteDoc(holidayRef(db)));
    await assertFails(getDocs(collection(db, 'holidays')));
  });
});

describe('알림 토큰 (users)', () => {
  function userRef(db, uid = OWNER) {
    return doc(db, 'users', uid);
  }

  function tokens(list = ['token-a']) {
    return { fcmTokens: list, updatedAt: serverTimestamp() };
  }

  // 참여 알림을 보내는 함수(notifyMemberJoined)가 관리자 권한으로 읽는다. 앱은 자기 문서만 다룬다.
  test('본인은 자기 토큰 목록을 만들고, 읽고, 고치고, 지운다', async () => {
    const db = firestoreAs(OWNER);

    await assertSucceeds(setDoc(userRef(db), tokens()));
    await assertSucceeds(getDoc(userRef(db)));
    await assertSucceeds(setDoc(userRef(db), tokens(['token-a', 'token-b'])));
    await assertSucceeds(updateDoc(userRef(db), tokens(['token-b'])));
    await assertSucceeds(deleteDoc(userRef(db)));
  });

  test('남의 토큰 목록은 같은 가계부 구성원이라도 읽지도 쓰지도 지우지도 못한다', async () => {
    await seed((db) => setDoc(userRef(db), { fcmTokens: ['token-a'], updatedAt: Timestamp.now() }));
    const db = firestoreAs(EDITOR);

    await assertFails(getDoc(userRef(db)));
    await assertFails(setDoc(userRef(db), tokens(['token-mine'])));
    await assertFails(updateDoc(userRef(db), tokens([])));
    await assertFails(deleteDoc(userRef(db)));
  });

  test('로그인하지 않으면 아무것도 못 하고, 목록 조회는 본인도 못 한다', async () => {
    await seed((db) => setDoc(userRef(db), { fcmTokens: ['token-a'], updatedAt: Timestamp.now() }));

    await assertFails(getDoc(userRef(firestoreAs(null))));
    await assertFails(setDoc(userRef(firestoreAs(null)), tokens()));
    await assertFails(getDocs(collection(firestoreAs(OWNER), 'users')));
  });

  test('토큰 목록과 서버 시간 말고는 받지 않고, 토큰은 다섯 개까지다', async () => {
    const db = firestoreAs(OWNER);

    await assertFails(setDoc(userRef(db), { ...tokens(), email: 'someone@example.com' }));
    await assertFails(setDoc(userRef(db), { fcmTokens: 'token-a', updatedAt: serverTimestamp() }));
    await assertFails(setDoc(userRef(db), { fcmTokens: ['token-a'], updatedAt: Timestamp.now() }));
    await assertFails(setDoc(userRef(db), { updatedAt: serverTimestamp() }));
    await assertSucceeds(setDoc(userRef(db), tokens(['t1', 't2', 't3', 't4', 't5'])));
    await assertFails(setDoc(userRef(db), tokens(['t1', 't2', 't3', 't4', 't5', 't6'])));
  });
});

describe('알림 내역 (users/{uid}/notifications)', () => {
  function noticesRef(db, uid = OWNER) {
    return collection(db, 'users', uid, 'notifications');
  }

  function noticeRef(db, { uid = OWNER, id = 'event-1' } = {}) {
    return doc(noticesRef(db, uid), id);
  }

  function notice(overrides = {}) {
    return {
      type: 'memberJoined',
      ledgerId: LEDGER,
      at: Timestamp.now(),
      expireAt: Timestamp.fromMillis(Date.now() + 90 * DAY),
      ...overrides,
    };
  }

  const recent = (uid, count) =>
    getDocs(query(noticesRef(firestoreAs(uid)), orderBy('at', 'desc'), limit(count)));

  test('본인은 자기 알림 내역을 읽고 지운다', async () => {
    await seed((db) => setDoc(noticeRef(db), notice()));
    const db = firestoreAs(OWNER);

    await assertSucceeds(getDoc(noticeRef(db)));
    await assertSucceeds(recent(OWNER, 50));
    await assertSucceeds(deleteDoc(noticeRef(db)));
  });

  test('목록은 한 번에 50건까지만 읽는다', async () => {
    await seed((db) => setDoc(noticeRef(db), notice()));

    await assertSucceeds(recent(OWNER, 50));
    await assertFails(recent(OWNER, 51));
    await assertFails(getDocs(noticesRef(firestoreAs(OWNER))));
  });

  test('남의 알림 내역은 같은 가계부 구성원이라도, 로그인하지 않아도 읽거나 지울 수 없다', async () => {
    await seed((db) => setDoc(noticeRef(db), notice()));

    for (const uid of [EDITOR, OUTSIDER, null]) {
      const db = firestoreAs(uid);
      await assertFails(getDoc(noticeRef(db)));
      await assertFails(getDocs(query(noticesRef(db), orderBy('at', 'desc'), limit(50))));
      await assertFails(deleteDoc(noticeRef(db)));
    }
  });

  // 서버 함수(notifyMemberJoined, notifyMemberLeft)가 관리자 권한으로 쓴다. 앱이 알림을 지어낼 수 없다.
  test('앱에서는 본인도 상대도 알림을 만들거나 고칠 수 없다', async () => {
    for (const uid of [OWNER, EDITOR, null]) {
      await assertFails(setDoc(noticeRef(firestoreAs(uid), { id: 'made' }), notice()));
    }
    await seed((db) => setDoc(noticeRef(db), notice()));
    for (const uid of [OWNER, EDITOR, null]) {
      const db = firestoreAs(uid);
      await assertFails(updateDoc(noticeRef(db), { type: 'memberLeft' }));
      await assertFails(setDoc(noticeRef(db), notice({ type: 'memberLeft' })));
    }
  });
});

describe('탈퇴 사유 (deletionFeedback)', () => {
  function feedbackRef(db, id = 'feedback-1') {
    return doc(db, 'deletionFeedback', id);
  }

  function feedback(fields = {}) {
    return { reason: 'rarelyUsed', createdAt: serverTimestamp(), ...fields };
  }

  // 회원 탈퇴 페이지에서 고른 이유를 익명으로 남긴다(2026-12-21). 앱은 만들기만 한다.
  test('로그인한 사람은 사유 하나만, 또는 기타와 직접 적은 이유를 남긴다', async () => {
    const db = firestoreAs(OUTSIDER);

    await assertSucceeds(setDoc(feedbackRef(db, 'f1'), feedback()));
    await assertSucceeds(
      setDoc(feedbackRef(db, 'f2'), feedback({ reason: 'other', detail: '가상의 탈퇴 이유' })),
    );
    // 화면의 사유(DeletionReason) 여섯 개를 모두 받는다. 하나라도 빠지면 그 사유는 실제 앱에서 저장되지 않는다.
    const reasons = ['rarelyUsed', 'partnerStopped', 'hardToUse', 'missingFeature', 'switchedApp', 'tooManyErrors'];
    for (const reason of reasons) {
      await assertSucceeds(setDoc(feedbackRef(db, `r-${reason}`), feedback({ reason })));
    }
  });

  test('로그인하지 않으면 남기지 못한다', async () => {
    await assertFails(setDoc(feedbackRef(firestoreAs(null)), feedback()));
  });

  test('누가 남겼는지 알 수 있는 필드나 다른 필드는 받지 않는다', async () => {
    const db = firestoreAs(OUTSIDER);

    await assertFails(setDoc(feedbackRef(db), feedback({ uid: OUTSIDER })));
    await assertFails(setDoc(feedbackRef(db), feedback({ createdBy: OUTSIDER })));
    await assertFails(setDoc(feedbackRef(db), feedback({ email: 'someone@example.com' })));
  });

  test('모르는 사유는 받지 않는다', async () => {
    const db = firestoreAs(OUTSIDER);

    await assertFails(setDoc(feedbackRef(db), feedback({ reason: 'tooExpensive' })));
    await assertFails(setDoc(feedbackRef(db), feedback({ reason: 1 })));
    await assertFails(setDoc(feedbackRef(db), { createdAt: serverTimestamp() }));
  });

  test('직접 적은 이유는 기타일 때만, 1~500자로 받는다', async () => {
    const db = firestoreAs(OUTSIDER);

    await assertFails(setDoc(feedbackRef(db), feedback({ detail: '가상의 탈퇴 이유' })));
    await assertFails(setDoc(feedbackRef(db), feedback({ reason: 'other' })));
    await assertFails(setDoc(feedbackRef(db), feedback({ reason: 'other', detail: '' })));
    await assertFails(setDoc(feedbackRef(db), feedback({ reason: 'other', detail: 3 })));
    await assertSucceeds(
      setDoc(feedbackRef(db, 'f500'), feedback({ reason: 'other', detail: '가'.repeat(500) })),
    );
    await assertFails(
      setDoc(feedbackRef(db, 'f501'), feedback({ reason: 'other', detail: '가'.repeat(501) })),
    );
  });

  test('직접 적은 이유의 길이는 UTF-16 단위로 센다(이모지 하나는 두 칸)', async () => {
    const db = firestoreAs(OUTSIDER);

    // '😀'는 코드 포인트 하나, UTF-16으로는 두 칸이다. 앱의 검사(deletionFeedbackProblemOf)도 같은 단위로 센다.
    await assertSucceeds(
      setDoc(feedbackRef(db, 'e250'), feedback({ reason: 'other', detail: '😀'.repeat(250) })),
    );
    await assertFails(
      setDoc(feedbackRef(db, 'e251'), feedback({ reason: 'other', detail: '😀'.repeat(251) })),
    );
    await assertFails(
      setDoc(feedbackRef(db, 'e500'), feedback({ reason: 'other', detail: '😀'.repeat(500) })),
    );
  });

  test('남긴 시각은 서버 시간이어야 한다', async () => {
    const db = firestoreAs(OUTSIDER);

    await assertFails(setDoc(feedbackRef(db), feedback({ createdAt: Timestamp.now() })));
    await assertFails(setDoc(feedbackRef(db), { reason: 'rarelyUsed' }));
  });

  test('앱에서는 남긴 사람도 읽거나 고치거나 지울 수 없고, 목록도 읽을 수 없다', async () => {
    await seed((db) => setDoc(feedbackRef(db), { reason: 'rarelyUsed', createdAt: Timestamp.now() }));
    const db = firestoreAs(OUTSIDER);

    await assertFails(getDoc(feedbackRef(db)));
    await assertFails(getDocs(collection(db, 'deletionFeedback')));
    await assertFails(updateDoc(feedbackRef(db), { reason: 'hardToUse' }));
    await assertFails(setDoc(feedbackRef(db), feedback({ reason: 'hardToUse' })));
    await assertFails(deleteDoc(feedbackRef(db)));
  });
});

describe('항목 있는 달 목록 (months)', () => {
  // 앱은 그달에 처음 항목을 넣을 때 arrayUnion으로 더하고, 목록이 없던 가계부는 처음 열 때 한 번 모아 적는다.
  test('새 가계부는 빈 목록이나 처음 고른 달 하나로 만들 수 있고, 그 밖의 달 목록으로는 만들 수 없다', async () => {
    const db = firestoreAs(NEWCOMER);
    await assertSucceeds(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'm1')), newLedger(NEWCOMER, { months: [] })));
    // 가계부를 만들 때 고른 첫 달 하나는 같이 받는다(2026-10-29).
    await assertSucceeds(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'm2')), newLedger(NEWCOMER, { months: [MONTH] })));
    await assertFails(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'm3')), newLedger(NEWCOMER, { months: [MONTH, '2026-11'] })));
    await assertFails(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'm4')), newLedger(NEWCOMER, { months: ['2026-13'] })));
    await assertFails(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'm5')), newLedger(NEWCOMER, { months: [202610] })));
    await assertFails(setDoc(ledgerRef(db, ownLedgerId(NEWCOMER, 'm6')), newLedger(NEWCOMER, { months: MONTH })));
  });

  test('관리자와 편집자는 달을 더할 수 있고, 보기 전용과 구성원이 아닌 사람은 못 한다', async () => {
    await assertSucceeds(updateDoc(ledgerRef(firestoreAs(OWNER)), { months: arrayUnion(MONTH) }));
    await assertSucceeds(updateDoc(ledgerRef(firestoreAs(EDITOR)), { months: arrayUnion('2026-11') }));
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(VIEWER), VIEWER_LEDGER), { months: arrayUnion(MONTH) }),
    );
    await assertFails(updateDoc(ledgerRef(firestoreAs(OUTSIDER)), { months: arrayUnion(MONTH) }));
  });

  test('이미 있는 달을 다시 더해도(바뀌지 않음) 된다', async () => {
    await seed((db) => updateDoc(ledgerRef(db), { months: [MONTH] }));
    await assertSucceeds(updateDoc(ledgerRef(firestoreAs(EDITOR)), { months: arrayUnion(MONTH) }));
  });

  test('목록이 없던 가계부에는 여러 달을 한 번에 적을 수 있다', async () => {
    await assertSucceeds(
      updateDoc(ledgerRef(firestoreAs(OWNER)), { months: ['2025-12', '2026-09', MONTH] }),
    );
  });

  test('달을 빼거나, 달 모양이 아니거나, 같은 달이 두 번이거나, 다른 칸을 같이 고치면 안 된다', async () => {
    await seed((db) => updateDoc(ledgerRef(db), { months: ['2026-09', MONTH] }));
    const db = firestoreAs(OWNER);
    await assertFails(updateDoc(ledgerRef(db), { months: arrayRemove('2026-09') }));
    await assertFails(updateDoc(ledgerRef(db), { months: ['2026-09', MONTH, '2026-13'] }));
    await assertFails(updateDoc(ledgerRef(db), { months: ['2026-09', MONTH, 202611] }));
    await assertFails(updateDoc(ledgerRef(db), { months: ['2026-09', MONTH, MONTH] }));
    await assertFails(updateDoc(ledgerRef(db), { months: 'all' }));
    await assertFails(
      updateDoc(ledgerRef(db), {
        months: arrayUnion('2026-11'),
        name: '새 이름',
        updatedAt: serverTimestamp(),
      }),
    );
  });

  test('달 목록은 1,200개까지만 적을 수 있다', async () => {
    // 1000-01부터 겹치지 않는 달을 [count]개 만든다.
    const months = (count) =>
      Array.from({ length: count }, (_, i) => {
        const year = 1000 + Math.floor(i / 12);
        return `${year}-${String((i % 12) + 1).padStart(2, '0')}`;
      });
    await assertSucceeds(updateDoc(ledgerRef(firestoreAs(OWNER)), { months: months(1200) }));
    await assertFails(
      updateDoc(ledgerRef(firestoreAs(OWNER), SOLO_LEDGER), { months: months(1201) }),
    );
  });

  test('항목 추가와 달 더하기를 한 번의 일괄 쓰기로 하고, 쓸 수 없는 사람이면 둘 다 거부된다', async () => {
    const add = (uid) => {
      const db = firestoreAs(uid);
      const batch = writeBatch(db);
      batch.set(entryRef(db, { ledger: VIEWER_LEDGER, id: `entry-${uid}` }), newEntry(uid));
      batch.update(ledgerRef(db, VIEWER_LEDGER), { months: arrayUnion(MONTH) });
      return batch.commit();
    };
    await assertSucceeds(add(OWNER));
    await assertFails(add(VIEWER));
  });
});
