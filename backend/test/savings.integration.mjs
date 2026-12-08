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
  process.env.SAVINGS_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '',
);
assert.ok(
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname),
  'Requires local PostgreSQL',
);
const suffix = randomBytes(8).toString('hex');
const databaseName = `fm_savings_test_${suffix}`;
const baselineFile = join(tmpdir(), `fm-savings-baseline-${suffix}.prisma`);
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
let stage = 'create database and apply savings migration';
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
  // Build the old savings schema, seed a legacy goal, then apply the actual migration.
  let baseline = await readFile('prisma/schema.prisma', 'utf8');
  baseline = baseline.replace(/model SavingsGoal \{[\s\S]*?^\}/m, (block) =>
    block.replace(/^.*currency.*\r?\n/m, ''),
  );
  baseline = baseline.replace(
    /model SavingsGoalContribution \{[\s\S]*?^\}/m,
    (block) =>
      block
        .replace(/^.*requestId.*\r?\n/m, '')
        .replace(/^.*@@index.*\r?\n/m, ''),
  );
  await writeFile(baselineFile, baseline);
  prismaCommand(['db', 'push', '--schema', baselineFile, '--skip-generate']);
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  await database.$executeRaw`INSERT INTO users (id, email, "fullName", "updatedAt") VALUES ('legacy-user', 'legacy@example.invalid', 'Legacy', NOW())`;
  await database.$executeRaw`INSERT INTO savings_goals (id, "userId", name, "targetAmount", "currentAmount", "updatedAt") VALUES ('legacy-goal', 'legacy-user', 'Legacy', 10000, 1000, NOW())`;
  await database.$executeRaw`INSERT INTO wallets (id, "userId", name, type, balance, currency, "updatedAt") VALUES ('legacy-wallet', 'legacy-user', 'Cash', 'CASH', 500, 'VND', NOW())`;
  await database.$executeRaw`INSERT INTO savings_goal_contributions (id, "savingsGoalId", "walletId", amount) VALUES ('legacy-contribution', 'legacy-goal', 'legacy-wallet', 500)`;
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261208000000_savings_goals/migration.sql',
  ]);
  const legacy = await database.savingsGoal.findUnique({
    where: { id: 'legacy-goal' },
  });
  assert.equal(legacy.currency, 'VND');
  assert.equal(Number(legacy.currentAmount), 1000);
  const legacyContribution = await database.savingsGoalContribution.findUnique({
    where: { id: 'legacy-contribution' },
  });
  assert.equal(Number(legacyContribution.amount), 500);
  assert.equal(legacyContribution.requestId, null);
  await database.$disconnect();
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
  stage =
    'savings CRUD, ownership, contribution history and concurrent deposits';
  const session = await register('savings-owner');
  const other = await register('savings-other');
  const wallet = await database.wallet.findFirst({
    where: { userId: session.user.id },
  });
  const otherWallet = await database.wallet.findFirst({
    where: { userId: other.user.id },
  });
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 10000 },
  });
  const goalBody = {
    name: '  Travel  ',
    targetAmount: 20000,
    currentAmount: 100,
    currency: 'VND',
    targetDate: '2027-01-01T00:00:00Z',
  };
  assert.equal((await call('savings-goals', null)).status, 401);
  for (const invalid of [
    { ...goalBody, name: '   ' },
    { ...goalBody, targetAmount: -1 },
    { ...goalBody, targetAmount: 0 },
    { ...goalBody, targetAmount: 1.5 },
    { ...goalBody, currentAmount: -1 },
    { ...goalBody, currency: 'XXX' },
    { ...goalBody, targetDate: 'invalid' },
    { ...goalBody, targetAmount: 1e15 },
  ])
    assert.equal((await call('savings-goals', session, invalid)).status, 400);
  const goal = (await ok('savings-goals', session, goalBody)).data;
  assert.equal(goal.name, 'Travel');
  const route = 'savings-goals/' + goal.id;
  for (const [path, method, body] of [
    [route, 'GET'],
    [route + '/contributions', 'GET'],
    [route, 'PUT', { name: 'Stolen' }],
    [route, 'DELETE'],
    [
      route + '/deposit',
      'POST',
      { walletId: otherWallet.id, amount: 1, requestId: randomUUID() },
    ],
  ])
    assert.equal((await call(path, other, body, method)).status, 404);
  assert.equal((await ok(route, session)).data.openingAmount, 100);
  assert.equal(
    (await call(route, session, { status: 'ACHIEVED' }, 'PUT')).status,
    400,
  );
  assert.equal((await call(route, session, { name: ' ' }, 'PUT')).status, 400);
  assert.equal(
    (await call(route, session, { targetAmount: null }, 'PUT')).status,
    400,
  );
  assert.equal(
    (await ok(route, session, { targetDate: null }, 'PUT')).data.targetDate,
    null,
  );
  const deposit = {
    walletId: wallet.id,
    amount: 1000,
    note: 'First deposit',
    requestId: randomUUID(),
  };
  for (const invalid of [
    { ...deposit, amount: -1 },
    { ...deposit, amount: 0 },
    { ...deposit, amount: 0.5 },
    { ...deposit, requestId: undefined },
    { ...deposit, requestId: 'invalid' },
    { ...deposit, amount: 20000 },
  ])
    assert.equal(
      (await call(route + '/deposit', session, invalid)).status,
      400,
    );
  assert.equal(
    (
      await call(route + '/deposit', session, {
        ...deposit,
        walletId: otherWallet.id,
      })
    ).status,
    404,
  );
  const usd = (
    await ok('wallets', session, {
      name: 'USD',
      currency: 'USD',
      balance: 20,
      isExcludedFromTotal: true,
    })
  ).data;
  assert.equal(
    (await call(route + '/deposit', session, { ...deposit, walletId: usd.id }))
      .status,
    400,
  );
  const before = (await ok('wallets', session)).netWorth;
  assert.equal(before, 10100);
  const duplicates = await Promise.all(
    Array.from({ length: 6 }, () => ok(route + '/deposit', session, deposit)),
  );
  assert.equal(
    new Set(duplicates.map((row) => row.data.contribution.id)).size,
    1,
  );
  assert.equal(
    Number(
      (await database.wallet.findUnique({ where: { id: wallet.id } })).balance,
    ),
    9000,
  );
  assert.equal(
    (await call(route + '/deposit', session, { ...deposit, amount: 999 }))
      .status,
    409,
  );
  assert.equal((await ok('wallets', session)).netWorth, before);
  for (let i = 0; i < 7; i++)
    await ok(route + '/deposit', session, {
      ...deposit,
      note: 'Deposit ' + i,
      amount: 1,
      requestId: randomUUID(),
    });
  const history = (await ok(route + '/contributions', session)).data;
  assert.equal(history.length, 8);
  assert.equal(history[0].wallet.name, wallet.name);
  assert.equal(history[0].wallet.balance, undefined);
  assert.equal((await ok(route, session)).data.contributions.length, 8);
  assert.equal((await ok(route, session)).data.openingAmount, 100);
  assert.equal((await call(route, session, undefined, 'DELETE')).status, 400);
  await ok(route, session, { status: 'CANCELLED' }, 'PUT');
  assert.equal(
    (
      await call(route + '/deposit', session, {
        ...deposit,
        requestId: randomUUID(),
      })
    ).status,
    400,
  );
  assert.equal(
    (await ok(route + '/deposit', session, deposit)).data.replayed,
    true,
  );
  await ok(
    route,
    session,
    { status: 'IN_PROGRESS', targetAmount: 1108 },
    'PUT',
  );
  await ok(route + '/deposit', session, {
    ...deposit,
    amount: 1,
    requestId: randomUUID(),
  });
  assert.equal((await ok(route, session)).data.status, 'ACHIEVED');
  assert.equal((await ok(route, session)).data.progressPercentage, 100);
  assert.equal(
    (await ok(route, session, { targetAmount: 20000 }, 'PUT')).data.status,
    'IN_PROGRESS',
  );
  const empty = (
    await ok('savings-goals', session, { name: 'Empty', targetAmount: 10 })
  ).data;
  await ok('savings-goals/' + empty.id, session, undefined, 'DELETE');
  assert.equal((await call('savings-goals/' + empty.id, session)).status, 404);
  // Separate goals compete for the same wallet: only one can debit its last funds.
  const a = (
    await ok('savings-goals', session, { name: 'A', targetAmount: 100 })
  ).data;
  const walletBeforeConflict = Number(
    (await database.wallet.findUnique({ where: { id: wallet.id } })).balance,
  );
  assert.equal(
    (await call('savings-goals/' + a.id + '/deposit', session, deposit)).status,
    409,
  );
  assert.equal(
    Number(
      (await database.wallet.findUnique({ where: { id: wallet.id } })).balance,
    ),
    walletBeforeConflict,
  );
  const b = (
    await ok('savings-goals', session, { name: 'B', targetAmount: 100 })
  ).data;
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 10 },
  });
  const compete = await Promise.all(
    [a, b].map((g) =>
      call('savings-goals/' + g.id + '/deposit', session, {
        walletId: wallet.id,
        amount: 10,
        requestId: randomUUID(),
      }),
    ),
  );
  assert.deepEqual(compete.map((r) => r.status).sort(), [201, 400]);
  assert.equal(
    Number(
      (await database.wallet.findUnique({ where: { id: wallet.id } })).balance,
    ),
    0,
  );
  // Same goal concurrent contributions must compute status using the locked total.
  const c = (
    await ok('savings-goals', session, { name: 'C', targetAmount: 10 })
  ).data;
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 10 },
  });
  await Promise.all(
    [5, 5].map((amount) =>
      ok('savings-goals/' + c.id + '/deposit', session, {
        walletId: wallet.id,
        amount,
        requestId: randomUUID(),
      }),
    ),
  );
  assert.equal(
    (await ok('savings-goals/' + c.id, session)).data.status,
    'ACHIEVED',
  );
  assert.equal(
    await database.transaction.count({ where: { userId: session.user.id } }),
    0,
  );
  const fractional = (
    await ok('savings-goals', session, {
      name: 'Cents',
      currency: 'USD',
      targetAmount: 0.03,
    })
  ).data;
  for (let i = 0; i < 3; i++)
    await ok('savings-goals/' + fractional.id + '/deposit', session, {
      walletId: usd.id,
      amount: 0.01,
      requestId: randomUUID(),
    });
  assert.equal(
    (await ok('savings-goals/' + fractional.id, session)).data.currentAmount,
    0.03,
  );
  console.log(
    'PASS actual savings migration, CRUD, validation, ownership, complete history, exact amounts, retry idempotency, concurrent deposits, automatic status and net worth preservation',
  );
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
