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
  process.env.ONBOARDING_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '',
);
assert.ok(
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname),
  'Requires local PostgreSQL',
);
const suffix = randomBytes(8).toString('hex');
const databaseName = `fm_onboarding_test_${suffix}`;
const baselineFile = join(tmpdir(), `fm-onboarding-baseline-${suffix}.prisma`);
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
  // Establish a PostgreSQL baseline without the new flag, then test the actual migration.
  const baseline = (await readFile('prisma/schema.prisma', 'utf8')).replace(
    /^.*onboardingCompleted.*$/m,
    '',
  );
  await writeFile(baselineFile, baseline);
  prismaCommand(['db', 'push', '--schema', baselineFile, '--skip-generate']);
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  await database.$executeRaw`INSERT INTO users (id, email, "fullName", "updatedAt") VALUES ('legacy-user', 'legacy@example.invalid', 'Legacy', NOW())`;
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261203010000_experience_onboarding/migration.sql',
  ]);
  assert.equal(
    (await database.user.findUnique({ where: { id: 'legacy-user' } }))
      .onboardingCompleted,
    true,
  );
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
  stage = 'first wallet setup, ownership, validation, retries and migration';
  const session = await register('new-user');
  assert.equal(session.user.onboardingCompleted, false);
  assert.equal((await ok('auth/login', null, { email: session.user.email, password })).user.onboardingCompleted, false);
  const originalWallet = await database.wallet.findFirst({
    where: { userId: session.user.id },
  });
  const body = {
    walletName: 'Travel cash',
    baseCurrency: 'USD',
    openingBalance: 1234.56,
  };
  assert.equal((await call('auth/onboarding', null, body)).status, 401);
  for (const invalid of [
    { ...body, openingBalance: -1 },
    { ...body, openingBalance: 1.234 },
    { ...body, openingBalance: 1e15 },
    { ...body, baseCurrency: 'XXX' },
    { ...body, walletName: '   ' },
    { ...body, userId: 'legacy-user' },
  ])
    assert.equal((await call('auth/onboarding', session, invalid)).status, 400);
  assert.equal(
    (await database.user.findUnique({ where: { id: session.user.id } }))
      .onboardingCompleted,
    false,
  );
  const concurrent = await Promise.all(
    Array.from({ length: 5 }, () => ok('auth/onboarding', session, body)),
  );
  assert.ok(
    concurrent.every(
      (result) => result.onboardingCompleted && result.baseCurrency === 'USD',
    ),
  );
  assert.equal(
    await database.wallet.count({ where: { userId: session.user.id } }),
    1,
  );
  const wallet = await database.wallet.findUnique({
    where: { id: originalWallet.id },
  });
  assert.equal(wallet.name, body.walletName);
  assert.equal(wallet.currency, 'USD');
  assert.equal(String(wallet.balance), '1234.56');
  assert.equal(
    await database.transaction.count({ where: { userId: session.user.id } }),
    0,
  );
  await ok('auth/onboarding', session, { ...body, openingBalance: 999 });
  assert.equal(
    String(
      (await database.wallet.findUnique({ where: { id: wallet.id } })).balance,
    ),
    '1234.56',
  );
  const other = await register('other-user');
  const otherWallet = await database.wallet.findFirst({
    where: { userId: other.user.id },
  });
  await database.wallet.update({
    where: { id: otherWallet.id },
    data: { balance: 75 },
  });
  assert.equal((await call('auth/onboarding', other, body)).status, 409);
  assert.equal(
    (await ok('auth/onboarding/skip', other, {})).onboardingCompleted,
    true,
  );
  assert.equal(
    String(
      (await database.wallet.findUnique({ where: { id: otherWallet.id } }))
        .balance,
    ),
    '75',
  );
  const noWallet = await register('no-wallet');
  await database.wallet.deleteMany({ where: { userId: noWallet.user.id } });
  await ok('auth/onboarding', noWallet, body);
  assert.equal(
    await database.wallet.count({ where: { userId: noWallet.user.id } }),
    1,
  );
  const multiple = await register('multiple-wallets');
  await ok('wallets', multiple, {
    name: 'Second',
    balance: 0,
    currency: 'VND',
  });
  assert.equal((await call('auth/onboarding', multiple, body)).status, 409);
  assert.equal((await ok('auth/me', session)).onboardingCompleted, true);
  assert.equal((await ok('auth/login', null, { email: session.user.email, password })).user.onboardingCompleted, true);
  assert.equal(
    (await database.user.findUnique({ where: { id: 'legacy-user' } }))
      .baseCurrency,
    'VND',
  );
  console.log(
    'PASS actual migration, existing account preservation, DTO validation, authenticated ownership, concurrent setup, retry idempotency, opening balance accuracy and skip safety',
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
