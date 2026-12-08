// Storage 보안 규칙 테스트(구성원 프로필 사진). Firestore와 Storage 에뮬레이터를 같이 띄워 교차 서비스 규칙을 실제로 평가한다.
// 프로젝트 루트에서 실행한다:
//   firebase emulators:exec --only firestore,storage --project demo-shared-ledger "npm --prefix firestore-tests run test:storage"
// 파일 이름이 *.test.js가 아니라서 `npm test`(node --test 자동 탐색)에는 들어가지 않는다.
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { Timestamp, deleteDoc, deleteField, doc, setDoc, updateDoc } from 'firebase/firestore';
import { deleteObject, getBytes, getMetadata, listAll, ref, uploadBytes } from 'firebase/storage';

const PROJECT = 'demo-shared-ledger';
const OWNER = 'owner-uid';
const EDITOR = 'editor-uid';
const VIEWER = 'viewer-uid';
const OUTSIDER = 'outsider-uid';
const NEWCOMER = 'newcomer-uid';

const LEDGER = 'ledger-1'; // 관리자(owner 자리) + 편집자(partner 자리)
const VIEWER_LEDGER = 'ledger-viewer'; // 관리자 + 보기 전용
const OTHER_LEDGER = 'ledger-2'; // OUTSIDER 혼자
const REV_A = '0123456789abcdef0123456789abcdef';
const REV_B = 'fedcba9876543210fedcba9876543210';
const MAX_BYTES = 512 * 1024;

let env;

before(async () => {
  // 에뮬레이터 없이 돌면 아무것도 평가하지 못하고 넘어가지 않게, 두 서비스가 모두 떠 있어야 시작한다.
  for (const name of ['FIRESTORE_EMULATOR_HOST', 'FIREBASE_STORAGE_EMULATOR_HOST']) {
    if (!process.env[name]) {
      throw new Error(`${name}가 없다. firebase emulators:exec --only firestore,storage 로 실행한다`);
    }
  }
  env = await initializeTestEnvironment({
    projectId: PROJECT,
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
    storage: {
      rules: readFileSync(new URL('../storage.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await clearAllObjects();
  await seedLedger(LEDGER, ledgerData(OWNER, { [EDITOR]: 'editor' }));
  await seedLedger(VIEWER_LEDGER, ledgerData(OWNER, { [VIEWER]: 'viewer' }));
  await seedLedger(OTHER_LEDGER, ledgerData(OUTSIDER, {}));
});

// clearStorage()는 맨 위 폴더의 파일만 지워서, 하위 폴더까지 모두 지운다.
async function clearAllObjects() {
  await env.withSecurityRulesDisabled(async (context) => {
    const storage = context.storage();
    const removeUnder = async (folder) => {
      const { items, prefixes } = await listAll(folder);
      await Promise.all(items.map((item) => deleteObject(item)));
      for (const prefix of prefixes) await removeUnder(prefix);
    };
    await removeUnder(ref(storage));
  });
}

function ledgerData(ownerUid, roles, fields = {}) {
  return {
    name: '우리 가계부',
    ownerUid,
    roles,
    memberUids: [ownerUid, ...Object.keys(roles)],
    createdAt: Timestamp.fromMillis(0),
    updatedAt: Timestamp.fromMillis(0),
    ...fields,
  };
}

function seedLedger(id, data) {
  return env.withSecurityRulesDisabled((context) => setDoc(doc(context.firestore(), 'ledgers', id), data));
}

// 이름표를 넣는다. [photo]가 있으면 그 사진을 가리킨다.
function seedMember(ledger, slot, photo) {
  return env.withSecurityRulesDisabled((context) =>
    setDoc(doc(context.firestore(), 'ledgers', ledger, 'members', slot), {
      name: '하늘',
      createdBy: OWNER,
      updatedBy: OWNER,
      createdAt: Timestamp.fromMillis(0),
      updatedAt: Timestamp.fromMillis(0),
      ...(photo ? { photo } : {}),
    }),
  );
}

function photoPath(ledger, slot, uid, revision, file = 'avatar.png') {
  return `ledger-profile-images/${ledger}/${slot}/${uid}/${revision}/${file}`;
}

function png(size = 64) {
  return new Uint8Array(size).fill(7);
}

const PNG = { contentType: 'image/png' };

// 규칙을 끄고 사진 파일을 넣는다. 이름표 포인터는 따로 넣는다(seedMember).
function seedObject(path) {
  return env.withSecurityRulesDisabled((context) => uploadBytes(ref(context.storage(), path), png(), PNG));
}

// 사진 파일과, 그 파일을 가리키는 이름표를 같이 넣는다.
async function seedPhoto(ledger, slot, uid, revision = REV_A) {
  await seedObject(photoPath(ledger, slot, uid, revision));
  await seedMember(ledger, slot, { uid, revision });
}

function storageAs(uid) {
  const context = uid ? env.authenticatedContext(uid) : env.unauthenticatedContext();
  return context.storage();
}

function read(uid, path) {
  return getBytes(ref(storageAs(uid), path), MAX_BYTES);
}

function upload(uid, path, bytes = png(), metadata = PNG) {
  return uploadBytes(ref(storageAs(uid), path), bytes, metadata);
}

function remove(uid, path) {
  return deleteObject(ref(storageAs(uid), path));
}

describe('프로필 사진 읽기', () => {
  test('같은 가계부의 두 구성원은 이름표가 가리키는 사진을 읽는다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER);
    await seedPhoto(LEDGER, 'partner', EDITOR);
    for (const uid of [OWNER, EDITOR]) {
      await assertSucceeds(read(uid, photoPath(LEDGER, 'owner', OWNER, REV_A)));
      await assertSucceeds(read(uid, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
    }
  });

  test('보기 전용도 같은 가계부의 사진을 읽는다', async () => {
    await seedPhoto(VIEWER_LEDGER, 'owner', OWNER);
    await assertSucceeds(read(VIEWER, photoPath(VIEWER_LEDGER, 'owner', OWNER, REV_A)));
    await assertSucceeds(getMetadata(ref(storageAs(VIEWER), photoPath(VIEWER_LEDGER, 'owner', OWNER, REV_A))));
  });

  test('다른 가계부 사람과 로그인하지 않은 사람은 읽을 수 없다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER);
    const path = photoPath(LEDGER, 'owner', OWNER, REV_A);
    await assertFails(read(OUTSIDER, path));
    await assertFails(read(null, path));
    await assertSucceeds(read(EDITOR, path));
  });

  test('다른 가계부의 사진은 그 가계부 구성원만 읽는다', async () => {
    await seedPhoto(OTHER_LEDGER, 'owner', OUTSIDER);
    const path = photoPath(OTHER_LEDGER, 'owner', OUTSIDER, REV_A);
    await assertFails(read(OWNER, path));
    await assertSucceeds(read(OUTSIDER, path));
  });

  test('폴더 목록은 구성원도 볼 수 없다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER);
    const storage = storageAs(OWNER);
    await assertFails(listAll(ref(storage, `ledger-profile-images/${LEDGER}/owner/${OWNER}/${REV_A}`)));
    await assertFails(listAll(ref(storage, `ledger-profile-images/${LEDGER}`)));
  });

  test('이름표에 포인터가 없으면 파일이 남아 있어도 읽을 수 없다', async () => {
    await seedObject(photoPath(LEDGER, 'owner', OWNER, REV_A));
    await seedMember(LEDGER, 'owner');
    await assertFails(read(EDITOR, photoPath(LEDGER, 'owner', OWNER, REV_A)));
  });

  test('이름표 문서가 없으면 읽을 수 없다', async () => {
    await seedObject(photoPath(LEDGER, 'owner', OWNER, REV_A));
    await assertFails(read(EDITOR, photoPath(LEDGER, 'owner', OWNER, REV_A)));
  });

  test('사진을 지워 포인터가 없어지면 지난 파일을 읽을 수 없다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER);
    const path = photoPath(LEDGER, 'owner', OWNER, REV_A);
    await assertSucceeds(read(EDITOR, path));
    await env.withSecurityRulesDisabled((context) =>
      updateDoc(doc(context.firestore(), 'ledgers', LEDGER, 'members', 'owner'), { photo: deleteField() }),
    );
    await assertFails(read(EDITOR, path));
  });

  test('사진을 바꾸면 새 사진만 읽고, 바꾸기 전 파일은 읽을 수 없다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER, REV_A);
    await seedPhoto(LEDGER, 'owner', OWNER, REV_B);
    await assertFails(read(EDITOR, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await assertSucceeds(read(EDITOR, photoPath(LEDGER, 'owner', OWNER, REV_B)));
  });

  test('다른 자리의 포인터나 경로의 uid가 다르면 읽을 수 없다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER);
    // 파일은 partner 자리 경로에 있지만 partner 이름표는 그 파일을 가리키지 않는다.
    await seedObject(photoPath(LEDGER, 'partner', OWNER, REV_A));
    await assertFails(read(EDITOR, photoPath(LEDGER, 'partner', OWNER, REV_A)));
    // 포인터는 owner 자리의 OWNER를 가리키는데 경로 uid가 EDITOR다.
    await seedObject(photoPath(LEDGER, 'owner', EDITOR, REV_A));
    await assertFails(read(OWNER, photoPath(LEDGER, 'owner', EDITOR, REV_A)));
    await assertSucceeds(read(EDITOR, photoPath(LEDGER, 'owner', OWNER, REV_A)));
  });

  test('나간 사람의 사진은 포인터가 남아 있어도 남은 사람이 읽을 수 없다', async () => {
    await seedPhoto(LEDGER, 'partner', EDITOR);
    const path = photoPath(LEDGER, 'partner', EDITOR, REV_A);
    await assertSucceeds(read(OWNER, path));
    // 편집자가 스스로 나간다.
    await seedLedger(LEDGER, ledgerData(OWNER, {}));
    await assertFails(read(OWNER, path));
    // 나간 사람도 더는 읽지 못한다.
    await assertFails(read(EDITOR, path));
  });

  test('관리자를 넘겨받아 partner 자리에 앉은 관리자의 사진은 남은 구성원이 읽는다', async () => {
    await seedLedger(LEDGER, ledgerData(EDITOR, { [NEWCOMER]: 'editor' }, { ownerSlot: 'partner' }));
    await seedPhoto(LEDGER, 'partner', EDITOR);
    // 나간 OWNER가 남긴 owner 자리의 사진.
    await seedPhoto(LEDGER, 'owner', OWNER);
    await assertSucceeds(read(NEWCOMER, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
    await assertFails(read(NEWCOMER, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await assertFails(read(OWNER, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
  });

  test('혼자 쓰던 관리자가 나가 구성원이 비면 아무도 읽을 수 없다', async () => {
    await seedLedger(LEDGER, ledgerData(OWNER, {}));
    await seedPhoto(LEDGER, 'owner', OWNER);
    const path = photoPath(LEDGER, 'owner', OWNER, REV_A);
    await assertSucceeds(read(OWNER, path));
    await seedLedger(LEDGER, ledgerData(OWNER, {}, { memberUids: [] }));
    await assertFails(read(OWNER, path));
  });

  test('가계부 문서가 없으면 읽을 수 없다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER);
    await env.withSecurityRulesDisabled((context) => deleteDoc(doc(context.firestore(), 'ledgers', LEDGER)));
    await assertFails(read(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_A)));
  });
});

describe('프로필 사진 올리기', () => {
  test('관리자와 편집자는 자기 자리, 자기 uid 경로에 PNG를 올린다', async () => {
    await assertSucceeds(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await assertSucceeds(upload(EDITOR, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
  });

  test('다른 자리나 다른 uid 경로에는 올릴 수 없다', async () => {
    await assertFails(upload(EDITOR, photoPath(LEDGER, 'owner', EDITOR, REV_A)));
    await assertFails(upload(EDITOR, photoPath(LEDGER, 'partner', OWNER, REV_A)));
    await assertFails(upload(OWNER, photoPath(LEDGER, 'partner', OWNER, REV_A)));
    await assertSucceeds(upload(EDITOR, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
  });

  test('보기 전용은 자기 자리에 올리고, 다른 가계부 사람과 로그인하지 않은 사람은 올릴 수 없다', async () => {
    // 보기 전용도 자기 사진은 자기 것이다(2026-12-08). firestore.rules의 ownProfileSlot과 같은 계산이다.
    await assertSucceeds(upload(VIEWER, photoPath(VIEWER_LEDGER, 'partner', VIEWER, REV_A)));
    await assertFails(upload(OUTSIDER, photoPath(LEDGER, 'partner', OUTSIDER, REV_A)));
    await assertFails(upload(null, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
    await assertSucceeds(upload(OWNER, photoPath(VIEWER_LEDGER, 'owner', OWNER, REV_A)));
  });

  test('512 KiB까지 올리고, 비었거나 그보다 크면 올릴 수 없다', async () => {
    await assertSucceeds(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_A), png(MAX_BYTES)));
    await assertFails(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_B), png(MAX_BYTES + 1)));
    await assertFails(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_B), new Uint8Array(0)));
  });

  test('PNG가 아니면 올릴 수 없다', async () => {
    const path = photoPath(LEDGER, 'owner', OWNER, REV_A);
    await assertFails(upload(OWNER, path, png(), { contentType: 'image/jpeg' }));
    await assertFails(upload(OWNER, path, png(), { contentType: 'text/html' }));
    await assertSucceeds(upload(OWNER, path, png(), PNG));
  });

  test('정해진 경로 모양이 아니면 올릴 수 없다', async () => {
    for (const path of [
      photoPath(LEDGER, 'third', OWNER, REV_A),
      photoPath(LEDGER, 'owner', OWNER, REV_A.toUpperCase()),
      photoPath(LEDGER, 'owner', OWNER, REV_A.slice(1)),
      photoPath(LEDGER, 'owner', OWNER, REV_A, 'avatar.jpg'),
      photoPath(LEDGER, 'owner', OWNER, REV_A, 'other.png'),
      `ledger-profile-images/${LEDGER}/owner/${OWNER}/avatar.png`,
      `profile/${OWNER}/avatar.png`,
    ]) {
      await assertFails(upload(OWNER, path));
    }
    await assertSucceeds(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_A)));
  });

  test('이미 있는 파일에 덮어쓸 수 없다', async () => {
    const path = photoPath(LEDGER, 'owner', OWNER, REV_A);
    await assertSucceeds(upload(OWNER, path));
    await assertFails(upload(OWNER, path));
    await assertSucceeds(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_B)));
  });

  test('관리자를 넘겨받아 partner 자리에 앉은 관리자는 partner 자리에만 올린다', async () => {
    await seedLedger(LEDGER, ledgerData(EDITOR, { [NEWCOMER]: 'editor' }, { ownerSlot: 'partner' }));
    await assertSucceeds(upload(EDITOR, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
    await assertFails(upload(EDITOR, photoPath(LEDGER, 'owner', EDITOR, REV_A)));
    await assertSucceeds(upload(NEWCOMER, photoPath(LEDGER, 'owner', NEWCOMER, REV_A)));
  });

  test('나간 사람과 구성원이 빈 가계부의 옛 관리자는 올릴 수 없다', async () => {
    await seedLedger(LEDGER, ledgerData(OWNER, {}));
    await assertFails(upload(EDITOR, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
    await assertSucceeds(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await seedLedger(LEDGER, ledgerData(OWNER, {}, { memberUids: [] }));
    await assertFails(upload(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_B)));
  });

  test('없는 가계부에는 올릴 수 없다', async () => {
    await assertFails(upload(OWNER, photoPath('no-ledger', 'owner', OWNER, REV_A)));
  });
});

describe('프로필 사진 지우기', () => {
  test('자기 사진은 바꾸기 전 파일과 이름표에 잇지 못한 파일까지 지울 수 있다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER, REV_B);
    // 바꾸기 전 파일(포인터가 가리키지 않음)
    await seedObject(photoPath(LEDGER, 'owner', OWNER, REV_A));
    await assertSucceeds(remove(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await assertSucceeds(remove(OWNER, photoPath(LEDGER, 'owner', OWNER, REV_B)));
  });

  test('다른 사람의 사진이나 다른 자리의 파일은 지울 수 없다', async () => {
    await seedPhoto(LEDGER, 'owner', OWNER);
    await seedPhoto(LEDGER, 'partner', EDITOR);
    await assertFails(remove(EDITOR, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await assertFails(remove(OWNER, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
    await assertFails(remove(OUTSIDER, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await assertFails(remove(null, photoPath(LEDGER, 'owner', OWNER, REV_A)));
    await assertSucceeds(remove(EDITOR, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
  });

  test('보기 전용은 자기 파일을 지우고, 나간 사람은 자기 uid 경로의 파일도 지울 수 없다', async () => {
    await seedObject(photoPath(VIEWER_LEDGER, 'partner', VIEWER, REV_A));
    await assertSucceeds(remove(VIEWER, photoPath(VIEWER_LEDGER, 'partner', VIEWER, REV_A)));
    await seedPhoto(LEDGER, 'partner', EDITOR);
    await seedLedger(LEDGER, ledgerData(OWNER, {}));
    await assertFails(remove(EDITOR, photoPath(LEDGER, 'partner', EDITOR, REV_A)));
  });
});
