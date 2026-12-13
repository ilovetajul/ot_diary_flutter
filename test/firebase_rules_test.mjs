import { readFile } from 'node:fs/promises';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import { ref as databaseRef, set as databaseSet, get as databaseGet } from 'firebase/database';
import { ref as storageRef, uploadBytes } from 'firebase/storage';

const databaseRules = await readFile('database.rules.json', 'utf8');
const storageRules = await readFile('storage.rules', 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-otdiary',
  database: { rules: databaseRules },
  storage: { rules: storageRules },
});

let passed = 0;
const failed = [];

async function check(name, fn) {
  try {
    await fn();
    passed++;
    process.stdout.write(`PASS ${name}\n`);
  } catch (error) {
    failed.push({ name, error });
    process.stderr.write(`FAIL ${name}: ${error?.stack ?? error}\n`);
  }
}

try {
  const unauthDb = env.unauthenticatedContext().database();
  const user1Db = env.authenticatedContext('user1').database();
  const user2Db = env.authenticatedContext('user2').database();
  const profile = {
    name: 'Emulator Test',
    idNo: 'T-01',
    basic: 12000,
    allowance: 1000,
    rate: 60,
    email: 'test@example.com',
  };

  await check('unauthenticated read/write denied', async () => {
    await assertFails(databaseGet(databaseRef(unauthDb, 'users/user1/profile')));
    await assertFails(databaseSet(databaseRef(unauthDb, 'users/user1/profile'), profile));
  });

  await check('own UID profile and decimal OT allowed', async () => {
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/profile'), profile));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/ot/2026_11/1'), 3.5));
  });

  await check('profile rejects password, token and unknown fields', async () => {
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/password'), 'must-not-store'));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/refreshToken'), 'must-not-store'));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/unknownField'), 'not-allowed'));
  });

  await check('profile numeric and text limits enforced', async () => {
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/profile/basic'), 100000000));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/basic'), 100000001));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/profile/allowance'), 100000000));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/allowance'), 100000001));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/profile/rate'), 1000000));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/rate'), 1000001));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/profile/name'), 'A'.repeat(100)));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/name'), 'A'.repeat(101)));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/profile/email'), 'a'.repeat(245) + '@x.com'));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/profile/email'), 'a'.repeat(250) + '@x.com'));
  });

  await check('foreign UID read/write denied', async () => {
    await assertFails(databaseGet(databaseRef(user1Db, 'users/user2/profile')));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user2/ot/2026_11/1'), 2));
  });

  await check('invalid OT hours rejected', async () => {
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/ot/2026_11/2'), 25));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/ot/2026_11/3'), -1));
  });

  await check('impossible OT date, month and non-leap February 29 rejected', async () => {
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/ot/2026_02/30'), 3));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/ot/2026_13/1'), 3));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/ot/2024_02/29'), 3));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/ot/2025_02/29'), 3));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/ot/2100_02/29'), 3));
  });

  await check('monthly target range validated', async () => {
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/settings/monthlyTargets/2026_11'), 120));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/settings/monthlyTargets/2026_11'), 745));
  });

  await check('holiday add, tombstone and calendar validation', async () => {
    const path = 'users/user1/settings/holidays/2026_11/2026_11_30';
    await assertSucceeds(databaseSet(databaseRef(user1Db, path), true));
    await assertSucceeds(databaseSet(databaseRef(user1Db, path), false));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/settings/holidays/2024_02/2024_02_29'), true));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/settings/holidays/2025_02/2025_02_29'), true));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/settings/holidays/2100_02/2100_02_29'), true));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/settings/holidays/2026_04/2026_04_31'), true));
    await assertFails(databaseSet(databaseRef(user1Db, 'users/user1/settings/holidays/2026_11/2026_11_31'), true));
    await assertSucceeds(databaseSet(databaseRef(user1Db, 'users/user1/settings/holidayMigrationComplete'), true));
  });

  const user1Storage = env.authenticatedContext('user1').storage();
  const user2Storage = env.authenticatedContext('user2').storage();
  const jpg = new Uint8Array([0xff, 0xd8, 0xff, 0xd9]);

  await check('owner profile photo upload allowed', async () => {
    await assertSucceeds(uploadBytes(storageRef(user1Storage, 'users/user1/profile/avatar.jpg'), jpg, {
      contentType: 'image/jpeg',
    }));
  });

  await check('foreign UID profile photo denied', async () => {
    await assertFails(uploadBytes(storageRef(user1Storage, 'users/user2/profile/avatar.jpg'), jpg, {
      contentType: 'image/jpeg',
    }));
  });

  await check('wrong photo filename and MIME type denied', async () => {
    await assertFails(uploadBytes(storageRef(user1Storage, 'users/user1/profile/photo.jpg'), jpg, {
      contentType: 'image/jpeg',
    }));
    await assertFails(uploadBytes(storageRef(user1Storage, 'users/user1/profile/avatar.jpg'), jpg, {
      contentType: 'text/plain',
    }));
  });

  await check('profile photo at or above 5 MiB denied', async () => {
    const tooLarge = new Uint8Array(5 * 1024 * 1024);
    await assertFails(uploadBytes(storageRef(user1Storage, 'users/user1/profile/avatar.png'), tooLarge, {
      contentType: 'image/png',
    }));
  });

  await check('unauthenticated profile photo access denied', async () => {
    const unauthStorage = env.unauthenticatedContext().storage();
    await assertFails(uploadBytes(storageRef(unauthStorage, 'users/user1/profile/avatar.jpg'), jpg, {
      contentType: 'image/jpeg',
    }));
  });
} finally {
  await env.cleanup();
}

process.stdout.write(`Firebase Rules Emulator Tests: ${passed} PASS, ${failed.length} FAIL\n`);
if (failed.length > 0) process.exitCode = 1;
