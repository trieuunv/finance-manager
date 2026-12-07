// Uses a throwaway local database; never modifies the configured application database.
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { readFile, writeFile, unlink } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createRequire } from 'node:module';
import { spawnSync } from 'node:child_process';
import { verifyRequests } from './requests.cases.mjs';
import { verifyAdminAudit } from './admin-audit.cases.mjs';
const require = createRequire(import.meta.url);
try {
  process.loadEnvFile('.env');
} catch {
  /* CI supplies configuration. */
}
const { PrismaClient } = require('@prisma/client');
const source = new URL(
  process.env.ADMIN_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '',
);
assert.ok(
  ['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname),
  'Requires local PostgreSQL',
);
const suffix = randomBytes(8).toString('hex');
const databaseName = `fm_admin_test_${suffix}`;
const baselineFile = join(tmpdir(), `fm-admin-baseline-${suffix}.prisma`);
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
let stage = 'create database and apply admin RBAC migration';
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
    .replace(/model ServiceRequest \{[\s\S]*?^\}/m, '')
    .replace(/^\s*serviceRequests\s+ServiceRequest\[\].*$/m, '')
    .replace(/model OperationalRun \{[\s\S]*?^\}/m, '')
    .replace(/model AdminAuditLog \{[\s\S]*?^\}/m, '')
    .replace(/enum UserRole \{[\s\S]*?^\}/m, '')
    .replace(/enum UserStatus \{[\s\S]*?^\}/m, '')
    .replace(/^\s*role\s+UserRole.*$/m, '')
    .replace(/^\s*status\s+UserStatus.*$/m, '');
  await writeFile(baselineFile, baseline);
  prismaCommand(['db', 'push', '--schema', baselineFile, '--skip-generate']);
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  await database.$executeRaw`INSERT INTO users (id, email, "fullName", "updatedAt") VALUES ('legacy-admin-candidate', 'legacy@example.invalid', 'Legacy', NOW())`;
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261205000000_admin_rbac/migration.sql',
  ]);
  process.env.DATABASE_URL = testUrl.toString();
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261206000000_operational_monitoring/migration.sql',
  ]);
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261207000000_service_requests/migration.sql',
  ]);
  prismaCommand([
    'db',
    'execute',
    '--schema',
    'prisma/schema.prisma',
    '--file',
    'prisma/migrations/20261208000000_admin_audit_history/migration.sql',
  ]);
  const migrated = await database.user.findUnique({
    where: { id: 'legacy-admin-candidate' },
  });
  assert.equal(migrated.role, 'USER');
  assert.equal(migrated.status, 'ACTIVE');
  await database.$disconnect();
  process.env.JWT_SECRET = randomBytes(32).toString('hex');
  process.env.MFA_ENCRYPTION_KEY = randomBytes(32).toString('base64');
  process.env.SMTP_HOST = '';
  process.env.MAIL_FROM = '';
  process.env.FCM_ENABLED = 'false';
  process.env.NODE_ENV = 'test';
  process.env.ADMIN_EMAILS = 'ordinary@example.invalid';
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
  // Keep operational fixture rows stable; background-worker behavior has separate tests.
  const { SchedulerRegistry } = require('@nestjs/schedule');
  for (const job of app.get(SchedulerRegistry).getCronJobs().values())
    job.stop();
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  const base = `${await app.getUrl()}/api/v1`;
  const password = 'FixturePassword!123';
  async function call(path, session, body, method) {
    const response = await fetch(`${base}/${path}`, {
      method: method ?? (body === undefined ? 'GET' : 'POST'),
      headers: {
        'Content-Type': 'application/json',
        Connection: 'close',
        ...(session ? { Authorization: `Bearer ${session.accessToken}` } : {}),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return {
      status: response.status,
      data: await response.json(),
      cacheControl: response.headers.get('cache-control'),
    };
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

  stage = 'migration defaults and explicit bootstrap';
  const { JwtService } = require('@nestjs/jwt');
  const { tokenHash } = require('../dist/auth/session.service.js');
  const jwt = app.get(JwtService);
  const login = (session) =>
    ok('auth/login', null, { email: session.user.email, password });
  const root = await register('root');
  const ordinary = await register('ordinary');
  assert.equal(root.user.role, 'USER');
  assert.equal(root.user.status, 'ACTIVE');
  const bootstrap = (email) =>
    spawnSync(
      process.execPath,
      ['scripts/bootstrap-admin.mjs', '--email', email],
      {
        env: { ...process.env, DATABASE_URL: testUrl.toString() },
        encoding: 'utf8',
        timeout: 60000,
      },
    );
  await database.user.update({
    where: { id: root.user.id },
    data: { emailVerified: false },
  });
  assert.notEqual(bootstrap(root.user.email).status, 0);
  assert.equal(await database.adminAuditLog.count(), 0);
  await database.user.update({
    where: { id: root.user.id },
    data: { emailVerified: true },
  });
  const promoted = bootstrap(root.user.email);
  assert.equal(
    promoted.status,
    0,
    promoted.stderr.replaceAll(testUrl.toString(), '[test database]'),
  );
  assert.notEqual(bootstrap(ordinary.user.email).status, 0);
  assert.equal((await call('admin/me', root)).status, 401);
  let superAdmin = await login(root);
  assert.equal(superAdmin.user.role, 'SUPER_ADMIN');
  assert.equal((await call('admin/me', superAdmin)).cacheControl, 'no-store');

  stage = 'guard matrix, token claims, mass assignment and response privacy';
  const routes = [
    ['admin/me'],
    ['admin/overview'],
    ['admin/operations'],
    ['admin/monitoring'],
    ['admin/monitoring/runs'],
    ['admin/monitoring/recurring'],
    ['admin/monitoring/deliveries'],
    ['admin/users'],
    [`admin/users/${ordinary.user.id}`],
    [
      `admin/users/${ordinary.user.id}`,
      { fullName: 'Denied edit', reason: 'Denied probe' },
      'PATCH',
    ],
    ['admin/audit-logs'],
    ['admin/categories'],
    ['admin/exchange-rates'],
    [
      'admin/exchange-rates',
      {
        fromCurrency: 'USD',
        toCurrency: 'VND',
        rate: 25000,
        reason: 'Denied probe',
      },
    ],
    [
      `admin/users/${ordinary.user.id}/role`,
      { role: 'ADMIN', reason: 'Denied probe' },
      'PATCH',
    ],
    [
      `admin/users/${ordinary.user.id}/status`,
      { status: 'SUSPENDED', reason: 'Denied probe' },
      'PATCH',
    ],
    [
      `admin/users/${ordinary.user.id}/revoke-sessions`,
      { reason: 'Denied probe' },
    ],
    [
      'admin/categories',
      { name: 'Probe', type: 'EXPENSE', reason: 'Denied probe' },
    ],
    [
      'admin/categories/not-found',
      { name: 'Probe', reason: 'Denied probe' },
      'PATCH',
    ],
    ['exchange-rates', { fromCurrency: 'USD', toCurrency: 'VND', rate: 25000 }],
  ];
  for (const [path, body, method] of routes) {
    assert.equal((await call(path, null, body, method)).status, 401, path);
    assert.equal((await call(path, ordinary, body, method)).status, 403, path);
  }
  const forgedClaims = {
    accessToken: jwt.sign(
      {
        sub: ordinary.user.id,
        sid: ordinary.sessionId,
        purpose: 'access',
        version: 0,
        role: 'SUPER_ADMIN',
      },
      { expiresIn: 900 },
    ),
  };
  assert.equal((await call('admin/overview', forgedClaims)).status, 403);
  assert.equal(
    (
      await call('auth/register', null, {
        email: 'injected@example.invalid',
        password,
        fullName: 'Injected',
        role: 'SUPER_ADMIN',
      })
    ).status,
    400,
  );
  for (const body of [
    { role: 'ADMIN' },
    { status: 'ACTIVE' },
    { emailVerified: true },
  ]) {
    assert.equal((await call('auth/me', ordinary, body, 'PATCH')).status, 400);
  }
  const list = await ok(
    'admin/users?search=ordinary&limit=1&page=1',
    superAdmin,
  );
  assert.equal(list.meta.total, 1);
  assert.equal(list.data[0].id, ordinary.user.id);
  for (const key of [
    'password',
    'twoFactorSecret',
    'pendingTwoFactorSecret',
    'appleSubject',
    'googleSubject',
    'sessionVersion',
    'authSessions',
    'wallets',
    'transactions',
  ])
    assert.ok(!(key in list.data[0]), key);
  for (const query of [
    'limit=101',
    'page=0',
    'limit=x',
    'role=OWNER',
    'status=DELETED',
    'verified=1',
    'sort=fullName',
    'password=x',
  ]) {
    assert.equal(
      (await call(`admin/users?${query}`, superAdmin)).status,
      400,
      query,
    );
  }
  assert.equal((await call('admin/users/not-found', superAdmin)).status, 404);
  assert.equal(
    (await ok(`admin/users?search=${ordinary.user.id}`, superAdmin)).data[0].id,
    ordinary.user.id,
  );
  for (const sort of ['name_asc', 'name_desc', 'newest', 'oldest']) {
    const sorted = (await ok(`admin/users?sort=${sort}&limit=100`, superAdmin))
      .data;
    const key = sort.startsWith('name_') ? 'fullName' : 'createdAt';
    const ascending = sort === 'name_asc' || sort === 'oldest';
    for (let i = 1; i < sorted.length; i++) {
      assert.ok(
        ascending
          ? sorted[i - 1][key] <= sorted[i][key]
          : sorted[i - 1][key] >= sorted[i][key],
      );
    }
  }
  const overview = (await ok('admin/overview', superAdmin)).data;
  assert.ok(
    Object.values(overview).every(
      (value) => Number.isInteger(value) && value >= 0,
    ),
  );

  stage =
    'operational snapshots, valid sessions and notification aggregate privacy';
  const beforeOperations = (await ok('admin/operations?days=7', superAdmin))
    .data;
  const metricsNow = new Date();
  const normalVersion = (
    await database.user.findUnique({ where: { id: ordinary.user.id } })
  ).sessionVersion;
  const sessionInput = {
    userId: ordinary.user.id,
    userVersion: normalVersion,
    deviceLabel: 'Metrics fixture',
    userAgent: '',
    authMethod: 'password',
    expiresAt: new Date(Date.now() + 600000),
  };
  await database.authSession.create({ data: sessionInput });
  await database.authSession.create({
    data: { ...sessionInput, expiresAt: new Date(0) },
  });
  await database.authSession.create({
    data: { ...sessionInput, revokedAt: metricsNow },
  });
  await database.authSession.create({
    data: { ...sessionInput, userVersion: normalVersion + 100 },
  });
  await database.user.update({
    where: { id: 'legacy-admin-candidate' },
    data: { status: 'SUSPENDED' },
  });
  await database.authSession.create({
    data: { ...sessionInput, userId: 'legacy-admin-candidate', userVersion: 0 },
  });
  const mfaUser = await database.user.create({
    data: {
      email: 'metrics-mfa@example.invalid',
      fullName: 'Metrics MFA',
      twoFactorEnabled: true,
    },
  });
  await database.authSession.create({
    data: { ...sessionInput, userId: mfaUser.id, userVersion: 0 },
  });
  const metricsDevice = await database.notificationDevice.create({
    data: {
      userId: ordinary.user.id,
      sessionId: ordinary.sessionId,
      installationId: 'metrics-device',
      platform: 'android',
      permission: 'granted',
      enabled: false,
    },
  });
  for (const [key, status, cancelled] of [
    ['pending', 'PENDING', false],
    ['unknown', 'UNKNOWN', false],
    ['cancelled', 'UNKNOWN', true],
  ]) {
    const event = await database.notificationEvent.create({
      data: {
        userId: ordinary.user.id,
        eventKey: `metrics-${key}`,
        category: 'ENTRY',
        scheduledFor: metricsNow,
        deliverAt: metricsNow,
        title: 'PRIVATE_OPERATIONS_TITLE',
        body: 'PRIVATE_OPERATIONS_BODY',
        cancelledAt: cancelled ? metricsNow : null,
      },
    });
    await database.notificationDelivery.create({
      data: { eventId: event.id, deviceId: metricsDevice.id, status },
    });
  }
  const operations = (await ok('admin/operations?days=7', superAdmin)).data;
  assert.equal(
    operations.summary.validSessions,
    beforeOperations.summary.validSessions + 1,
  );
  assert.equal(operations.deliveries.pending, 1);
  assert.equal(operations.deliveries.attention, 1);
  assert.equal(operations.series.length, 7);
  assert.ok(operations.summary.newUsers >= 3);
  assert.equal(operations.timeZone, 'UTC');
  assert.equal(
    operations.summary.newUsers,
    operations.series.reduce((sum, row) => sum + row.newUsers, 0),
  );
  assert.ok(
    operations.series.every((row) => /^\d{4}-\d{2}-\d{2}$/.test(row.day)),
  );
  assert.ok(!JSON.stringify(operations).includes('PRIVATE_OPERATIONS'));
  assert.equal(
    (await ok('admin/operations?days=30', superAdmin)).data.series.length,
    30,
  );
  for (const query of [
    'days=1',
    'days=365',
    'days=unknown',
    'userId=another',
  ]) {
    assert.equal(
      (await call(`admin/operations?${query}`, superAdmin)).status,
      400,
    );
  }

  stage =
    'monitoring snapshots, execution histories, pagination and metadata privacy';
  const monitorNow = new Date();
  const ago = (ms) => new Date(monitorNow.getTime() - ms);
  await database.operationalRun.createMany({
    data: [
      ...Array.from({ length: 23 }, (_, i) => ({
        id: `monitor-failed-${i.toString().padStart(2, '0')}`,
        source: 'RECURRING',
        status: 'FAILED',
        startedAt: ago(60000),
        finishedAt: ago(59000),
        processed: 0,
        failed: 1,
        errorCode: 'RECURRING_EXECUTION_FAILED',
      })),
      {
        id: 'monitor-stale',
        source: 'NOTIFICATIONS',
        status: 'RUNNING',
        startedAt: ago(600000),
      },
      {
        id: 'monitor-sync',
        source: 'CSV_IMPORT',
        status: 'SUCCEEDED',
        startedAt: ago(1000),
        finishedAt: ago(500),
        processed: 2,
      },
      {
        id: 'monitor-restore',
        source: 'BACKUP_RESTORE',
        status: 'FAILED',
        startedAt: ago(1000),
        finishedAt: ago(500),
        failed: 1,
        errorCode: 'REQUEST_REJECTED',
      },
      {
        id: 'monitor-older',
        source: 'CSV_IMPORT',
        status: 'SUCCEEDED',
        startedAt: ago(8 * 86400000),
        finishedAt: ago(8 * 86400000 - 500),
        processed: 3,
      },
      {
        id: 'monitor-expired',
        source: 'CSV_IMPORT',
        status: 'SUCCEEDED',
        startedAt: ago(31 * 86400000),
        processed: 4,
      },
    ],
  });
  const monitorResponse = await call('admin/monitoring', superAdmin);
  assert.equal(monitorResponse.cacheControl, 'no-store');
  assert.equal(monitorResponse.data.data.runs.FAILED, 24);
  assert.equal(
    monitorResponse.data.data.jobs.find((job) => job.source === 'NOTIFICATIONS')
      .health,
    'STALE',
  );
  assert.equal(
    monitorResponse.data.data.jobs.find((job) => job.source === 'RECURRING')
      .health,
    'ATTENTION',
  );
  const runPage1 = await ok(
    'admin/monitoring/runs?attention=true&limit=20',
    superAdmin,
  );
  const runPage2 = await ok(
    'admin/monitoring/runs?attention=true&limit=20&page=2',
    superAdmin,
  );
  assert.equal(runPage1.meta.total, 24);
  assert.equal(runPage2.data.length, 4);
  assert.ok(
    !runPage1.data.some((run) =>
      runPage2.data.some((other) => other.id === run.id),
    ),
  );
  assert.equal(
    (await ok('admin/monitoring/runs?kind=sync&source=CSV_IMPORT', superAdmin))
      .meta.total,
    1,
  );
  assert.equal(
    (
      await ok(
        'admin/monitoring/runs?kind=sync&source=CSV_IMPORT&days=30',
        superAdmin,
      )
    ).meta.total,
    2,
  );
  assert.equal(
    (await ok('admin/monitoring/runs?kind=jobs&source=CSV_IMPORT', superAdmin))
      .meta.total,
    0,
  );
  for (const query of [
    'days=90',
    'source=OTHER',
    'status=OTHER',
    'kind=other',
    'attention=yes',
    'page=0',
    'limit=101',
    'userId=other',
  ])
    assert.equal(
      (await call(`admin/monitoring/runs?${query}`, superAdmin)).status,
      400,
    );
  assert.equal(
    (await call('admin/monitoring/recurring?state=other', superAdmin)).status,
    400,
  );
  const issueList = await ok('admin/monitoring/deliveries', superAdmin);
  assert.equal(issueList.meta.total, 1);
  assert.equal(issueList.data[0].status, 'UNKNOWN');
  assert.ok(!JSON.stringify(issueList).includes('PRIVATE_OPERATIONS'));
  for (const field of ['token', 'userId', 'deviceId', 'title', 'body'])
    assert.ok(!Object.hasOwn(issueList.data[0], field));
  for (const [key, status, attempts, attemptedAt, scheduledFor] of [
    ['retrying', 'PENDING', 2, ago(60000), monitorNow],
    ['stuck', 'SENDING', 1, ago(360000), monitorNow],
    ['in-flight', 'SENDING', 1, ago(60000), monitorNow],
    ['expired', 'EXPIRED', 1, ago(60000), monitorNow],
    ['old', 'UNKNOWN', 1, ago(8 * 86400000), ago(8 * 86400000)],
    [
      'future',
      'UNKNOWN',
      1,
      monitorNow,
      new Date(monitorNow.getTime() + 86400000),
    ],
  ]) {
    const event = await database.notificationEvent.create({
      data: {
        userId: ordinary.user.id,
        eventKey: `monitor-delivery-${key}`,
        category: 'ENTRY',
        scheduledFor,
        deliverAt: scheduledFor,
        title: 'PRIVATE_MONITORING_TITLE',
        body: 'PRIVATE_MONITORING_BODY',
      },
    });
    await database.notificationDelivery.create({
      data: {
        eventId: event.id,
        deviceId: metricsDevice.id,
        status,
        attempts,
        attemptedAt,
      },
    });
  }
  assert.equal(
    (await ok('admin/monitoring/deliveries', superAdmin)).meta.total,
    4,
  );
  assert.equal(
    (await ok('admin/monitoring/deliveries?days=30', superAdmin)).meta.total,
    5,
  );
  assert.equal(
    (await ok('admin/monitoring', superAdmin)).data.deliveryAttention,
    4,
  );

  // Observe actual jobs and import failures through the running application.
  const monitorWallet = await database.wallet.create({
    data: {
      userId: ordinary.user.id,
      name: 'PRIVATE_MONITORING_WALLET',
      balance: 100,
    },
  });
  const monitorCategory = await database.category.create({
    data: {
      userId: ordinary.user.id,
      name: 'PRIVATE_MONITORING_CATEGORY',
      type: 'EXPENSE',
    },
  });
  const monitorSchedule = await database.recurringTransaction.create({
    data: {
      userId: ordinary.user.id,
      walletId: monitorWallet.id,
      categoryId: monitorCategory.id,
      amount: 1,
      type: 'EXPENSE',
      frequency: 'DAILY',
      startDate: ago(2000),
      nextExecutionDate: ago(2000),
    },
  });
  const dueSchedules = await ok(
    'admin/monitoring/recurring?state=due',
    superAdmin,
  );
  assert.ok(
    dueSchedules.data.some((row) => row.id === monitorSchedule.id && row.isDue),
  );
  assert.ok(!JSON.stringify(dueSchedules).includes('PRIVATE_MONITORING'));
  for (const field of ['amount', 'walletId', 'userId', 'categoryId'])
    assert.ok(!Object.hasOwn(dueSchedules.data[0], field));
  const {
    RecurringTransactionsService,
  } = require('../dist/recurring-transactions/recurring-transactions.service.js');
  const recurringWorker = app.get(RecurringTransactionsService);
  assert.equal((await recurringWorker.processDue()).executed, 1);
  let observedRun = (
    await ok('admin/monitoring/runs?source=RECURRING&limit=1', superAdmin)
  ).data[0];
  assert.equal(observedRun.status, 'SUCCEEDED');
  assert.equal(observedRun.processed, 1);
  await database.wallet.update({
    where: { id: monitorWallet.id },
    data: { balance: 0 },
  });
  await database.recurringTransaction.update({
    where: { id: monitorSchedule.id },
    data: { nextExecutionDate: ago(1000) },
  });
  assert.equal((await recurringWorker.processDue()).skipped, 1);
  observedRun = (
    await ok('admin/monitoring/runs?source=RECURRING&limit=1', superAdmin)
  ).data[0];
  assert.equal(observedRun.status, 'PARTIAL');
  assert.equal(observedRun.errorCode, 'INSUFFICIENT_BALANCE');
  // Keep later unrelated assertions stable.
  await database.recurringTransaction.update({
    where: { id: monitorSchedule.id },
    data: { isActive: false },
  });
  assert.equal(
    (await call('data/backup/import', ordinary, { format: 'invalid' })).status,
    400,
  );
  const rejectedRestore = (
    await ok('admin/monitoring/runs?source=BACKUP_RESTORE&limit=1', superAdmin)
  ).data[0];
  assert.equal(rejectedRestore.status, 'FAILED');
  assert.equal(rejectedRestore.errorCode, 'REQUEST_REJECTED');
  const csvImport = {
    walletId: monitorWallet.id,
    csv: 'date,amount,type,note\n2026-12-05,10,INCOME,PRIVATE_MONITORING_CSV',
    mapping: { date: 0, amount: 1, type: 2, note: 3 },
  };
  assert.equal(
    (await ok('data/transactions/import', ordinary, csvImport)).imported,
    1,
  );
  assert.equal(
    (await ok('data/transactions/import', ordinary, csvImport)).duplicates,
    1,
  );
  const observedImport = (
    await ok('admin/monitoring/runs?source=CSV_IMPORT&limit=1', superAdmin)
  ).data[0];
  assert.equal(observedImport.status, 'SUCCEEDED');
  assert.equal(observedImport.skipped, 1);
  assert.ok(!JSON.stringify(observedImport).includes('PRIVATE_MONITORING'));
  const backup = await ok('data/backup', ordinary);
  assert.ok(!Object.hasOwn(backup.data, 'operationalRuns'));
  const retainedRunCount = await database.operationalRun.count();
  await ok('data/backup/import', ordinary, { ...backup, strategy: 'merge' });
  assert.equal(await database.operationalRun.count(), retainedRunCount + 1);
  const observedRestore = (
    await ok('admin/monitoring/runs?source=BACKUP_RESTORE&limit=1', superAdmin)
  ).data[0];
  assert.equal(observedRestore.status, 'SUCCEEDED');
  assert.equal(observedRestore.processed, 1);
  const {
    MonitoringService,
  } = require('../dist/monitoring/monitoring.service.js');
  await app.get(MonitoringService).cleanup();
  assert.equal(
    await database.operationalRun.count({ where: { id: 'monitor-expired' } }),
    0,
  );
  assert.equal(
    await database.operationalRun.count({ where: { id: 'monitor-older' } }),
    1,
  );

  stage =
    'verified role grants, permission boundaries and immediate session revocation';
  const staff = await register('staff');
  const unverified = await register('unverified');
  await database.user.update({
    where: { id: unverified.user.id },
    data: { emailVerified: false, role: 'ADMIN' },
  });
  assert.equal((await call('admin/me', unverified)).status, 403);
  const unverifiedList = (await ok('admin/users?verified=false', superAdmin))
    .data;
  assert.ok(unverifiedList.some((user) => user.id === unverified.user.id));
  assert.ok(unverifiedList.every((user) => !user.emailVerified));
  assert.ok(
    (await ok('admin/users?verified=true', superAdmin)).data.every(
      (user) => user.emailVerified,
    ),
  );
  assert.equal(
    (
      await call(
        `admin/users/${unverified.user.id}/role`,
        superAdmin,
        { role: 'SUPER_ADMIN', reason: 'Unverified promotion' },
        'PATCH',
      )
    ).status,
    400,
  );
  const device = await database.notificationDevice.create({
    data: {
      userId: staff.user.id,
      sessionId: staff.sessionId,
      installationId: 'admin-fixture',
      platform: 'android',
      permission: 'granted',
      token: 'private-device-token',
      enabled: true,
    },
  });
  await database.twoFactorChallenge.create({
    data: {
      tokenHash: tokenHash('pending-proof'),
      userId: staff.user.id,
      userVersion: 0,
      deviceLabel: 'Fixture',
      userAgent: '',
      authMethod: 'password',
      expiresAt: new Date(Date.now() + 60000),
    },
  });
  await ok(
    `admin/users/${staff.user.id}/role`,
    superAdmin,
    { role: 'ADMIN', reason: 'Assign operations role' },
    'PATCH',
  );
  assert.equal((await call('auth/me', staff)).status, 401);
  assert.equal(
    (await call('auth/refresh', null, { refreshToken: staff.refreshToken }))
      .status,
    401,
  );
  assert.equal(
    await database.twoFactorChallenge.count({
      where: { userId: staff.user.id },
    }),
    0,
  );
  const disabledDevice = await database.notificationDevice.findUnique({
    where: { id: device.id },
  });
  assert.equal(disabledDevice.enabled, false);
  assert.equal(disabledDevice.token, null);
  let admin = await login(staff);
  for (const path of [
    'admin/monitoring',
    'admin/monitoring/runs',
    'admin/monitoring/recurring',
    'admin/monitoring/deliveries',
  ])
    assert.equal((await call(path, admin)).status, 200);
  stage = 'support and personal-data requests';
  await verifyRequests({
    call,
    ok,
    register,
    database,
    ordinary,
    admin,
    superAdmin,
    password,
  });
  stage = 'account profile management and stale-write protection';
  const accountPath = `admin/users/${ordinary.user.id}`;
  const originalProfile = (await ok(accountPath, admin)).data;
  for (const body of [
    { fullName: ' ', reason: 'Invalid blank name' },
    { fullName: 'x'.repeat(101), reason: 'Invalid long name' },
    {
      fullName: 'Changed',
      reason: 'Email injection',
      email: 'other@example.invalid',
    },
    { fullName: 'Changed', reason: 'Status injection', status: 'SUSPENDED' },
    { fullName: 'Changed', reason: 'Null version', expectedUpdatedAt: null },
  ])
    assert.equal((await call(accountPath, admin, body, 'PATCH')).status, 400);
  for (const target of [
    admin.user.id,
    superAdmin.user.id,
    unverified.user.id,
  ]) {
    assert.equal(
      (
        await call(
          `admin/users/${target}`,
          admin,
          { fullName: 'Denied', reason: 'Target protection' },
          'PATCH',
        )
      ).status,
      403,
    );
  }
  const profile = (
    await ok(
      accountPath,
      admin,
      {
        fullName: '  Reviewed member  ',
        reason: 'Correct display name',
        expectedUpdatedAt: originalProfile.updatedAt,
      },
      'PATCH',
    )
  ).data;
  assert.equal(profile.fullName, 'Reviewed member');
  assert.equal(profile.email, originalProfile.email);
  assert.equal((await call('auth/me', ordinary)).status, 200);
  const profileLog = await database.adminAuditLog.findFirst({
    where: { action: 'USER_PROFILE_UPDATED', targetId: ordinary.user.id },
  });
  assert.deepEqual(profileLog.after, { fields: ['fullName'] });
  assert.ok(!JSON.stringify(profileLog).includes('Reviewed member'));
  const profileLogs = await database.adminAuditLog.count({
    where: { action: 'USER_PROFILE_UPDATED', targetId: ordinary.user.id },
  });
  await ok(
    accountPath,
    admin,
    {
      fullName: profile.fullName,
      reason: 'No-op edit',
      expectedUpdatedAt: profile.updatedAt,
    },
    'PATCH',
  );
  assert.equal(
    await database.adminAuditLog.count({
      where: { action: 'USER_PROFILE_UPDATED', targetId: ordinary.user.id },
    }),
    profileLogs,
  );
  for (const [path, body] of [
    [
      accountPath,
      { fullName: 'Stale edit', expectedUpdatedAt: originalProfile.updatedAt },
    ],
    [
      `${accountPath}/status`,
      { status: 'SUSPENDED', expectedUpdatedAt: originalProfile.updatedAt },
    ],
    [
      `${accountPath}/status`,
      { status: 'SUSPENDED', expectedStatus: 'SUSPENDED' },
    ],
  ])
    assert.equal(
      (
        await call(
          path,
          admin,
          { ...body, reason: 'Stale account view' },
          'PATCH',
        )
      ).status,
      409,
    );
  assert.equal((await call('auth/me', ordinary)).status, 200);
  assert.equal((await ok(accountPath, admin)).data.status, 'ACTIVE');
  assert.equal(
    (await ok('admin/me', admin)).data.permissions.includes('roles:manage'),
    false,
  );
  assert.equal(
    (
      await call(
        `admin/users/${ordinary.user.id}/role`,
        admin,
        { role: 'SUPER_ADMIN', reason: 'Escalation probe' },
        'PATCH',
      )
    ).status,
    403,
  );
  for (const target of [
    superAdmin.user.id,
    admin.user.id,
    unverified.user.id,
  ]) {
    assert.equal(
      (
        await call(
          `admin/users/${target}/status`,
          admin,
          { status: 'SUSPENDED', reason: 'Protected target' },
          'PATCH',
        )
      ).status,
      403,
    );
    assert.equal(
      (
        await call(`admin/users/${target}/revoke-sessions`, admin, {
          reason: 'Protected target',
        })
      ).status,
      403,
    );
  }
  assert.equal(
    (
      await call(
        `admin/users/${superAdmin.user.id}/role`,
        superAdmin,
        { role: 'USER', reason: 'Self demotion' },
        'PATCH',
      )
    ).status,
    403,
  );
  assert.equal(
    (
      await call(
        `admin/users/${ordinary.user.id}/status`,
        admin,
        { status: 'SUSPENDED', reason: ' ' },
        'PATCH',
      )
    ).status,
    400,
  );

  stage = 'suspension, refresh/MFA rejection, reactivation and forced logout';
  const beforeSuspension = (await ok(accountPath, admin)).data;
  await ok(
    `admin/users/${ordinary.user.id}/status`,
    admin,
    {
      status: 'SUSPENDED',
      expectedStatus: 'ACTIVE',
      expectedUpdatedAt: beforeSuspension.updatedAt,
      reason: 'Account review',
    },
    'PATCH',
  );
  assert.equal((await call('wallets', ordinary)).status, 401);
  const statusHistory = (
    await ok(
      `admin/audit-logs?targetType=USER&targetId=${ordinary.user.id}`,
      admin,
    )
  ).data;
  assert.ok(
    statusHistory.some(
      (event) =>
        event.action === 'USER_STATUS_CHANGED' &&
        event.reason === 'Account review' &&
        event.after.status === 'SUSPENDED',
    ),
  );
  const suspendedCount = await database.adminAuditLog.count({
    where: { action: 'USER_STATUS_CHANGED', targetId: ordinary.user.id },
  });
  await ok(
    `${accountPath}/status`,
    admin,
    {
      status: 'SUSPENDED',
      expectedStatus: 'SUSPENDED',
      reason: 'No-op suspension',
    },
    'PATCH',
  );
  assert.equal(
    await database.adminAuditLog.count({
      where: { action: 'USER_STATUS_CHANGED', targetId: ordinary.user.id },
    }),
    suspendedCount,
  );
  assert.equal(
    (await call('auth/refresh', null, { refreshToken: ordinary.refreshToken }))
      .status,
    401,
  );
  assert.equal(
    (await call('auth/login', null, { email: ordinary.user.email, password }))
      .status,
    401,
  );
  const suspended = await database.user.findUnique({
    where: { id: ordinary.user.id },
  });
  const injectedSession = await database.authSession.create({
    data: {
      userId: ordinary.user.id,
      userVersion: suspended.sessionVersion,
      deviceLabel: 'Restored fixture',
      userAgent: '',
      authMethod: 'password',
      expiresAt: new Date(Date.now() + 60000),
    },
  });
  assert.equal(
    (
      await call('wallets', {
        accessToken: jwt.sign({
          sub: ordinary.user.id,
          sid: injectedSession.id,
          purpose: 'access',
          version: suspended.sessionVersion,
        }),
      })
    ).status,
    401,
  );
  await ok(
    `admin/users/${ordinary.user.id}/status`,
    admin,
    { status: 'ACTIVE', reason: 'Review completed' },
    'PATCH',
  );
  assert.equal((await call('wallets', ordinary)).status, 401);
  let member = await login(ordinary);
  assert.equal((await call('wallets', member)).status, 200);
  await ok(`admin/users/${member.user.id}/revoke-sessions`, admin, {
    reason: 'Sign out lost device',
  });
  assert.equal((await call('wallets', member)).status, 401);
  member = await login(ordinary);

  stage = 'shared category administration and legacy exchange-rate protection';
  const parent = (
    await ok('admin/categories', admin, {
      name: 'Transport template',
      type: 'EXPENSE',
      reason: 'New template',
    })
  ).data;
  const child = (
    await ok('admin/categories', admin, {
      name: 'Train template',
      type: 'EXPENSE',
      parentId: parent.id,
      reason: 'New child template',
    })
  ).data;
  const personal = (
    await ok('categories', member, { name: 'Personal', type: 'EXPENSE' })
  ).data;
  assert.equal(
    (
      await call(
        `admin/categories/${personal.id}`,
        admin,
        { name: 'Foreign', reason: 'Owner scope probe' },
        'PATCH',
      )
    ).status,
    404,
  );
  for (const dto of [
    { parentId: personal.id, type: 'EXPENSE' },
    { parentId: parent.id, type: 'INCOME' },
    { parentId: child.id, type: 'EXPENSE' },
  ])
    assert.equal(
      (
        await call('admin/categories', admin, {
          name: 'Bad parent',
          reason: 'Hierarchy probe',
          ...dto,
        })
      ).status,
      400,
    );
  assert.equal(
    (
      await call(
        `admin/categories/${parent.id}`,
        admin,
        { type: 'INCOME', reason: 'History mutation' },
        'PATCH',
      )
    ).status,
    400,
  );
  await ok(
    `admin/categories/${parent.id}`,
    admin,
    { name: 'Transport', isArchived: true, reason: 'Retire old template' },
    'PATCH',
  );
  const childHistory = await ok(
    `admin/audit-logs?targetType=CATEGORY&targetId=${child.id}&action=SYSTEM_CATEGORY_UPDATED`,
    admin,
  );
  assert.ok(
    childHistory.data.some(
      (entry) =>
        entry.before.isArchived === false &&
        entry.after.isArchived === true &&
        entry.after.sourceCategoryId === parent.id &&
        entry.reason === 'Retire old template',
    ),
  );
  assert.equal(
    (await database.category.findUnique({ where: { id: child.id } }))
      .isArchived,
    true,
  );
  assert.equal(
    (
      await call(
        `admin/categories/${child.id}`,
        admin,
        { isArchived: false, reason: 'Restore child first' },
        'PATCH',
      )
    ).status,
    400,
  );
  const rootCategories = await ok(
    'admin/categories?rootOnly=true&archived=true&search=transport&type=EXPENSE',
    admin,
  );
  assert.equal(rootCategories.data.length, 1);
  assert.equal(rootCategories.data[0].id, parent.id);
  const childResult = await ok('admin/categories?search=train', admin);
  assert.equal(childResult.data[0].parent.name, 'Transport');
  for (const query of ['rootOnly=1', 'archived=yes', 'type=TRANSFER']) {
    assert.equal((await call(`admin/categories?${query}`, admin)).status, 400);
  }
  const categories = await ok('admin/categories?limit=1', admin);
  assert.ok(categories.meta.total >= 2);
  assert.ok(categories.data.every((category) => category.userId === null));
  const rate = await ok('exchange-rates', admin, {
    fromCurrency: 'USD',
    toCurrency: 'VND',
    rate: 25000,
    effectiveDate: '2026-12-05',
  });
  assert.equal(rate.data.rate, 25000);

  stage = 'paginated rate history, validation, audit reasons and stale edits';
  const ratePayload = {
    fromCurrency: ' usd ',
    toCurrency: 'vnd',
    rate: 25123.123456,
    effectiveDate: '2026-12-05',
    reason: 'Reviewed bank quote',
    expectedUpdatedAt: rate.data.updatedAt,
  };
  const editedRate = (await ok('admin/exchange-rates', admin, ratePayload))
    .data;
  assert.equal(editedRate.id, rate.data.id);
  assert.equal(editedRate.rate, ratePayload.rate);
  const auditCount = await database.adminAuditLog.count();
  const staleRate = await call('admin/exchange-rates', admin, {
    ...ratePayload,
    expectedUpdatedAt: '2000-01-01T00:00:00Z',
    rate: 1,
  });
  assert.equal(staleRate.status, 409);
  assert.equal(
    (
      await database.exchangeRate.findUnique({ where: { id: editedRate.id } })
    ).rate.toNumber(),
    ratePayload.rate,
  );
  const rateLogs = await ok(
    `admin/audit-logs?targetType=EXCHANGE_RATE&targetId=${editedRate.id}`,
    admin,
  );
  assert.ok(rateLogs.data.some((log) => log.reason === 'Reviewed bank quote'));
  for (const invalid of [
    { reason: ' ' },
    { reason: null },
    { rate: 0 },
    { rate: -1 },
    { rate: 0.1234567 },
    { rate: 1e12 },
    { fromCurrency: '123' },
    { toCurrency: 'US$' },
    { toCurrency: 'USD' },
    { effectiveDate: '2026-02-30' },
    { expectedUpdatedAt: null },
  ]) {
    assert.equal(
      (
        await call('admin/exchange-rates', admin, {
          ...ratePayload,
          ...invalid,
        })
      ).status,
      400,
      JSON.stringify(invalid),
    );
  }
  assert.equal(await database.adminAuditLog.count(), auditCount);
  await database.exchangeRate.createMany({
    data: Array.from({ length: 205 }, (_, index) => ({
      fromCurrency: 'AUD',
      toCurrency: 'VND',
      rate: 16000 + index,
      effectiveDate: new Date(Date.UTC(2025, 0, index + 1)),
    })),
  });
  const history = await call(
    'admin/exchange-rates?from=aud&to=vnd&page=3&limit=100',
    admin,
  );
  assert.equal(history.cacheControl, 'no-store');
  assert.equal(history.data.meta.total, 205);
  assert.equal(history.data.data.length, 5);
  assert.equal(
    history.data.data.at(-1).effectiveDate.slice(0, 10),
    '2025-01-01',
  );
  const dateBoundary = await ok(
    'admin/exchange-rates?from=AUD&startDate=2025-01-01&endDate=2025-01-01',
    admin,
  );
  assert.equal(dateBoundary.data.length, 1);
  assert.equal(dateBoundary.data[0].rate, 16000);
  for (const query of [
    'page=0',
    'limit=101',
    'from=123',
    'startDate=2026-02-30',
    'startDate=2026-12-06&endDate=2026-12-05',
    'unknown=1',
  ]) {
    assert.equal(
      (await call(`admin/exchange-rates?${query}`, admin)).status,
      400,
      query,
    );
  }

  stage =
    'admin rate updates preserve dated direct, inverse and VND-pivot quotes';
  await ok('admin/exchange-rates', admin, {
    fromCurrency: 'USD',
    toCurrency: 'VND',
    rate: 100000,
    effectiveDate: '2027-01-01',
    reason: 'Future quote must not affect historical conversions',
  });
  const directQuote = await ok(
    'exchange-rates/convert?amount=2&from=USD&to=VND&date=2026-12-05',
    member,
  );
  assert.equal(directQuote.data.result, Math.round(2 * editedRate.rate));
  assert.equal(directQuote.data.rate, editedRate.rate);
  assert.equal(directQuote.data.effectiveDate.slice(0, 10), '2026-12-05');
  const inverseQuote = await ok(
    `exchange-rates/convert?amount=${editedRate.rate}&from=VND&to=USD&date=2026-12-05`,
    member,
  );
  assert.equal(inverseQuote.data.result, 1);
  const crossQuote = await ok(
    'exchange-rates/convert?amount=10&from=USD&to=AUD&date=2026-12-05',
    member,
  );
  assert.equal(
    crossQuote.data.result,
    Number(((10 * editedRate.rate) / 16204).toFixed(2)),
  );
  assert.equal(crossQuote.data.effectiveDate.slice(0, 10), '2025-07-24');
  const unavailableQuote = await ok(
    'exchange-rates/convert?amount=2&from=USD&to=VND&date=2026-12-04',
    member,
  );
  assert.equal(unavailableQuote.data.result, null);

  const archivedParent = await database.category.findUnique({
    where: { id: parent.id },
  });
  assert.equal(
    (
      await call(
        `admin/categories/${parent.id}`,
        admin,
        {
          name: 'Stale name',
          reason: 'Stale edit',
          expectedUpdatedAt: parent.updatedAt,
        },
        'PATCH',
      )
    ).status,
    409,
  );
  assert.equal(
    (await database.category.findUnique({ where: { id: parent.id } })).name,
    'Transport',
  );
  await ok(
    `admin/categories/${parent.id}`,
    admin,
    {
      isArchived: false,
      reason: 'Restore root',
      expectedUpdatedAt: archivedParent.updatedAt.toISOString(),
    },
    'PATCH',
  );
  assert.equal(
    (await database.category.findUnique({ where: { id: child.id } }))
      .isArchived,
    true,
  );
  const archivedChild = await database.category.findUnique({
    where: { id: child.id },
  });
  await ok(
    `admin/categories/${child.id}`,
    admin,
    {
      isArchived: false,
      reason: 'Restore child',
      expectedUpdatedAt: archivedChild.updatedAt.toISOString(),
    },
    'PATCH',
  );
  assert.equal(
    (await database.category.findUnique({ where: { id: child.id } }))
      .isArchived,
    false,
  );

  stage = 'atomic audit rollback, safe logs and privileged account deletion';
  await database.$executeRawUnsafe(
    `ALTER TABLE admin_audit_logs ADD CONSTRAINT admin_test_audit_failure CHECK (reason <> 'force rollback')`,
  );
  const beforeRollback = (await ok(`admin/users/${member.user.id}`, admin))
    .data;
  assert.equal(
    (
      await call('admin/exchange-rates', admin, {
        ...ratePayload,
        expectedUpdatedAt: editedRate.updatedAt,
        rate: 1,
        reason: 'force rollback',
      })
    ).status,
    500,
  );
  assert.equal(
    (
      await database.exchangeRate.findUnique({ where: { id: editedRate.id } })
    ).rate.toNumber(),
    editedRate.rate,
  );
  assert.equal(
    (
      await call(
        `admin/categories/${parent.id}`,
        admin,
        {
          name: 'Rollback category',
          reason: 'force rollback',
        },
        'PATCH',
      )
    ).status,
    500,
  );
  assert.equal(
    (await database.category.findUnique({ where: { id: parent.id } })).name,
    'Transport',
  );
  assert.equal(
    (
      await call(
        `admin/users/${member.user.id}`,
        admin,
        { fullName: 'Rollback profile', reason: 'force rollback' },
        'PATCH',
      )
    ).status,
    500,
  );
  assert.equal(
    (await ok(`admin/users/${member.user.id}`, admin)).data.fullName,
    beforeRollback.fullName,
  );
  assert.equal(
    (
      await call(
        `admin/users/${member.user.id}/status`,
        admin,
        { status: 'SUSPENDED', reason: 'force rollback' },
        'PATCH',
      )
    ).status,
    500,
  );
  await database.$executeRawUnsafe(
    'ALTER TABLE admin_audit_logs DROP CONSTRAINT admin_test_audit_failure',
  );
  assert.equal(
    (await database.user.findUnique({ where: { id: member.user.id } })).status,
    'ACTIVE',
  );
  assert.equal((await call('wallets', member)).status, 200);
  const logs = await ok(
    `admin/audit-logs?targetType=USER&targetId=${member.user.id}`,
    superAdmin,
  );
  assert.ok(
    logs.data.some(
      (log) =>
        log.action === 'USER_STATUS_CHANGED' && log.actorId === admin.user.id,
    ),
  );
  assert.ok(!JSON.stringify(logs).includes('force rollback'));
  assert.ok(!JSON.stringify(logs).includes('private-device-token'));
  assert.equal(
    (
      await call(
        'data/account',
        superAdmin,
        { confirmEmail: root.user.email, currentPassword: password },
        'DELETE',
      )
    ).status,
    400,
  );

  stage =
    'audit search, UTC boundaries, pagination, permissions and append-only storage';
  await verifyAdminAudit({
    database,
    call,
    admin,
    superAdmin,
    ordinary: member,
  });

  stage =
    'concurrent role changes preserve an active SUPER_ADMIN and stale privileges fail';
  const secondRoot = await register('second-root');
  await ok(
    `admin/users/${secondRoot.user.id}/role`,
    superAdmin,
    { role: 'SUPER_ADMIN', reason: 'Second administrator' },
    'PATCH',
  );
  const second = await login(secondRoot);
  const concurrent = await Promise.all([
    call(
      `admin/users/${second.user.id}/role`,
      superAdmin,
      { role: 'USER', reason: 'Concurrent demotion A' },
      'PATCH',
    ),
    call(
      `admin/users/${superAdmin.user.id}/role`,
      second,
      { role: 'USER', reason: 'Concurrent demotion B' },
      'PATCH',
    ),
  ]);
  assert.equal(concurrent.filter((result) => result.status === 200).length, 1);
  assert.ok(
    concurrent.every((result) => [200, 401, 403, 409].includes(result.status)),
  );
  assert.equal(
    await database.user.count({
      where: { role: 'SUPER_ADMIN', status: 'ACTIVE', emailVerified: true },
    }),
    1,
  );
  await ok(
    `admin/users/${staff.user.id}/role`,
    concurrent[0].status === 200 ? superAdmin : second,
    { role: 'USER', reason: 'Remove administrative access' },
    'PATCH',
  );
  assert.equal((await call('admin/me', admin)).status, 401);
  admin = await login(staff);
  assert.equal((await call('admin/me', admin)).status, 403);
  stage =
    'demotion permits account deletion while preserving administrative audit history';
  const retainedAuditCount = await database.adminAuditLog.count({
    where: { actorId: staff.user.id },
  });
  assert.ok(retainedAuditCount > 0);
  await ok(
    'data/account',
    admin,
    { confirmEmail: staff.user.email, currentPassword: password },
    'DELETE',
  );
  assert.equal(
    await database.user.findUnique({ where: { id: staff.user.id } }),
    null,
  );
  assert.equal(
    await database.adminAuditLog.count({ where: { actorId: staff.user.id } }),
    retainedAuditCount,
  );
  console.log(
    'PASS actual RBAC/monitoring migrations, protected Admin routes, safe projections, execution and synchronization monitoring, retention, role/status/session revocation, system categories, rates, atomic audit rollback, hierarchy and concurrent SUPER_ADMIN protection',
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
