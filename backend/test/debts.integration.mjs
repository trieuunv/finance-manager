// Uses a throwaway local database; never modifies the configured application database.
import assert from 'node:assert/strict';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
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
  process.env.DEBTS_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '',
);
assert.ok(
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname),
  'Requires local PostgreSQL',
);
const suffix = randomBytes(8).toString('hex');
const databaseName = `fm_debts_test_${suffix}`;
const baselineFile = join(tmpdir(), `fm-debts-baseline-${suffix}.prisma`);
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
let stage = 'create database and apply debts migration';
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
  // Build the old debts schema, seed balances/history, and apply the real migration.
  let baseline = await readFile('prisma/schema.prisma', 'utf8');
  baseline = baseline.replace(/^.*debtOriginations.*\r?\n/m, '');
  baseline = baseline.replace(/model DebtLoan \{[\s\S]*?^\}/m, (block) =>
    block.replace(
      /^.*(?:currency|requestId|initialWallet|creationFingerprint|isTrackingOnly).*\r?\n/gm,
      '',
    ),
  );
  baseline = baseline.replace(/model DebtPayment \{[\s\S]*?^\}/m, (block) =>
    block.replace(/^.*(?:requestId|requestFingerprint|@@index).*\r?\n/gm, ''),
  );
  await writeFile(baselineFile, baseline);
  prismaCommand(['db', 'push', '--schema', baselineFile, '--skip-generate']);
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  await database.$executeRaw`INSERT INTO users (id, email, "fullName", "updatedAt") VALUES ('legacy-user', 'legacy@example.invalid', 'Legacy', NOW())`;
  await database.$executeRaw`INSERT INTO wallets (id, "userId", name, type, balance, "updatedAt") VALUES ('legacy-wallet', 'legacy-user', 'Cash', 'CASH', 500, NOW())`;
  await database.$executeRaw`INSERT INTO debts_loans (id, "userId", "personName", type, "totalAmount", "remainingAmount", "updatedAt") VALUES ('legacy-debt', 'legacy-user', 'Legacy', 'BORROWED', 1000, 750, NOW())`;
  await database.$executeRaw`INSERT INTO debt_payments (id, "debtLoanId", "walletId", amount) VALUES ('legacy-payment', 'legacy-debt', 'legacy-wallet', 100)`;
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261208010000_debts_loans/migration.sql',
  ]);
  const legacy = await database.debtLoan.findUnique({
    where: { id: 'legacy-debt' },
  });
  assert.equal(legacy.currency, 'VND');
  assert.equal(Number(legacy.remainingAmount), 750);
  assert.equal(legacy.requestId, null);
  assert.equal(legacy.initialWalletId, null);
  assert.equal(legacy.isTrackingOnly, false);
  const legacyPayment = await database.debtPayment.findUnique({
    where: { id: 'legacy-payment' },
  });
  assert.equal(Number(legacyPayment.amount), 100);
  assert.equal(legacyPayment.requestId, null);
  assert.equal(legacyPayment.requestFingerprint, null);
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
    'validation, ownership, partial repayments and atomic wallet movements';
  const session = await register('debt-owner'),
    other = await register('debt-other');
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
  const usd = await database.wallet.create({
    data: {
      userId: session.user.id,
      name: 'Dollars',
      type: 'CASH',
      currency: 'USD',
      balance: 100,
    },
  });
  await database.exchangeRate.create({
    data: {
      fromCurrency: 'USD',
      toCurrency: 'VND',
      rate: 25000,
      effectiveDate: new Date(),
    },
  });
  const create = (patch = {}) => ({
    personName: 'Person',
    type: 'BORROWED',
    currency: 'VND',
    totalAmount: 1000,
    requestId: randomUUID(),
    ...patch,
  });
  const pay = (amount, patch = {}) => ({
    walletId: wallet.id,
    amount,
    requestId: randomUUID(),
    ...patch,
  });
  const debt = async (patch = {}) =>
    (await ok('debts-loans', session, create(patch))).data;
  const balance = async () =>
    Number(
      (await database.wallet.findUnique({ where: { id: wallet.id } })).balance,
    );
  const detail = async (id) => (await ok(`debts-loans/${id}`, session)).data;
  const paymentPath = (id) => `debts-loans/${id}/payments`;
  assert.equal((await call('debts-loans')).status, 401);
  for (const patch of [
    { personName: '   ' },
    { totalAmount: 0 },
    { totalAmount: -1 },
    { totalAmount: 1.5 },
    { currency: 'BAD' },
    { type: 'BAD' },
    { interestRate: -1 },
    { interestRate: 1000 },
    { requestId: 'bad' },
    { personName: 'x'.repeat(101) },
    { currency: null },
  ]) {
    assert.equal(
      (await call('debts-loans', session, create(patch))).status,
      400,
    );
  }
  assert.equal((await call('debts-loans?type=BAD', session)).status, 400);
  assert.equal((await call('debts-loans?type=', session)).status, 400);
  assert.equal((await call('debts-loans?status=', session)).status, 400);
  assert.equal((await call('debts-loans?status=BAD', session)).status, 400);
  const initial = create({
    walletId: wallet.id,
    dueDate: '2027-01-01T00:00:00.000Z',
  });
  const initialWorth = (await ok('wallets', session)).netWorth;
  assert.equal(typeof initialWorth, 'number');
  const borrowed = (await ok('debts-loans', session, initial)).data;
  assert.equal(await balance(), 11000);
  assert.equal((await ok('wallets', session)).netWorth, initialWorth);
  assert.equal(
    (await ok('debts-loans', session, initial)).data.id,
    borrowed.id,
  );
  assert.equal(await balance(), 11000);
  assert.equal(
    (await call('debts-loans', session, { ...initial, totalAmount: 2000 }))
      .status,
    409,
  );
  for (const method of ['GET', 'PUT', 'DELETE'])
    assert.equal(
      (
        await call(
          `debts-loans/${borrowed.id}`,
          other,
          method === 'PUT' ? { personName: 'Other' } : undefined,
          method,
        )
      ).status,
      404,
    );
  assert.equal((await call(paymentPath(borrowed.id), other)).status, 404);
  assert.equal(
    (await call(paymentPath(borrowed.id), other, pay(1))).status,
    404,
  );
  assert.equal(
    (
      await call(
        paymentPath(borrowed.id),
        session,
        pay(1, { walletId: otherWallet.id }),
      )
    ).status,
    404,
  );
  assert.equal(
    (
      await call(
        paymentPath(borrowed.id),
        session,
        pay(1, { walletId: usd.id }),
      )
    ).status,
    400,
  );
  for (const patch of [
    { amount: 0 },
    { amount: -1 },
    { amount: 1.5 },
    { amount: 1001 },
    { requestId: 'bad' },
    { paymentDate: 'bad' },
    { note: 'x'.repeat(501) },
  ])
    assert.equal(
      (await call(paymentPath(borrowed.id), session, pay(1, patch))).status,
      400,
    );
  for (const body of [
    { remainingAmount: 0 },
    { totalAmount: 2000 },
    { type: 'LENT' },
    { currency: 'USD' },
    { status: 'FULLY_PAID' },
    { personName: ' ' },
    { status: null },
  ])
    assert.equal(
      (await call(`debts-loans/${borrowed.id}`, session, body, 'PUT')).status,
      400,
    );
  await ok(
    `debts-loans/${borrowed.id}`,
    session,
    { personName: 'Renamed', dueDate: null },
    'PUT',
  );
  assert.equal((await detail(borrowed.id)).dueDate, null);
  // Retry creation remains safe after mutable metadata has changed.
  assert.equal(
    (await ok('debts-loans', session, initial)).data.id,
    borrowed.id,
  );
  const partial = pay(100, {
    note: 'First part',
    paymentDate: '2026-12-01T00:00:00.000Z',
  });
  const first = await ok(paymentPath(borrowed.id), session, partial);
  assert.equal(first.data.debtLoan.remainingAmount, 900);
  assert.equal(first.data.debtLoan.status, 'ACTIVE');
  assert.equal(await balance(), 10900);
  const changedDate = { ...partial };
  delete changedDate.paymentDate;
  assert.equal(
    (await call(paymentPath(borrowed.id), session, changedDate)).status,
    409,
  );
  assert.equal(
    (await ok(paymentPath(borrowed.id), session, partial)).data.payment.id,
    first.data.payment.id,
  );
  assert.equal(
    (await call(paymentPath(borrowed.id), session, { ...partial, amount: 50 }))
      .status,
    409,
  );
  const second = await debt();
  assert.equal(
    (await call(paymentPath(second.id), session, partial)).status,
    409,
  );
  for (let i = 0; i < 7; i++)
    await ok(paymentPath(borrowed.id), session, pay(10, { note: `Part ${i}` }));
  const history = (await ok(paymentPath(borrowed.id), session)).data;
  assert.equal(history.length, 8);
  assert.equal(history.at(-1).note, 'First part');
  assert.deepEqual(Object.keys(history[0].wallet).sort(), ['id', 'name']);
  assert.equal((await detail(borrowed.id)).payments.length, 8);
  assert.equal((await detail(borrowed.id)).paidAmount, 170);
  await ok(
    `debts-loans/${borrowed.id}`,
    session,
    { status: 'DEFAULTED' },
    'PUT',
  );
  await ok(paymentPath(borrowed.id), session, pay(30));
  assert.equal((await detail(borrowed.id)).status, 'DEFAULTED');
  await ok(`debts-loans/${borrowed.id}`, session, { status: 'ACTIVE' }, 'PUT');
  const finalPay = pay(800);
  await ok(paymentPath(borrowed.id), session, finalPay);
  assert.equal((await detail(borrowed.id)).status, 'FULLY_PAID');
  assert.equal((await detail(borrowed.id)).remainingAmount, 0);
  await ok(paymentPath(borrowed.id), session, finalPay);
  assert.equal(
    (await call(paymentPath(borrowed.id), session, pay(1))).status,
    400,
  );
  assert.equal(await balance(), 10000);
  assert.equal(
    (await call(`debts-loans/${borrowed.id}`, session, undefined, 'DELETE'))
      .status,
    400,
  );
  assert.equal(
    (await call(`wallets/${wallet.id}`, session, undefined, 'DELETE')).status,
    400,
  );
  assert.equal(
    (
      await call(
        `wallets/${wallet.id}`,
        session,
        { currency: 'USD', balance: 10 },
        'PATCH',
      )
    ).status,
    400,
  );
  assert.equal(
    (
      await call(
        'debts-loans',
        session,
        create({ type: 'LENT', totalAmount: 10001, walletId: wallet.id }),
      )
    ).status,
    400,
  );
  assert.equal(
    await database.debtLoan.count({ where: { userId: session.user.id } }),
    2,
  );
  const lent = await debt({
    type: 'LENT',
    totalAmount: 300,
    walletId: wallet.id,
  });
  assert.equal(await balance(), 9700);
  await ok(paymentPath(lent.id), session, pay(100));
  assert.equal(await balance(), 9800);
  assert.equal((await detail(lent.id)).remainingAmount, 200);
  assert.equal(
    await database.transaction.count({ where: { userId: session.user.id } }),
    0,
  );
  const unlinked = await debt();
  await ok(`debts-loans/${unlinked.id}`, session, undefined, 'DELETE');
  assert.equal((await call(`debts-loans/${unlinked.id}`, session)).status, 404);
  stage = 'concurrent repayments, balance guards and exact decimals';
  const concurrent = await debt({ totalAmount: 100 });
  const results = await Promise.all([
    call(paymentPath(concurrent.id), session, pay(60)),
    call(paymentPath(concurrent.id), session, pay(60)),
  ]);
  assert.deepEqual(results.map((x) => x.status).sort(), [201, 400]);
  assert.equal((await detail(concurrent.id)).remainingAmount, 40);
  const once = pay(40);
  const duplicates = await Promise.all([
    ok(paymentPath(concurrent.id), session, once),
    ok(paymentPath(concurrent.id), session, once),
  ]);
  assert.equal(duplicates[0].data.payment.id, duplicates[1].data.payment.id);
  assert.equal((await detail(concurrent.id)).payments.length, 2);
  const left = await debt(),
    right = await debt();
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 100 },
  });
  const competing = await Promise.all([
    call(paymentPath(left.id), session, pay(80)),
    call(paymentPath(right.id), session, pay(80)),
  ]);
  assert.deepEqual(competing.map((x) => x.status).sort(), [201, 400]);
  assert.equal(await balance(), 20);
  const retryCreate = create({ type: 'BORROWED', walletId: wallet.id });
  const createDuplicates = await Promise.all([
    ok('debts-loans', session, retryCreate),
    ok('debts-loans', session, retryCreate),
  ]);
  assert.equal(createDuplicates[0].data.id, createDuplicates[1].data.id);
  assert.equal(await balance(), 1020);
  const cents = await debt({ currency: 'USD', totalAmount: 0.03 });
  for (let i = 0; i < 3; i++)
    await ok(paymentPath(cents.id), session, pay(0.01, { walletId: usd.id }));
  assert.equal((await detail(cents.id)).remainingAmount, 0);
  assert.equal((await detail(cents.id)).paidAmount, 0.03);
  assert.equal((await detail(cents.id)).status, 'FULLY_PAID');
  const summary = (await ok('debts-loans', session)).summary;
  assert.ok(summary.some((row) => row.currency === 'USD'));
  assert.ok(summary.some((row) => row.currency === 'VND'));
  stage =
    'backup/restore preserves initial wallets, request IDs and payment history';
  const backup = await ok('data/backup', session);
  const backed = backup.data.debtsLoans.find((row) => row.id === borrowed.id);
  assert.equal(backed.initialWalletId, wallet.id);
  assert.equal(backed.requestId, initial.requestId);
  assert.equal(backed.payments.length, 10);
  const invalidBackup = structuredClone(backup);
  invalidBackup.data.debtsLoans[0].initialWalletId = otherWallet.id;
  invalidBackup.checksum = createHash('sha256')
    .update(JSON.stringify(invalidBackup.data))
    .digest('hex');
  assert.equal(
    (
      await call('data/backup/import', session, {
        ...invalidBackup,
        strategy: 'merge',
      })
    ).status,
    400,
  );
  const preservedBalance = await balance();
  await ok('data/backup/import', session, { ...backup, strategy: 'replace' });
  assert.equal(await balance(), preservedBalance);
  assert.equal((await detail(borrowed.id)).payments.length, 10);
  await ok('debts-loans', session, initial);
  await ok(paymentPath(borrowed.id), session, finalPay);
  assert.equal(await balance(), preservedBalance);
  stage = 'currency changes cannot race a new wallet disbursement';
  const changingWallet = await database.wallet.create({
    data: {
      userId: session.user.id,
      name: 'Changing',
      type: 'CASH',
      currency: 'VND',
      balance: 1000,
    },
  });
  const currencyRace = await Promise.all([
    call(
      `wallets/${changingWallet.id}`,
      session,
      { currency: 'USD', balance: 1000 },
      'PATCH',
    ),
    call(
      'debts-loans',
      session,
      create({ walletId: changingWallet.id, type: 'LENT', totalAmount: 100 }),
    ),
  ]);
  assert.equal(currencyRace.filter((result) => result.status < 300).length, 1);
  assert.equal(
    currencyRace.filter((result) => result.status === 400).length,
    1,
  );
  console.log(
    'PASS debts migration, validation, ownership, complete history, partial repayments, automatic settlement, exact amounts, concurrent payments, idempotent creation/retries and preserved net worth',
  );
} catch (error) {
  console.error(`FAIL during ${stage}: ${error.stack}`);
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
