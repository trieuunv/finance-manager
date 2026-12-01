<p align="center">
  <a href="http://nestjs.com/" target="blank"><img src="https://nestjs.com/img/logo-small.svg" width="120" alt="Nest Logo" /></a>
</p>

[circleci-image]: https://img.shields.io/circleci/build/github/nestjs/nest/master?token=abc123def456
[circleci-url]: https://circleci.com/gh/nestjs/nest

  <p align="center">A progressive <a href="http://nodejs.org" target="_blank">Node.js</a> framework for building efficient and scalable server-side applications.</p>
    <p align="center">
<a href="https://www.npmjs.com/~nestjscore" target="_blank"><img src="https://img.shields.io/npm/v/@nestjs/core.svg" alt="NPM Version" /></a>
<a href="https://www.npmjs.com/~nestjscore" target="_blank"><img src="https://img.shields.io/npm/l/@nestjs/core.svg" alt="Package License" /></a>
<a href="https://www.npmjs.com/~nestjscore" target="_blank"><img src="https://img.shields.io/npm/dm/@nestjs/common.svg" alt="NPM Downloads" /></a>
<a href="https://circleci.com/gh/nestjs/nest" target="_blank"><img src="https://img.shields.io/circleci/build/github/nestjs/nest/master" alt="CircleCI" /></a>
<a href="https://discord.gg/G7Qnnhy" target="_blank"><img src="https://img.shields.io/badge/discord-online-brightgreen.svg" alt="Discord"/></a>
<a href="https://opencollective.com/nest#backer" target="_blank"><img src="https://opencollective.com/nest/backers/badge.svg" alt="Backers on Open Collective" /></a>
<a href="https://opencollective.com/nest#sponsor" target="_blank"><img src="https://opencollective.com/nest/sponsors/badge.svg" alt="Sponsors on Open Collective" /></a>
  <a href="https://paypal.me/kamilmysliwiec" target="_blank"><img src="https://img.shields.io/badge/Donate-PayPal-ff3f59.svg" alt="Donate us"/></a>
    <a href="https://opencollective.com/nest#sponsor"  target="_blank"><img src="https://img.shields.io/badge/Support%20us-Open%20Collective-41B883.svg" alt="Support us"></a>
  <a href="https://twitter.com/nestframework" target="_blank"><img src="https://img.shields.io/twitter/follow/nestframework.svg?style=social&label=Follow" alt="Follow us on Twitter"></a>
</p>
  <!--[![Backers on Open Collective](https://opencollective.com/nest/backers/badge.svg)](https://opencollective.com/nest#backer)
  [![Sponsors on Open Collective](https://opencollective.com/nest/sponsors/badge.svg)](https://opencollective.com/nest#sponsor)-->

## Description

[Nest](https://github.com/nestjs/nest) framework TypeScript starter repository.

## Project setup

```bash
$ npm install
```

## Compile and run the project

```bash
# development
$ npm run start

# watch mode
$ npm run start:dev

# production mode
$ npm run start:prod
```

## Run tests

```bash
# unit tests
$ npm run test

# e2e tests
$ npm run test:e2e

# test coverage
$ npm run test:cov
```

## Deployment

When you're ready to deploy your NestJS application to production, there are some key steps you can take to ensure it runs as efficiently as possible. Check out the [deployment documentation](https://docs.nestjs.com/deployment) for more information.

If you are looking for a cloud-based platform to deploy your NestJS application, check out [Mau](https://mau.nestjs.com), our official platform for deploying NestJS applications on AWS. Mau makes deployment straightforward and fast, requiring just a few simple steps:

```bash
$ npm install -g @nestjs/mau
$ mau deploy
```

With Mau, you can deploy your application in just a few clicks, allowing you to focus on building features rather than managing infrastructure.

## Resources

Check out a few resources that may come in handy when working with NestJS:

- Visit the [NestJS Documentation](https://docs.nestjs.com) to learn more about the framework.
- For questions and support, please visit our [Discord channel](https://discord.gg/G7Qnnhy).
- To dive deeper and get more hands-on experience, check out our official video [courses](https://courses.nestjs.com/).
- Deploy your application to AWS with the help of [NestJS Mau](https://mau.nestjs.com) in just a few clicks.
- Visualize your application graph and interact with the NestJS application in real-time using [NestJS Devtools](https://devtools.nestjs.com).
- Need help with your project (part-time to full-time)? Check out our official [enterprise support](https://enterprise.nestjs.com).
- To stay in the loop and get updates, follow us on [X](https://x.com/nestframework) and [LinkedIn](https://linkedin.com/company/nestjs).
- Looking for a job, or have a job to offer? Check out our official [Jobs board](https://jobs.nestjs.com).

## Support

Nest is an MIT-licensed open source project. It can grow thanks to the sponsors and support by the amazing backers. If you'd like to join them, please [read more here](https://docs.nestjs.com/support).

## Stay in touch

- Author - [Kamil Myśliwiec](https://twitter.com/kammysliwiec)
- Website - [https://nestjs.com](https://nestjs.com/)
- Twitter - [@nestframework](https://twitter.com/nestframework)

## License

Nest is [MIT licensed](https://github.com/nestjs/nest/blob/master/LICENSE).

## Account enhancements

The backend uses matching Prisma CLI/client 6.19 versions for the existing
`prisma-client-js` schema and engine-backed `PrismaService`.

```sh
npm ci
npx prisma generate
npx prisma migrate deploy
npm run build
npm test -- --runInBand
```

Configure `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `MAIL_FROM`, and optional
`SMTP_USER`/`SMTP_PASSWORD` using `.env.example`. A local SMTP capture server on
port 1025 can receive development mail. Verification and recovery codes are sent
only by email; the database stores SHA-256 digests. Both codes expire after 15
minutes and are consumed atomically. Resends have a 60-second cooldown. Recovery
returns the same response for unknown addresses, cooldowns and delivery failures.
Registration attempts delivery and returns `emailVerificationSent`; delivery
failure does not discard the new account. Authenticated users can retry from Profile.

All routes below have the `/api/v1/auth` prefix. Profile, verification and provider
management routes require a bearer token; Apple challenge/login and recovery do not.

| Method | Route | Body / behavior |
| --- | --- | --- |
| GET | `/me` | Public profile and wallets |
| PATCH | `/me` | Optional `fullName`, HTTPS `avatarUrl` (`null` clears), `baseCurrency` (VND/USD), `language` (vi/en preference) |
| POST | `/email-verification` | Send verification for the current email |
| POST | `/change-email` | `{email}`; leaves the current email intact until verification |
| POST | `/verify-email` | `{token}`; code must belong to the authenticated user |
| POST | `/change-password` | `{currentPassword,newPassword}` |
| POST | `/forgot-password` | `{email}`; sends a recovery code |
| POST | `/reset-password` | `{token,newPassword}` |
| POST | `/apple/challenge` | Returns a random single-use `nonce`, valid for 5 minutes |
| POST | `/apple` | `{identityToken,nonce,fullName?}` from native iOS Sign in with Apple |
| GET | `/sign-in-methods` | `{password: boolean, apple: boolean}` |
| POST | `/apple/link` | Apple login body plus `currentPassword`; explicit linking to the current account |
| POST | `/apple/unlink` | `{currentPassword}`; requires a usable password |

Set `APPLE_CLIENT_ID` to the shipping iOS Bundle ID. Apple tokens are checked
against Apple's public keys for RS256 signature, issuer, audience, expiry and
the server-issued nonce. Returning users are found by Apple subject, never by a
client-provided email. A matching email on a different account produces a conflict;
sign in with the original method and explicitly link Apple instead. A subject can
belong to only one account. An Apple-only account can establish a password through
recovery mail before unlinking Apple. Google integration remains in child issue #36.

Password changes/resets, verified email changes, and Apple link/unlink increment
`sessionVersion`, invalidating all existing JWTs on their next authenticated request,
including the current session. Clients must sign in again. Verification of the
existing address and ordinary profile edits preserve sessions. The security upgrade
requires a tracked session; older untracked JWTs must sign in again. The account migration invalidates legacy recovery codes that
the old development API exposed. `AdminGuard` requires both a verified email and
membership in `ADMIN_EMAILS`.

The language field persists a preference; it does not translate the current UI.
Avatar management accepts a hosted HTTPS image URL. End-to-end Apple sign-in
requires an Apple Developer account and a provisioned iOS device/build; SMTP must
be configured before delivery can be tested with real inboxes.

## Security, sessions, and two-factor authentication (#37)

Use Node.js 24 for the backend and integration runner. Configure a persistent
`MFA_ENCRYPTION_KEY` (32 random bytes encoded as base64) separately from `JWT_SECRET`.
The example environment file includes a generation command; do not commit the
result. Keep this key available across deployments and migrate encrypted seeds
before rotating it. Enrollment fails closed when the key is absent. Recovery
codes remain independent of the seed encryption key.

Access JWTs expire after **15 minutes** and contain a session ID and account
version. Refresh credentials are opaque random values stored only as SHA-256
digests on the server. Each refresh atomically consumes the previous credential
and rotates to a new one. Reusing a consumed credential revokes the entire device
session, including its current access token. Sessions expire **30 days after
sign-in**; refreshing does not extend that deadline. Every authenticated request
checks ownership, revocation, expiry, account version and completed MFA. Device
activity timestamps update at most once per minute. Expired/revoked records and
digests remain in the database for audit/replay detection; session lists expose
only active public device metadata, not credentials or MFA secrets.

The Flutter client serializes refresh requests and retries an authenticated
request at most once. A logout or account switch invalidates pending refresh
results, and an old request is never retried under a different account. Offline
logout clears local credentials and reports that server revocation needs a
connection. Users can revoke the device from another signed-in device.

Native applications receive access/refresh credentials for OS secure storage.
Browser responses omit the refresh credential and set `fm_refresh` as an HttpOnly,
SameSite=Strict cookie scoped to `/api/v1/auth`; production sets Secure. The browser
keeps access JWTs only in memory. Set `NODE_ENV=production`, serve HTTPS, and set
`WEB_ORIGINS` to exact trusted origins. Browser cookie refresh/logout require an
allowlisted Origin; API operations always require bearer authorization and do not
authenticate through cookies. Host the API and web client on the same site for
SameSite=Strict cookies. Concurrent refreshes from separate browser tabs can be
treated as credential reuse and require signing in again. Server/proxy logs must
exclude authorization headers, cookies, credentials, authenticator seeds and codes;
the application does not log these values. Authentication responses use no-store.

| Method | Route under `/api/v1/auth` | Behavior |
| --- | --- | --- |
| POST | `/refresh` | Native `{refreshToken}` or trusted browser cookie; rotate credentials |
| POST | `/logout` | Revoke the cookie/native refresh session and clear the browser cookie |
| GET | `/sessions` | List active sessions and identify the current session |
| DELETE | `/sessions/:sessionId` | Revoke one owned session immediately |
| POST | `/sessions/revoke-all` | Revoke every session and sign in again |
| GET | `/2fa` | Enabled status and number of unused recovery codes |
| POST | `/2fa/enroll` | `{currentPassword?}`; return a manual setup key and otpauth URI |
| POST | `/2fa/confirm` | `{code}`; confirm setup and return ten recovery codes once |
| POST | `/2fa/challenge` | `{challengeToken,code}` after primary sign-in; complete MFA |
| POST | `/2fa/recovery-codes` | `{currentPassword?,code?}`; replace all recovery codes |
| POST | `/2fa/disable` | `{currentPassword?,code?}`; disable MFA after identity checks |

Session/device and enrollment/settings routes require bearer authorization.
Enrollment requires the current password, or an Apple-only sign-in within five
minutes. Pending setup expires after ten minutes and is bound to the initiating
session. TOTP uses RFC 6238 SHA1, six digits, thirty-second steps and a one-step
clock tolerance; successful steps cannot be reused. Seeds are encrypted using
AES-256-GCM with the user ID as authenticated context. Confirmation enables MFA
and invalidates existing sessions. Recovery codes contain 128 random bits each,
are stored only as hashes, and are consumed atomically.

When MFA is enabled, password **and Apple** sign-in return only a five-minute
challenge until a TOTP or unused recovery code is verified. Five failed factor
checks lock verification for fifteen minutes across all challenges. Disabling MFA
or replacing recovery codes requires the primary identity proof plus a valid
factor, or a full MFA sign-in within the previous five minutes. These changes
invalidate all sessions. A recent recovery-code sign-in can therefore recover
access even after consuming the last backup code. Email password recovery never
disables MFA and never grants a session; it still requires MFA on the next sign-in.
There is no email-only reset or automated bypass if both the authenticator and all
recovery codes have been lost.

Run `npm test -- --runInBand`, `npm run build`, then
`npm run test:security:integration`. The integration runner requires a local
PostgreSQL role able to create databases (`SECURITY_TEST_DATABASE_URL` overrides
`DATABASE_URL`). It creates a random database with a fixed test prefix, exercises
actual HTTP authorization, rotation/reuse, MFA/recovery/lockouts, origin/cookie
rules and the migration against populated accounts, then drops only that test
database. CI runs it against a disposable PostgreSQL service.

The older migration history contains SQLite and duplicate initialization scripts.
A fresh PostgreSQL deployment needs a consistent baseline before replaying that
history; do not execute the historical SQLite initialization against PostgreSQL.
The new security migration is independently tested against the existing account
schema and matches the current Prisma schema. Deploying migrations to an existing
application database remains a separate operational step.
