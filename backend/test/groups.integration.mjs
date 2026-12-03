// Uses a throwaway local database; never modifies the configured application database.
import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { readFile, writeFile, unlink } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createRequire } from 'node:module';
import { spawnSync } from 'node:child_process';
const require = createRequire(import.meta.url);
try {
  process.loadEnvFile('.env');
} catch {
  /* CI supplies configuration. */
}
const { PrismaClient } = require('@prisma/client');
const source = new URL(
  process.env.GROUPS_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '',
);
assert.ok(
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname),
  'Requires local PostgreSQL',
);
const suffix = randomBytes(8).toString('hex');
const databaseName = `fm_groups_test_${suffix}`;
const baselineFile = join(tmpdir(), `fm-groups-baseline-${suffix}.prisma`);
const masterUrl = new URL(source);
masterUrl.pathname = '/postgres';
masterUrl.search = '';
const testUrl = new URL(source);
testUrl.pathname = `/${databaseName}`;
testUrl.search = '';
const master = new PrismaClient({ datasourceUrl: masterUrl.toString() });
let created = false,
  database,
  app;
let stage = 'create database and apply group migration';
function prismaCommand(args) {
  const result = spawnSync(
    process.execPath,
    ['node_modules/prisma/build/index.js', ...args],
    {
      env: { ...process.env, DATABASE_URL: testUrl.toString() },
      encoding: 'utf8',
      timeout: 60000,
    },
  );
  assert.equal(
    result.status,
    0,
    `Isolated Prisma ${args[0]} failed: ${result.stderr.replaceAll(testUrl.toString(), '[test database]')}`,
  );
}
try {
  await master.$executeRawUnsafe(`CREATE DATABASE "${databaseName}"`);
  created = true;
  // Old history includes a SQLite migration. Build the pre-groups baseline, then apply
  // the actual new PostgreSQL migration (including CHECK constraints).
  let baseline = await readFile('prisma/schema.prisma', 'utf8');
  for (const name of [
    'FamilyGroup',
    'GroupMember',
    'GroupInvitation',
    'SharedWallet',
    'GroupContribution',
    'SharedBudget',
    'GroupExpense',
    'GroupExpenseShare',
    'GroupSettlement',
    'GroupActivity',
    'GroupMutation',
  ]) {
    baseline = baseline.replace(
      new RegExp(`model ${name} \\{[\\s\\S]*?^\\}`, 'm'),
      '',
    );
  }
  baseline = baseline
    .replace(/^\s*ownedGroups\s+FamilyGroup\[\].*$/m, '')
    .replace(/^\s*groupMemberships\s+GroupMember\[\].*$/m, '');
  await writeFile(baselineFile, baseline);
  prismaCommand(['db', 'push', '--schema', baselineFile, '--skip-generate']);
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261203000000_family_groups/migration.sql',
  ]);
  process.env.DATABASE_URL = testUrl.toString();
  process.env.JWT_SECRET = randomBytes(32).toString('hex');
  process.env.MFA_ENCRYPTION_KEY = randomBytes(32).toString('base64');
  process.env.SMTP_HOST = '';
  process.env.MAIL_FROM = '';
  process.env.FCM_ENABLED = 'false';
  process.env.NODE_ENV = 'test';
  const { NestFactory } = require('@nestjs/core');
  const { ValidationPipe } = require('@nestjs/common');
  const { AppModule } = require('../dist/app.module.js');
  app = await NestFactory.create(AppModule, { logger: false });
  app.setGlobalPrefix('api/v1');
  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      transform: true,
      forbidNonWhitelisted: true,
    }),
  );
  await app.listen(0, '127.0.0.1');
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  const base = `${await app.getUrl()}/api/v1`;
  const password = 'FixturePassword!123';
  async function call(path, session, body, method) {
    const response = await fetch(`${base}/${path}`, {
      method: method ?? (body === undefined ? 'GET' : 'POST'),
      headers: {
        'Content-Type': 'application/json',
        ...(session ? { Authorization: `Bearer ${session.accessToken}` } : {}),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return { status: response.status, data: await response.json() };
  }
  async function ok(path, session, body, method) {
    const response = await call(path, session, body, method);
    assert.ok(
      response.status < 300,
      `${path}: ${response.status} ${JSON.stringify(response.data)}`,
    );
    return response.data;
  }
  async function register(name) {
    const session = await ok('auth/register', null, {
      email: `${name}@example.invalid`,
      fullName: name,
      password,
    });
    await database.user.update({
      where: { id: session.user.id },
      data: { emailVerified: true },
    });
    return session;
  }
  const owner = await register('owner');
  const alice = await register('alice');
  const bob = await register('bob');
  const manager = await register('manager');
  const outsider = await register('outsider');
  const group = await ok('groups', owner, {
    name: 'Household',
    currency: 'VND',
  });
  const path = `groups/${group.id}`;
  const detail = () => ok(path, owner);
  const privateWallet = await ok('wallets', owner, {
    name: 'PRIVATE WALLET',
    balance: 200,
    currency: 'VND',
  });
  const privateId = privateWallet.data?.id ?? privateWallet.id;
  assert.equal((await call(path, null)).status, 401);
  assert.equal((await call(path, outsider)).status, 404);
  assert.equal(
    (await call('groups', owner, { name: '  ', currency: 'VND' })).status,
    400,
  );
  assert.equal(
    (
      await call(
        `${path}/budget`,
        owner,
        { month: 13, year: 2026, limitAmount: 100 },
        'PUT',
      )
    ).status,
    400,
  );
  stage = 'invitation ownership, expiry, revocation and role permissions';
  async function invite(session) {
    return ok(`${path}/invitations`, owner, { email: session.user.email });
  }
  let invitation = await invite(alice);
  await database.user.update({
    where: { id: alice.user.id },
    data: { emailVerified: false },
  });
  assert.deepEqual(await ok('groups/invitations', alice), []);
  assert.equal(
    (await call(`groups/invitations/${invitation.id}/accept`, alice, {}))
      .status,
    403,
  );
  await database.user.update({
    where: { id: alice.user.id },
    data: { emailVerified: true },
  });
  assert.equal(
    (await call(`groups/invitations/${invitation.id}/accept`, bob, {})).status,
    404,
  );
  await database.groupInvitation.update({
    where: { id: invitation.id },
    data: { expiresAt: new Date(0) },
  });
  assert.equal(
    (await call(`groups/invitations/${invitation.id}/accept`, alice, {}))
      .status,
    404,
  );
  invitation = await invite(alice);
  await ok(`${path}/invitations/${invitation.id}`, owner, undefined, 'DELETE');
  assert.equal(
    (await call(`groups/invitations/${invitation.id}/accept`, alice, {}))
      .status,
    404,
  );
  for (const session of [alice, bob, manager]) {
    const invitation = await invite(session);
    await ok(`groups/invitations/${invitation.id}/accept`, session, {});
  }
  let state = await detail();
  const memberId = (session) =>
    state.members.find((m) => m.userId === session.user.id).id;
  const ownerId = memberId(owner),
    aliceId = memberId(alice),
    bobId = memberId(bob),
    managerId = memberId(manager);
  assert.ok(!JSON.stringify(await ok(path, alice)).includes('PRIVATE WALLET'));
  assert.equal((await call(`wallets/${privateId}`, alice)).status, 404);
  assert.equal(
    (await call(`${path}/wallets`, alice, { name: 'Denied' })).status,
    403,
  );
  assert.equal(
    (
      await call(
        `${path}/members/${bobId}`,
        alice,
        { role: 'MANAGER' },
        'PATCH',
      )
    ).status,
    403,
  );
  await ok(`${path}/members/${managerId}`, owner, { role: 'MANAGER' }, 'PATCH');
  const wallet = await ok(`${path}/wallets`, manager, {
    name: 'Household fund',
  });
  await ok(
    `${path}/budget`,
    manager,
    { month: 12, year: 2026, limitAmount: 100 },
    'PUT',
  );
  assert.equal(
    (await call(`${path}/transfer-ownership`, manager, { memberId: managerId }))
      .status,
    403,
  );
  console.log(
    'PASS invitation expiry, recipient validation, revocation, personal isolation and role permissions',
  );

  stage = 'shared fund idempotency, atomic overspend and resource isolation';
  const contribution = { amount: 100, requestId: randomUUID() };
  const contributions = await Promise.all([
    ok(`${path}/wallets/${wallet.id}/contributions`, alice, contribution),
    ok(`${path}/wallets/${wallet.id}/contributions`, alice, contribution),
  ]);
  assert.equal(contributions[0].id, contributions[1].id);
  assert.equal(Number((await detail()).wallets[0].balance), 100);
  assert.equal((await call(path, owner, undefined, 'DELETE')).status, 400);
  assert.equal(
    (
      await call(`${path}/wallets/${wallet.id}/contributions`, alice, {
        ...contribution,
        amount: 101,
      })
    ).status,
    409,
  );
  assert.equal(
    (
      await call(`${path}/wallets/${wallet.id}/contributions`, alice, {
        amount: -1,
        requestId: randomUUID(),
      })
    ).status,
    400,
  );
  const foreignGroup = await ok('groups', outsider, {
    name: 'Other group',
    currency: 'USD',
  });
  const foreignWallet = await ok(
    `groups/${foreignGroup.id}/wallets`,
    outsider,
    { name: 'Other fund' },
  );
  assert.equal(
    (
      await call(`${path}/wallets/${foreignWallet.id}/contributions`, alice, {
        amount: 5,
        requestId: randomUUID(),
      })
    ).status,
    404,
  );
  const expenseBase = {
    title: 'Groceries',
    expenseDate: '2026-12-03T00:00:00.000Z',
  };
  assert.equal(
    (
      await call(`${path}/expenses`, alice, {
        ...expenseBase,
        walletId: foreignWallet.id,
        amount: 5,
        requestId: randomUUID(),
      })
    ).status,
    404,
  );
  const sharedExpense = await ok(`${path}/expenses`, alice, {
    ...expenseBase,
    walletId: wallet.id,
    amount: 30,
    requestId: randomUUID(),
  });
  const competing = await Promise.all(
    [70, 70].map((amount) =>
      call(`${path}/expenses`, alice, {
        ...expenseBase,
        walletId: wallet.id,
        amount,
        requestId: randomUUID(),
      }),
    ),
  );
  assert.deepEqual(competing.map((r) => r.status).sort(), [201, 400]);
  assert.equal(Number((await detail()).wallets[0].balance), 0);
  await ok(
    `${path}/budget`,
    manager,
    { month: 12, year: 2026, limitAmount: 125 },
    'PUT',
  );
  assert.equal((await detail()).budgets[0].status, 'WARNING');
  await ok(
    `${path}/budget`,
    manager,
    { month: 12, year: 2026, limitAmount: 100 },
    'PUT',
  );
  assert.equal((await detail()).budgets[0].status, 'EXCEEDED');
  assert.equal(
    await database.groupExpense.count({
      where: { groupId: group.id, walletId: wallet.id },
    }),
    2,
  );
  console.log(
    'PASS duplicate contributions, concurrent overspend rollback, scoped wallet references and applied migration',
  );

  stage =
    'equal shares, edit permissions, budget thresholds and settlement idempotency';
  const expenseBody = {
    ...expenseBase,
    amount: 90,
    memberIds: [ownerId, aliceId, bobId],
    requestId: randomUUID(),
  };
  const expense = await ok(`${path}/expenses`, owner, expenseBody);
  assert.equal(
    (
      await ok(
        `${path}/expenses`,
        owner,
        Object.fromEntries(Object.entries(expenseBody).reverse()),
      )
    ).id,
    expense.id,
  );
  assert.equal(
    (
      await call(`${path}/expenses`, owner, {
        ...expenseBody,
        requestId: randomUUID(),
        memberIds: [ownerId, ownerId],
      })
    ).status,
    400,
  );
  assert.equal(
    (
      await call(
        `${path}/expenses/${expense.id}`,
        bob,
        { title: 'Denied edit' },
        'PATCH',
      )
    ).status,
    403,
  );
  assert.equal(
    (
      await call(
        `${path}/expenses/${expense.id}`,
        owner,
        { title: 'Tampering', amount: 1 },
        'PATCH',
      )
    ).status,
    400,
  );
  await ok(
    `${path}/expenses/${expense.id}`,
    manager,
    { title: 'Updated groceries' },
    'PATCH',
  );
  state = await detail();
  assert.equal(Number(state.budgets[0].spentAmount), 190);
  assert.equal(state.budgets[0].status, 'EXCEEDED');
  assert.deepEqual(
    [owner, alice, bob].map(
      (session) =>
        state.members.find((m) => m.userId === session.user.id).balance,
    ),
    [60, -30, -30],
  );
  assert.equal((await call(`${path}/leave`, alice, {})).status, 400);
  assert.equal((await call(path, owner, undefined, 'DELETE')).status, 400);
  assert.equal(
    (
      await call(
        'data/account',
        alice,
        { confirmEmail: alice.user.email, currentPassword: password },
        'DELETE',
      )
    ).status,
    400,
  );
  const partial = { toMemberId: ownerId, amount: 10, requestId: randomUUID() };
  const payments = await Promise.all([
    ok(`${path}/settlements`, alice, partial),
    ok(`${path}/settlements`, alice, partial),
  ]);
  assert.equal(payments[0].id, payments[1].id);
  assert.equal(
    (await call(`${path}/settlements`, alice, { ...partial, amount: 11 }))
      .status,
    409,
  );
  assert.equal(
    (
      await call(`${path}/settlements`, alice, {
        toMemberId: aliceId,
        amount: 1,
        requestId: randomUUID(),
      })
    ).status,
    400,
  );
  await ok(`${path}/settlements`, alice, {
    toMemberId: ownerId,
    amount: 20,
    requestId: randomUUID(),
  });
  const competingPayments = await Promise.all(
    [20, 20].map((amount) =>
      call(`${path}/settlements`, bob, {
        toMemberId: ownerId,
        amount,
        requestId: randomUUID(),
      }),
    ),
  );
  assert.deepEqual(competingPayments.map((r) => r.status).sort(), [201, 400]);
  await ok(`${path}/settlements`, bob, {
    toMemberId: ownerId,
    amount: 10,
    requestId: randomUUID(),
  });
  state = await detail();
  assert.ok(state.members.every((m) => m.balance === 0));
  assert.equal(Number(state.budgets[0].spentAmount), 190);
  assert.equal(Number(state.wallets[0].balance), 0);
  assert.equal(
    Number(
      (await database.wallet.findUniqueOrThrow({ where: { id: privateId } }))
        .balance,
    ),
    200,
  );
  assert.ok(
    state.activities.some(
      (a) => a.action === 'EDIT_EXPENSE_TITLE' && a.actorMemberId === managerId,
    ),
  );
  assert.equal(
    (
      await call(`${path}/settlements`, alice, {
        toMemberId: ownerId,
        amount: 1,
        requestId: randomUUID(),
      })
    ).status,
    400,
  );
  console.log(
    'PASS accurate shares, actor attribution, partial repayments, concurrent repayment limits and retry idempotency',
  );

  stage =
    'leaving, immediate revocation, ownership transfer and account deletion';
  await ok(`${path}/leave`, alice, {});
  assert.equal((await call(path, alice)).status, 404);
  assert.deepEqual(await ok('groups', alice), []);
  assert.equal(
    (
      await call(
        `${path}/wallets/${wallet.id}/contributions`,
        alice,
        contribution,
      )
    ).status,
    404,
  );
  assert.equal((await call(`${path}/leave`, owner, {})).status, 400);
  const rejoin = await invite(alice);
  await ok(`groups/invitations/${rejoin.id}/accept`, alice, {});
  const rejoined = await ok(path, alice);
  assert.equal(
    rejoined.members.find((m) => m.userId === alice.user.id).id,
    aliceId,
  );
  assert.equal(rejoined.expenses.length, 3);
  await ok(`${path}/leave`, alice, {});
  assert.equal(
    (
      await call(
        'data/account',
        owner,
        { confirmEmail: owner.user.email, currentPassword: password },
        'DELETE',
      )
    ).status,
    400,
  );
  await ok(`${path}/members/${managerId}`, owner, undefined, 'DELETE');
  assert.equal((await call(`${path}/invitations`, manager)).status, 404);
  assert.equal(
    (
      await call(
        `${path}/budget`,
        manager,
        { month: 12, year: 2026, limitAmount: 10 },
        'PUT',
      )
    ).status,
    404,
  );
  assert.equal((await call(path, manager)).status, 404);
  await ok(`${path}/transfer-ownership`, owner, { memberId: bobId });
  await ok(
    'data/account',
    owner,
    { confirmEmail: owner.user.email, currentPassword: password },
    'DELETE',
  );
  const retained = await ok(path, bob);
  assert.equal(retained.ownerId, bob.user.id);
  assert.ok(
    retained.members.some(
      (m) =>
        m.id === ownerId && m.userId === null && m.name === 'Thành viên đã xóa',
    ),
  );
  assert.ok(
    retained.activities
      .filter((a) => a.actorMemberId === ownerId)
      .every((a) => a.actorName === 'Thành viên đã xóa'),
  );
  assert.equal(retained.expenses.length, 3);
  assert.equal((await call(path, owner)).status, 401);
  await ok(path, bob, undefined, 'DELETE');
  assert.equal(
    await database.familyGroup.count({ where: { id: group.id } }),
    0,
  );
  assert.equal(
    await database.groupMember.count({ where: { groupId: group.id } }),
    0,
  );
  assert.equal(
    await database.groupMutation.count({ where: { groupId: group.id } }),
    0,
  );
  console.log(
    'PASS leaving, revocation on every request, ownership transfer, safe account deletion and group cleanup',
  );
  console.log('All Family/Groups integration checks passed.');
} catch (error) {
  console.error(`FAIL during ${stage}: ${error.message}`);
  process.exitCode = 1;
} finally {
  if (app) await app.close();
  if (database) await database.$disconnect();
  if (created)
    await master.$executeRawUnsafe(
      `DROP DATABASE "${databaseName}" WITH (FORCE)`,
    );
  await master.$disconnect();
  await unlink(baselineFile).catch(() => {});
}
