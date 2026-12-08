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
  process.env.RECURRING_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '',
);
assert.ok(
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname),
  'Requires local PostgreSQL',
);
const suffix = randomBytes(8).toString('hex');
const databaseName = `fm_recurring_test_${suffix}`;
const baselineFile = join(tmpdir(), `fm-recurring-baseline-${suffix}.prisma`);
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
let stage = 'create database and apply recurring migration';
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
  let baseline = await readFile('prisma/schema.prisma', 'utf8');
  baseline = baseline.replace(
    /model RecurringExecution \{[\s\S]*?^\}\r?\n/m,
    '',
  );
  baseline = baseline.replace(/^.*recurringExecution.*\r?\n/m, '');
  baseline = baseline.replace(
    /model RecurringTransaction \{[\s\S]*?^\}/m,
    (block) =>
      block
        .replace(
          /^.*(?:name|note|currency|timeZone|version|requestId|creationFingerprint|lastAttemptAt|executions).*\r?\n/gm,
          '',
        )
        .replace('onDelete: Restrict', 'onDelete: Cascade'),
  );
  await writeFile(baselineFile, baseline);
  prismaCommand(['db', 'push', '--schema', baselineFile, '--skip-generate']);
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  await database.$executeRaw`INSERT INTO users (id,email,"fullName","updatedAt") VALUES ('legacy-user','legacy@example.invalid','Legacy',NOW())`;
  await database.$executeRaw`INSERT INTO wallets (id,"userId",name,type,balance,currency,"updatedAt") VALUES ('legacy-wallet','legacy-user','Cash','CASH',100,'USD',NOW())`;
  await database.$executeRaw`INSERT INTO categories (id,"userId",name,type,"updatedAt") VALUES ('legacy-category','legacy-user','Rent','EXPENSE',NOW())`;
  await database.$executeRaw`INSERT INTO recurring_transactions (id,"userId","walletId","categoryId",amount,type,"startDate","nextExecutionDate","updatedAt") VALUES ('legacy-schedule','legacy-user','legacy-wallet','legacy-category',10,'EXPENSE','2050-01-31','2050-02-28',NOW())`;
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261208020000_recurring_history/migration.sql',
  ]);
  const legacy = await database.recurringTransaction.findUnique({
    where: { id: 'legacy-schedule' },
  });
  assert.equal(legacy.currency, 'USD');
  assert.equal(legacy.timeZone, 'UTC');
  assert.equal(
    legacy.nextExecutionDate.toISOString(),
    '2050-02-28T00:00:00.000Z',
  );
  assert.equal(legacy.requestId, null);
  assert.equal(await database.recurringExecution.count(), 0);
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
  await app.init();
  for (const job of app
    .get(require('@nestjs/schedule').SchedulerRegistry)
    .getCronJobs()
    .values())
    job.stop();
  await app.listen(0, '127.0.0.1');
  const {
    RecurringTransactionsService,
  } = require('../dist/recurring-transactions/recurring-transactions.service.js');
  const recurring = app.get(RecurringTransactionsService);
  const {
    MonitoringService,
  } = require('../dist/monitoring/monitoring.service.js');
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

  stage = 'schedule validation and ownership';
  const session = await register('recurring-owner'),
    other = await register('recurring-other');
  const wallet = await database.wallet.findFirst({
    where: { userId: session.user.id },
  });
  const otherWallet = await database.wallet.findFirst({
    where: { userId: other.user.id },
  });
  const category = await database.category.create({
    data: { userId: session.user.id, type: 'EXPENSE', name: 'Rent' },
  });
  const income = await database.category.create({
    data: { userId: session.user.id, type: 'INCOME', name: 'Salary' },
  });
  const foreign = await database.category.create({
    data: { userId: other.user.id, type: 'EXPENSE', name: 'Other' },
  });
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 10000 },
  });
  const create = (patch = {}) => ({
    name: 'Rent',
    walletId: wallet.id,
    categoryId: category.id,
    amount: 100,
    type: 'EXPENSE',
    frequency: 'DAILY',
    startDate: '2026-01-01T00:00:00.000Z',
    endDate: '2026-01-03T00:00:00.000Z',
    timeZone: 'UTC',
    requestId: randomUUID(),
    ...patch,
  });
  const schedule = async (patch = {}) =>
    (await ok('recurring-transactions', session, create(patch))).data;
  const detail = async (id) =>
    (await ok(`recurring-transactions/${id}`, session)).data;
  const run = async (row) =>
    ok(`recurring-transactions/${row.id}/execute`, session, {
      requestId: randomUUID(),
      scheduledFor: row.nextExecutionDate,
      version: row.version,
    });
  const balance = async () =>
    Number(
      (await database.wallet.findUnique({ where: { id: wallet.id } })).balance,
    );
  const path = (id) => `recurring-transactions/${id}`;
  assert.equal((await call('recurring-transactions')).status, 401);
  for (const patch of [
    { amount: 0 },
    { amount: -1 },
    { amount: 0.1 },
    { type: 'TRANSFER' },
    { frequency: 'BAD' },
    { timeZone: 'Mars/Unknown' },
    { startDate: '2026-02-30T00:00:00Z' },
    { startDate: '2026-01-01T00:00:00' },
    { startDate: null },
    { requestId: 'bad' },
    { name: '  ' },
    { endDate: '2025-01-01T00:00:00Z' },
    { categoryId: foreign.id },
    { categoryId: income.id },
  ])
    assert.equal(
      (await call('recurring-transactions', session, create(patch))).status,
      400,
      JSON.stringify(patch),
    );
  assert.equal(
    (
      await call(
        'recurring-transactions',
        session,
        create({ walletId: otherWallet.id }),
      )
    ).status,
    404,
  );
  const initial = create(),
    row = (await ok('recurring-transactions', session, initial)).data;
  assert.equal(
    (await ok('recurring-transactions', session, initial)).data.id,
    row.id,
  );
  assert.equal(
    (await call('recurring-transactions', session, { ...initial, amount: 200 }))
      .status,
    409,
  );
  for (const method of ['GET', 'PUT', 'DELETE'])
    assert.equal(
      (
        await call(
          path(row.id),
          other,
          method === 'PUT' ? { version: 1, isActive: false } : undefined,
          method,
        )
      ).status,
      404,
    );
  assert.equal((await call(path(row.id) + '/executions', other)).status, 404);
  assert.equal(
    (
      await call(path(row.id) + '/execute', other, {
        requestId: randomUUID(),
        scheduledFor: row.nextExecutionDate,
        version: 1,
      })
    ).status,
    404,
  );
  assert.equal(
    (
      await call(
        `wallets/${wallet.id}`,
        session,
        { currency: 'USD', balance: 100 },
        'PATCH',
      )
    ).status,
    400,
  );
  assert.equal(
    (await call(`wallets/${wallet.id}`, session, undefined, 'DELETE')).status,
    400,
  );
  const suspended = await ok(
    path(row.id),
    session,
    { version: 1, isActive: false },
    'PUT',
  );
  assert.equal(
    (
      await call(path(row.id) + '/execute', session, {
        requestId: randomUUID(),
        scheduledFor: row.nextExecutionDate,
        version: suspended.data.version,
      })
    ).status,
    400,
  );
  assert.equal(
    (await call(path(row.id), session, { version: 1, isActive: true }, 'PUT'))
      .status,
    409,
  );
  const resumed = (
    await ok(
      path(row.id),
      session,
      { version: suspended.data.version, isActive: true },
      'PUT',
    )
  ).data;
  stage =
    'manual/automatic concurrency, catch-up and immutable execution snapshots';
  const manual = {
    requestId: randomUUID(),
    scheduledFor: resumed.nextExecutionDate,
    version: resumed.version,
  };
  const both = await Promise.all([
    ok(path(row.id) + '/execute', session, manual),
    ok(path(row.id) + '/execute', session, manual),
  ]);
  assert.equal(both[0].data.execution.id, both[1].data.execution.id);
  assert.equal(await balance(), 9900);
  assert.equal(
    (
      await call(path(row.id) + '/execute', session, {
        ...manual,
        requestId: randomUUID(),
      })
    ).status,
    409,
  );
  const processed = await recurring.processDue(
    new Date('2026-01-05T00:00:00Z'),
  );
  assert.equal(processed.executed, 2);
  assert.equal(await balance(), 9700);
  assert.equal((await detail(row.id)).status, 'FINISHED');
  await ok(path(row.id) + '/execute', session, manual);
  assert.equal(await balance(), 9700);
  const history = (await ok(path(row.id) + '/executions', session)).data;
  assert.equal(history.length, 3);
  assert.ok(history.every((h) => h.status === 'SUCCEEDED'));
  assert.equal(
    history.find((h) => h.source === 'MANUAL').scheduledFor,
    '2026-01-01T00:00:00.000Z',
  );
  assert.equal(
    (await call(path(row.id), session, undefined, 'DELETE')).status,
    400,
  );
  const txid = history[0].transactionId;
  // Ledger deletion does not erase the immutable execution snapshot.
  await database.transaction.delete({ where: { id: txid } });
  assert.equal(
    (await ok(path(row.id) + '/executions', session)).data.find(
      (h) => h.id === history[0].id,
    ).transactionId,
    null,
  );
  const futurePayload = create({
    startDate: '2050-01-31T09:00:00Z',
    endDate: null,
    frequency: 'MONTHLY',
  });
  const duplicateCreates = await Promise.all([
    ok('recurring-transactions', session, futurePayload),
    ok('recurring-transactions', session, futurePayload),
  ]);
  const future = duplicateCreates[0].data;
  assert.equal(future.id, duplicateCreates[1].data.id);
  assert.equal(
    (
      await call(path(future.id) + '/execute', session, {
        requestId: randomUUID(),
        scheduledFor: future.nextExecutionDate,
        version: 1,
      })
    ).status,
    400,
  );
  await ok(path(future.id), session, undefined, 'DELETE');
  stage = 'insufficient funds, retries, archived categories and exact cents';
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 50 },
  });
  const failed = await schedule({ endDate: '2026-01-01T00:00:00Z' });
  const firstFailure = await run(failed);
  assert.equal(firstFailure.data.execution.errorCode, 'INSUFFICIENT_BALANCE');
  assert.equal(await balance(), 50);
  assert.equal(
    (await detail(failed.id)).nextExecutionDate,
    failed.nextExecutionDate,
  );
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 1000 },
  });
  await run(await detail(failed.id));
  assert.equal(await balance(), 900);
  assert.deepEqual(
    (await ok(path(failed.id) + '/executions', session)).data
      .map((h) => h.status)
      .sort(),
    ['FAILED', 'SUCCEEDED'],
  );
  const archived = await schedule({ endDate: '2026-01-01T00:00:00Z' });
  await database.category.update({
    where: { id: category.id },
    data: { isArchived: true },
  });
  assert.equal(
    (await run(archived)).data.execution.errorCode,
    'INVALID_CATEGORY',
  );
  assert.equal(await balance(), 900);
  await database.category.update({
    where: { id: category.id },
    data: { isArchived: false },
  });
  const usd = await database.wallet.create({
    data: {
      userId: session.user.id,
      name: 'Dollars',
      type: 'CASH',
      currency: 'USD',
      balance: 1,
    },
  });
  const cents = await schedule({
    walletId: usd.id,
    amount: 0.01,
    endDate: '2026-01-03T00:00:00Z',
  });
  await recurring.processDue(new Date('2026-01-03T00:00:00Z'));
  assert.equal(
    Number(
      (await database.wallet.findUnique({ where: { id: usd.id } })).balance,
    ),
    0.97,
  );
  const receive = await schedule({
    walletId: usd.id,
    categoryId: income.id,
    type: 'INCOME',
    amount: 0.02,
    endDate: '2026-01-01T00:00:00Z',
  });
  await run(receive);
  assert.equal(
    Number(
      (await database.wallet.findUnique({ where: { id: usd.id } })).balance,
    ),
    0.99,
  );
  stage = 'competing workers and wallet balance guards';
  const left = await schedule({ endDate: '2026-01-01T00:00:00Z', amount: 80 }),
    right = await schedule({ endDate: '2026-01-01T00:00:00Z', amount: 80 });
  await database.wallet.update({
    where: { id: wallet.id },
    data: { balance: 100 },
  });
  const competing = await Promise.all([run(left), run(right)]);
  assert.equal(
    competing.filter((r) => r.data.execution.status === 'SUCCEEDED').length,
    1,
  );
  assert.equal(await balance(), 20);
  const {
    RecurringTransactionsService: Worker,
  } = require('../dist/recurring-transactions/recurring-transactions.service.js');
  const worker = new Worker(database, app.get(MonitoringService));
  const same = await schedule({
    walletId: usd.id,
    amount: 0.01,
    endDate: '2026-01-01T00:00:00Z',
  });
  await Promise.all([
    recurring.processDue(new Date('2026-01-01T00:00:00Z')),
    worker.processDue(new Date('2026-01-01T00:00:00Z')),
    run(same).catch(() => null),
  ]);
  assert.equal(
    await database.recurringExecution.count({
      where: { recurringTransactionId: same.id, status: 'SUCCEEDED' },
    }),
    1,
  );
  stage = 'rollback after booking failure, then safe retry';
  const broken = await schedule({
    walletId: usd.id,
    amount: 0.01,
    endDate: '2026-01-01T00:00:00Z',
    note: 'FAIL_FIXTURE',
  });
  await database.$executeRawUnsafe(
    `CREATE FUNCTION recurring_fixture_failure() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note = 'FAIL_FIXTURE' THEN RAISE EXCEPTION 'fixture'; END IF; RETURN NEW; END $$`,
  );
  await database.$executeRawUnsafe(
    'CREATE TRIGGER recurring_fixture_failure BEFORE INSERT ON transactions FOR EACH ROW EXECUTE FUNCTION recurring_fixture_failure()',
  );
  const before = Number(
    (await database.wallet.findUnique({ where: { id: usd.id } })).balance,
  );
  const brokenRequest = {
    requestId: randomUUID(),
    scheduledFor: broken.nextExecutionDate,
    version: broken.version,
  };
  assert.equal(
    (await call(path(broken.id) + '/execute', session, brokenRequest)).status,
    500,
  );
  assert.equal(
    Number(
      (await database.wallet.findUnique({ where: { id: usd.id } })).balance,
    ),
    before,
  );
  assert.equal(
    (await ok(path(broken.id) + '/executions', session)).data[0].errorCode,
    'EXECUTION_FAILED',
  );
  await database.$executeRawUnsafe(
    'DROP TRIGGER recurring_fixture_failure ON transactions',
  );
  assert.equal(
    (await ok(path(broken.id) + '/execute', session, brokenRequest)).data
      .execution.status,
    'FAILED',
  );
  await run(await detail(broken.id));
  assert.equal(
    Number(
      (await database.wallet.findUnique({ where: { id: usd.id } })).balance,
    ),
    Number((before - 0.01).toFixed(2)),
  );
  stage = 'history pagination, rescheduling and backup restore';
  const paging = await schedule({
    walletId: usd.id,
    amount: 0.01,
    endDate: '2026-02-01T00:00:00Z',
  });
  await database.wallet.update({
    where: { id: usd.id },
    data: { balance: 100 },
  });
  await worker.processDue(new Date('2026-02-10T00:00:00Z'));
  await worker.processDue(new Date('2026-02-10T00:00:00Z'));
  const page1 = await ok(path(paging.id) + '/executions', session);
  assert.equal(page1.data.length, 30);
  assert.ok(page1.nextCursor);
  const page2 = await ok(
    path(paging.id) + '/executions?cursor=' + page1.nextCursor,
    session,
  );
  assert.equal(page2.data.length, 2);
  assert.equal(page2.nextCursor, null);
  assert.equal(
    (await call(path(paging.id) + '/executions?cursor=', session)).status,
    400,
  );
  assert.equal(
    new Set([...page1.data, ...page2.data].map((h) => h.id)).size,
    32,
  );
  assert.equal(
    (
      await call(
        path(row.id) + '/executions?cursor=' + page1.nextCursor,
        session,
      )
    ).status,
    400,
  );
  const existing = await detail(paging.id);
  const edited = (
    await ok(
      path(paging.id),
      session,
      {
        version: existing.version,
        startDate: '2051-01-31T09:00:00Z',
        endDate: null,
        frequency: 'MONTHLY',
        isActive: true,
      },
      'PUT',
    )
  ).data;
  assert.equal(edited.nextExecutionDate, '2051-01-31T09:00:00.000Z');
  assert.equal(edited.endDate, null);
  const backup = await ok('data/backup', session);
  assert.equal(
    backup.data.recurringTransactions.find((s) => s.id === paging.id).executions
      .length,
    32,
  );
  const bad = structuredClone(backup);
  bad.data.recurringTransactions.find(
    (s) => s.id === paging.id,
  ).executions[0].transactionId = (
    await database.transaction.create({
      data: {
        userId: other.user.id,
        walletId: otherWallet.id,
        type: 'INCOME',
        amount: 1,
        transactionDate: new Date(),
      },
    })
  ).id;
  bad.checksum = createHash('sha256')
    .update(JSON.stringify(bad.data))
    .digest('hex');
  assert.equal(
    (await call('data/backup/import', session, { ...bad, strategy: 'merge' }))
      .status,
    400,
  );
  await ok('data/backup/import', session, { ...backup, strategy: 'replace' });
  assert.equal((await detail(paging.id)).executionCount, 32);
  await ok(path(row.id) + '/execute', session, manual);
  console.log(
    'PASS recurring migration, CRUD, validation, ownership, calendar schedule, atomic execution, history, idempotent retry, concurrent workers, failures/rollback, pagination and backup/restore',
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
