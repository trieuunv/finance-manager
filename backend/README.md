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
existing address and ordinary profile edits preserve sessions. Existing unversioned
JWTs count as version zero. The migration invalidates legacy recovery codes that
the old development API exposed. `AdminGuard` requires both a verified email and
membership in `ADMIN_EMAILS`.

The language field persists a preference; it does not translate the current UI.
Avatar management accepts a hosted HTTPS image URL. End-to-end Apple sign-in
requires an Apple Developer account and a provisioned iOS device/build; SMTP must
be configured before delivery can be tested with real inboxes.
