// Uses a throwaway local database; never modifies the configured application database.
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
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
  process.env.SEARCH_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '',
);
assert.ok(
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname),
  'Requires local PostgreSQL',
);
const suffix = randomBytes(8).toString('hex');
const databaseName = `fm_search_test_${suffix}`;
const baselineFile = join(tmpdir(), `fm-search-baseline-${suffix}.prisma`);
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
let stage = 'create database and apply saved-search migration';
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
  const baseline = (await readFile('prisma/schema.prisma', 'utf8'))
    .replace(/model SavedSearch \{[\s\S]*?^\}/m, '')
    .replace(/^\s*savedSearches\s+SavedSearch\[\].*$/m, '');
  await writeFile(baselineFile, baseline);
  prismaCommand(['db', 'push', '--schema', baselineFile, '--skip-generate']);
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261204000000_saved_searches/migration.sql',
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

  stage = 'combined filters, boundaries, sorting and authenticated ownership';
  const owner = await register('search-owner');
  const other = await register('search-other');
  const wallet = await database.wallet.findFirst({
    where: { userId: owner.user.id },
  });
  await database.wallet.update({
    where: { id: wallet.id },
    data: { currency: 'USD' },
  });
  const euro = await database.wallet.create({
    data: { userId: owner.user.id, name: 'Euro', currency: 'EUR' },
  });
  const otherWallet = await database.wallet.findFirst({
    where: { userId: other.user.id },
  });
  const category = await database.category.create({
    data: { userId: owner.user.id, name: 'Food' },
  });
  const records = [
    [
      'early',
      10,
      '2026-12-03T23:59:59.999Z',
      wallet.id,
      owner.user.id,
      'EXPENSE',
      'coffee',
    ],
    [
      'low',
      10,
      '2026-12-04T00:00:00.000Z',
      wallet.id,
      owner.user.id,
      'EXPENSE',
      'COFFEE morning',
    ],
    [
      'high-a',
      20,
      '2026-12-04T23:59:59.999Z',
      wallet.id,
      owner.user.id,
      'EXPENSE',
      'Coffee evening',
    ],
    [
      'high-b',
      20,
      '2026-12-04T23:59:59.999Z',
      wallet.id,
      owner.user.id,
      'EXPENSE',
      'coffee evening',
    ],
    [
      'next',
      15,
      '2026-12-05T00:00:00.000Z',
      wallet.id,
      owner.user.id,
      'EXPENSE',
      'coffee',
    ],
    [
      'euro',
      15,
      '2026-12-04T12:00:00.000Z',
      euro.id,
      owner.user.id,
      'EXPENSE',
      'coffee',
    ],
    [
      'income',
      15,
      '2026-12-04T12:00:00.000Z',
      wallet.id,
      owner.user.id,
      'INCOME',
      'coffee',
    ],
    [
      'other',
      15,
      '2026-12-04T12:00:00.000Z',
      otherWallet.id,
      other.user.id,
      'EXPENSE',
      'coffee',
    ],
  ];
  for (const [id, amount, date, walletId, userId, type, note] of records) {
    await database.transaction.create({
      data: {
        id,
        amount,
        transactionDate: new Date(date),
        walletId,
        userId,
        type,
        note,
        categoryId: userId === owner.user.id ? category.id : null,
      },
    });
  }
  const filters = {
    startDate: '2026-12-04',
    endDate: '2026-12-04',
    walletId: wallet.id,
    categoryId: category.id,
    type: 'EXPENSE',
    search: 'coffee',
    minAmount: 10,
    maxAmount: 20,
    currency: 'USD',
    sortBy: 'amount',
    sortOrder: 'asc',
  };
  const path = (query) => `transactions?${new URLSearchParams(query)}`;
  const ids = async (query) =>
    (await ok(path(query), owner)).data.map((row) => row.id);
  assert.deepEqual(await ids(filters), ['low', 'high-b', 'high-a']);
  assert.deepEqual(await ids({ ...filters, sortOrder: 'desc', limit: 2 }), [
    'high-b',
    'high-a',
  ]);
  assert.deepEqual(
    await ids({ ...filters, sortBy: 'transactionDate', sortOrder: 'asc' }),
    ['low', 'high-b', 'high-a'],
  );
  assert.deepEqual(
    await ids({ ...filters, sortBy: 'transactionDate', sortOrder: 'desc' }),
    ['high-b', 'high-a', 'low'],
  );
  assert.deepEqual(await ids({ ...filters, minAmount: 20 }), [
    'high-b',
    'high-a',
  ]);
  assert.deepEqual(await ids({ ...filters, maxAmount: 10 }), ['low']);
  assert.deepEqual(await ids({ currency: 'EUR' }), ['euro']);
  assert.deepEqual(await ids({ ...filters, walletId: otherWallet.id }), []);
  assert.equal((await call(path(filters), null)).status, 401);
  // UTC bounds for a selected local day in Asia/Saigon include the previous UTC evening.
  assert.deepEqual(
    await ids({
      ...filters,
      startDate: '2026-12-03T17:00:00Z',
      endDate: '2026-12-04T16:59:59.999Z',
    }),
    ['low', 'early'],
  );
  for (const invalid of [
    { minAmount: -1 },
    { minAmount: 1.234 },
    { minAmount: 30, maxAmount: 20 },
    { startDate: '2026-12-05', endDate: '2026-12-04' },
    { endDate: '2026-02-30' },
    { type: 'unknown' },
    { sortBy: 'userId' },
    { sortOrder: 'drop' },
    { limit: 0 },
    { userId: other.user.id },
  ])
    assert.equal(
      (await call(path(invalid), owner)).status,
      400,
      JSON.stringify(invalid),
    );

  stage =
    'persistent named searches, CRUD, duplicate names and account isolation';
  assert.deepEqual(
    await ids({
      ...filters,
      startDate: '2026-12-04T18:00:00Z',
      endDate: '2026-12-04',
    }),
    ['high-b', 'high-a'],
  );
  const savedPath = 'transactions/saved-searches';
  assert.equal((await call(savedPath, null)).status, 401);
  const saved = (await ok(savedPath, owner, { name: ' Coffee ', filters }))
    .data;
  assert.equal(saved.name, 'Coffee');
  assert.deepEqual(saved.filters, filters);
  assert.equal((await ok(savedPath, owner)).data.length, 1);
  assert.deepEqual((await ok(savedPath, other)).data, []);
  assert.equal(
    (await call(savedPath, owner, { name: 'Coffee', filters })).status,
    409,
  );
  await ok(savedPath, other, { name: 'Coffee', filters: {} });
  for (const invalid of [
    { name: ' ', filters },
    { name: 'x', filters: null },
    { name: 'x', filters: { limit: 5 } },
    { name: 'x', filters: { minAmount: 30, maxAmount: 20 } },
    { name: 'x', filters: { sortBy: 'password' } },
    { name: 'x', filters: { userId: other.user.id } },
  ])
    assert.equal((await call(savedPath, owner, invalid)).status, 400);
  const itemPath = `${savedPath}/${saved.id}`;
  assert.equal(
    (await call(itemPath, other, { name: 'Stolen', filters: {} }, 'PATCH'))
      .status,
    404,
  );
  assert.equal((await call(itemPath, other, undefined, 'DELETE')).status, 404);
  await ok(
    itemPath,
    owner,
    { name: 'Evening', filters: { ...filters, minAmount: 20 } },
    'PATCH',
  );
  // A new login reads the same persisted filter and obtains the same matching rows.
  const reauthenticated = await ok('auth/login', null, {
    email: owner.user.email,
    password,
  });
  const restored = (await ok(savedPath, reauthenticated)).data[0];
  assert.equal(restored.name, 'Evening');
  assert.deepEqual(await ids(restored.filters), ['high-b', 'high-a']);
  await ok(itemPath, owner, undefined, 'DELETE');
  assert.deepEqual((await ok(savedPath, owner)).data, []);
  assert.equal((await call(itemPath, owner, undefined, 'DELETE')).status, 404);
  await database.user.delete({ where: { id: other.user.id } });
  assert.equal(
    await database.savedSearch.count({ where: { userId: other.user.id } }),
    0,
  );
  console.log(
    'PASS actual migration, combined search, date/amount boundaries, all sort options, stable ties, validation, saved-search CRUD, persistence, ownership and cascade deletion',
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
