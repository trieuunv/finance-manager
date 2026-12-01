// Run after `npm run build`. Creates and drops only its own local PostgreSQL database.
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { spawnSync } from 'node:child_process';
const require = createRequire(import.meta.url);
try { process.loadEnvFile('.env'); } catch { /* CI supplies configuration directly. */ }
const { PrismaClient } = require('@prisma/client');
const source = new URL(process.env.SECURITY_TEST_DATABASE_URL ?? process.env.DATABASE_URL ?? '');
assert.ok(['localhost', '127.0.0.1', '::1', '[::1]'].includes(source.hostname), 'Integration tests require a local PostgreSQL server');
const databaseName = `fm_security_test_${randomBytes(8).toString('hex')}`;
const masterUrl = new URL(source); masterUrl.pathname = '/postgres'; masterUrl.search = '';
const testUrl = new URL(source); testUrl.pathname = `/${databaseName}`; testUrl.search = '';
const master = new PrismaClient({ datasourceUrl: masterUrl.toString() });
let database;
let app;
let created = false;
let stage = 'create isolated database';
function prismaCommand(args) {
  const result = spawnSync(process.execPath, ['node_modules/prisma/build/index.js', ...args], {
    env: { ...process.env, DATABASE_URL: testUrl.toString() }, encoding: 'utf8', timeout: 60000,
  });
  assert.equal(result.status, 0, 'Isolated Prisma command failed');
}
try {
  await master.$executeRawUnsafe(`CREATE DATABASE "${databaseName}"`);
  created = true;
  prismaCommand(['db', 'push', '--skip-generate']);
  process.env.DATABASE_URL = testUrl.toString();
  process.env.JWT_SECRET = randomBytes(32).toString('hex');
  process.env.MFA_ENCRYPTION_KEY = randomBytes(32).toString('base64');
  process.env.SMTP_HOST = ''; process.env.MAIL_FROM = '';
  process.env.WEB_ORIGINS = 'http://localhost:5173'; process.env.NODE_ENV = 'test';
  const { NestFactory } = require('@nestjs/core');
  const { ValidationPipe } = require('@nestjs/common');
  const { AppModule } = require('../dist/app.module.js');
  const { JwtService } = require('@nestjs/jwt');
  const { SecurityService } = require('../dist/auth/security.service.js');
  const { tokenHash } = require('../dist/auth/session.service.js');
  const { totp } = require('../dist/auth/totp.js');
  app = await NestFactory.create(AppModule, { logger: false });
  app.setGlobalPrefix('api/v1');
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, transform: true, forbidNonWhitelisted: true }));
  await app.listen(0, '127.0.0.1');
  database = new PrismaClient({ datasourceUrl: testUrl.toString() });
  const base = `${await app.getUrl()}/api/v1/auth`;
  async function call(path, body, accessToken, headers = {}, method) {
    const response = await fetch(`${base}/${path}`, {
      method: method ?? (body === undefined ? 'GET' : 'POST'),
      headers: { 'Content-Type': 'application/json', 'X-Device-Name': 'Integration device', ...(accessToken ? { Authorization: `Bearer ${accessToken}` } : {}), ...headers },
      body: body === undefined ? undefined : JSON.stringify(body), redirect: 'error',
    });
    return { status: response.status, data: await response.json(), cookie: response.headers.get('set-cookie') };
  }
  const email = 'security-fixture@example.invalid';
  const password = 'FixturePassword!123';
  const login = () => call('login', { email, password });
  stage = 'native registration and tracked devices';
  const registration = await call('register', { email, password, fullName: 'Security fixture' });
  assert.equal(registration.status, 201);
  assert.ok(registration.data.accessToken && registration.data.refreshToken);
  assert.ok(!('twoFactorSecret' in registration.data.user));
  const devices = await call('sessions', undefined, registration.data.accessToken);
  assert.equal(devices.status, 200); assert.equal(devices.data.length, 1); assert.equal(devices.data[0].current, true);
  assert.ok(!('refreshTokens' in devices.data[0]));
  const owner = await database.user.findUniqueOrThrow({ where: { email } });
  const storedRefresh = await database.sessionRefreshToken.findFirstOrThrow({ where: { sessionId: registration.data.sessionId } });
  assert.ok(storedRefresh.tokenHash === tokenHash(registration.data.refreshToken));
  console.log('PASS native secure session issuance and device metadata');

  stage = 'refresh rotation, replay and expiry';
  const rotated = await call('refresh', { refreshToken: registration.data.refreshToken });
  assert.equal(rotated.status, 200); assert.ok(rotated.data.refreshToken !== registration.data.refreshToken);
  assert.equal((await call('refresh', { refreshToken: registration.data.refreshToken })).status, 401);
  assert.equal((await call('me', undefined, rotated.data.accessToken)).status, 401);
  assert.equal((await call('refresh', { refreshToken: rotated.data.refreshToken })).status, 401);
  const concurrent = (await login()).data;
  const rotations = await Promise.all([call('refresh', { refreshToken: concurrent.refreshToken }), call('refresh', { refreshToken: concurrent.refreshToken })]);
  assert.deepEqual(rotations.map(r => r.status).sort(), [200, 401]);
  assert.equal((await call('me', undefined, rotations.find(r => r.status === 200).data.accessToken)).status, 401);
  const first = (await login()).data;
  const jwt = app.get(JwtService);
  const expiredAccess = jwt.sign({ sub: owner.id, sid: first.sessionId, version: owner.sessionVersion, purpose: 'access' }, { expiresIn: -1 });
  assert.equal((await call('me', undefined, expiredAccess)).status, 401);
  await database.authSession.update({ where: { id: first.sessionId }, data: { expiresAt: new Date(0) } });
  assert.equal((await call('refresh', { refreshToken: first.refreshToken })).status, 401);
  console.log('PASS expired credentials and refresh reuse revoke the token family');

  stage = 'single-device revocation and ownership';
  const phone = (await login()).data;
  const browser = (await login()).data;
  const other = (await call('register', { email: 'other@example.invalid', password, fullName: 'Other fixture' })).data;
  await call(`sessions/${phone.sessionId}`, undefined, other.accessToken, {}, 'DELETE');
  assert.equal((await call('me', undefined, phone.accessToken)).status, 200);
  await call(`sessions/${phone.sessionId}`, undefined, browser.accessToken, {}, 'DELETE');
  assert.equal((await call('me', undefined, phone.accessToken)).status, 401);
  assert.equal((await call('me', undefined, browser.accessToken)).status, 200);
  console.log('PASS device ownership and immediate access/refresh revocation');

  stage = 'enrollment, encrypted seeds and confirmation';
  assert.equal((await call('2fa/enroll', { currentPassword: 'incorrect' }, browser.accessToken)).status, 401);
  const encryptionKey = process.env.MFA_ENCRYPTION_KEY;
  delete process.env.MFA_ENCRYPTION_KEY;
  assert.equal((await call('2fa/enroll', { currentPassword: password }, browser.accessToken)).status, 503);
  process.env.MFA_ENCRYPTION_KEY = encryptionKey;
  let setup = await call('2fa/enroll', { currentPassword: password }, browser.accessToken);
  assert.equal(setup.status, 200);
  let user = await database.user.findUniqueOrThrow({ where: { id: owner.id } });
  assert.ok(user.pendingTwoFactorSecret !== setup.data.secret); assert.equal(user.twoFactorEnabled, false);
  await database.user.update({ where: { id: owner.id }, data: { pendingTwoFactorExpiresAt: new Date(0) } });
  assert.equal((await call('2fa/confirm', { code: totp(setup.data.secret, Math.floor(Date.now() / 30000)) }, browser.accessToken)).status, 400);
  setup = await call('2fa/enroll', { currentPassword: password }, browser.accessToken);
  const secret = setup.data.secret;
  const step = Math.floor(Date.now() / 30000);
  const unrelatedSession = (await login()).data;
  assert.equal((await call('2fa/confirm', { code: totp(secret, step) }, unrelatedSession.accessToken)).status, 400);
  const enrollment = await call('2fa/confirm', { code: totp(secret, step) }, browser.accessToken);
  assert.equal(enrollment.status, 200); assert.equal(enrollment.data.recoveryCodes.length, 10);
  const codes = enrollment.data.recoveryCodes;
  user = await database.user.findUniqueOrThrow({ where: { id: owner.id } });
  assert.equal(user.twoFactorEnabled, true); assert.ok(user.twoFactorSecret !== secret);
  assert.equal((await call('me', undefined, browser.accessToken)).status, 401);
  const hashedCodes = await database.twoFactorRecoveryCode.findMany({ where: { userId: owner.id } });
  assert.ok(hashedCodes.every(row => !codes.includes(row.codeHash)));
  console.log('PASS identity-checked enrollment, encrypted seeds, one-time recovery display');

  stage = 'two-factor login gate, code replay and recovery';
  const challenge = (await login()).data;
  assert.equal(challenge.requiresTwoFactor, true); assert.ok(!challenge.accessToken && !challenge.refreshToken);
  const appleGate = await app.get(SecurityService).authenticate(owner.id, undefined, 'apple');
  assert.equal(appleGate.requiresTwoFactor, true); assert.ok(!appleGate.accessToken);
  const authenticated = await call('2fa/challenge', { challengeToken: challenge.challengeToken, code: totp(secret, step + 1) });
  assert.equal(authenticated.status, 200);
  assert.equal((await call('2fa/challenge', { challengeToken: challenge.challengeToken, code: codes[0] })).status, 401);
  const replay = (await login()).data;
  assert.equal((await call('2fa/challenge', { challengeToken: replay.challengeToken, code: totp(secret, step + 1) })).status, 401);
  const recovered = await call('2fa/challenge', { challengeToken: replay.challengeToken, code: codes[0] });
  assert.equal(recovered.status, 200);
  delete process.env.MFA_ENCRYPTION_KEY;
  const keyRecoveryChallenge = (await login()).data;
  assert.equal((await call('2fa/challenge', { challengeToken: keyRecoveryChallenge.challengeToken, code: codes[9] })).status, 200);
  process.env.MFA_ENCRYPTION_KEY = encryptionKey;
  const reuse = (await login()).data;
  assert.equal((await call('2fa/challenge', { challengeToken: reuse.challengeToken, code: codes[0] })).status, 401);
  await database.twoFactorChallenge.update({ where: { tokenHash: tokenHash(reuse.challengeToken) }, data: { expiresAt: new Date(0) } });
  assert.equal((await call('2fa/challenge', { challengeToken: reuse.challengeToken, code: codes[1] })).status, 401);
  console.log('PASS password and Apple MFA gates, TOTP/challenge replay, one-use backup codes');

  stage = 'password recovery cannot disable two-factor authentication';
  const resetToken = randomBytes(32).toString('hex');
  await database.passwordReset.create({ data: { email, token: tokenHash(resetToken), expiresAt: new Date(Date.now() + 60000) } });
  const nextPassword = 'ChangedFixture!123';
  assert.equal((await call('reset-password', { token: resetToken, newPassword: nextPassword })).status, 200);
  assert.equal((await database.user.findUniqueOrThrow({ where: { id: owner.id } })).twoFactorEnabled, true);
  const afterReset = (await call('login', { email, password: nextPassword })).data;
  assert.equal(afterReset.requiresTwoFactor, true); assert.ok(!afterReset.accessToken);
  const backupLogin = await call('2fa/challenge', { challengeToken: afterReset.challengeToken, code: codes[1] });
  assert.equal(backupLogin.status, 200);
  assert.equal((await call('2fa/disable', { currentPassword: 'wrong' }, backupLogin.data.accessToken)).status, 401);
  const regenerated = await call('2fa/recovery-codes', { currentPassword: nextPassword }, backupLogin.data.accessToken);
  assert.equal(regenerated.status, 200);
  const newCodes = regenerated.data.recoveryCodes;
  let nextChallenge = (await call('login', { email, password: nextPassword })).data;
  assert.equal((await call('2fa/challenge', { challengeToken: nextChallenge.challengeToken, code: codes[2] })).status, 401);
  console.log('PASS email recovery preserves MFA and regeneration invalidates all old backups');

  stage = 'persistent MFA attempt limits';
  for (let i = 0; i < 5; i++) await call('2fa/challenge', { challengeToken: nextChallenge.challengeToken, code: 'invalid' });
  user = await database.user.findUniqueOrThrow({ where: { id: owner.id } });
  assert.ok(user.mfaLockedUntil > new Date());
  // A fresh challenge cannot reset a per-user lockout.
  nextChallenge = (await call('login', { email, password: nextPassword })).data;
  assert.equal((await call('2fa/challenge', { challengeToken: nextChallenge.challengeToken, code: newCodes[0] })).status, 401);
  await database.user.update({ where: { id: owner.id }, data: { mfaLockedUntil: new Date(0), mfaFailedAttempts: 0 } });
  const unlocked = await call('2fa/challenge', { challengeToken: nextChallenge.challengeToken, code: newCodes[0] });
  assert.equal(unlocked.status, 200);
  console.log('PASS cross-challenge lockouts and recovery after lock expiration');

  stage = 'browser cookies, CSRF/origin and logout';
  const origin = { Origin: 'http://localhost:5173' };
  const webChallenge = (await call('login', { email, password: nextPassword }, undefined, origin)).data;
  const web = await call('2fa/challenge', { challengeToken: webChallenge.challengeToken, code: newCodes[1] }, undefined, origin);
  assert.equal(web.status, 200); assert.ok(!('refreshToken' in web.data));
  assert.ok(web.cookie.includes('HttpOnly') && web.cookie.includes('SameSite=Strict'));
  let cookie = web.cookie.split(';')[0];
  assert.equal((await call('me', undefined, undefined, { Cookie: cookie })).status, 401);
  assert.equal((await call('refresh', {}, undefined, { Origin: 'http://attacker.invalid', Cookie: cookie })).status, 403);
  assert.equal((await call('refresh', {}, undefined, { Cookie: cookie })).status, 403);
  const webRotated = await call('refresh', {}, undefined, { ...origin, Cookie: cookie });
  assert.equal(webRotated.status, 200); assert.ok(!('refreshToken' in webRotated.data));
  cookie = webRotated.cookie.split(';')[0];
  assert.equal((await call('logout', {}, undefined, { ...origin, Cookie: cookie })).status, 200);
  assert.equal((await call('me', undefined, webRotated.data.accessToken)).status, 401);
  console.log('PASS HttpOnly browser sessions, origin checks and server-side logout');

  stage = 'identity-verified MFA disable and all-device revocation';
  assert.equal((await call('2fa/disable', { currentPassword: nextPassword }, unlocked.data.accessToken)).status, 200);
  const finalLogin = (await call('login', { email, password: nextPassword })).data;
  assert.ok(finalLogin.accessToken);
  assert.equal((await call('sessions/revoke-all', {}, finalLogin.accessToken)).status, 200);
  assert.equal((await call('me', undefined, finalLogin.accessToken)).status, 401);
  assert.equal((await call('refresh', { refreshToken: finalLogin.refreshToken })).status, 401);
  console.log('PASS identity-verified disable and account-wide session revocation');

  stage = 'migration compatibility against existing populated accounts';
  await app.close(); app = null;
  await database.$executeRawUnsafe('DROP TABLE "notification_deliveries", "notification_devices", "notification_events", "notification_reminders", "notification_settings" CASCADE');
  await database.$executeRawUnsafe('DROP TYPE "NotificationCategory"');
  await database.$executeRawUnsafe('DROP TABLE "session_refresh_tokens", "auth_sessions", "two_factor_challenges", "two_factor_recovery_codes" CASCADE');
  await database.$executeRawUnsafe('ALTER TABLE "users" DROP COLUMN "twoFactorEnabled", DROP COLUMN "twoFactorSecret", DROP COLUMN "pendingTwoFactorSecret", DROP COLUMN "pendingTwoFactorSessionId", DROP COLUMN "pendingTwoFactorExpiresAt", DROP COLUMN "lastTotpStep", DROP COLUMN "mfaFailedAttempts", DROP COLUMN "mfaLockedUntil"');
  const migration = await readFile('prisma/migrations/20261201010000_security_sessions_mfa/migration.sql', 'utf8');
  for (const statement of migration.split(';').map(v => v.trim()).filter(Boolean)) await database.$executeRawUnsafe(statement);
  const notificationsMigration = await readFile('prisma/migrations/20261202000000_notifications/migration.sql', 'utf8');
  for (const statement of notificationsMigration.split(';').map(v => v.trim()).filter(Boolean)) await database.$executeRawUnsafe(statement);
  assert.equal((await database.user.findUniqueOrThrow({ where: { id: owner.id } })).twoFactorEnabled, false);
  prismaCommand(['migrate', 'diff', '--from-schema-datasource', 'prisma/schema.prisma', '--to-schema-datamodel', 'prisma/schema.prisma', '--exit-code']);
  console.log('PASS security migration preserves existing accounts and matches the Prisma schema');
} catch (error) {
  // Do not print request bodies, credentials, secrets or assertion values.
  console.error(`FAIL security integration at: ${stage} (${error?.name ?? 'Error'})`);
  process.exitCode = 1;
} finally {
  if (app) await app.close();
  if (database) await database.$disconnect();
  if (created && /^fm_security_test_[a-f0-9]{16}$/.test(databaseName)) await master.$executeRawUnsafe(`DROP DATABASE "${databaseName}" WITH (FORCE)`);
  await master.$disconnect();
}
