# frontend_app

Account settings are available from the profile icon on the Home screen. Users
can edit their name, HTTPS avatar URL and preferences; verify email or confirm a
new address; change their password; and manage Apple linkage. Sensitive changes
sign the user out because the backend revokes existing sessions.

Sign in with Apple is shown on native iOS. Enable **Sign in with Apple** for your
App ID in the Apple Developer portal and Xcode Signing & Capabilities, select
your team/provisioning profile, and set the Bundle ID to match backend
`APPLE_CLIENT_ID`. `Runner/Runner.entitlements` is wired into all Runner build
configurations. The native flow requests a server nonce before opening Apple's
authorization sheet. Web/Android Apple redirects are outside this iOS integration.

Use Flutter **3.47.1** (the version pinned in CI). Run `flutter pub get`,
`flutter analyze`, and `flutter test`. Upgrade the SDK in a separate change that
also addresses its API migrations and verifies the complete test suite. Windows
development with plugins requires Developer Mode/symlink support. iOS compilation and Apple
account authorization require macOS/Xcode and Apple provisioning.

Security settings are available from the shield icon on Home. Users can enroll
an authenticator with a manual setup key, save the ten one-use recovery codes,
replace codes or disable MFA after identity checks, view active device sessions,
and revoke one or all devices. Apple-only accounts should sign in again within
five minutes before changing factor settings. Password recovery by email preserves
MFA; recovery codes still require a successful password or Apple sign-in first.

Access/refresh credentials are stored together in `flutter_secure_storage` on
native platforms. iOS uses a device-bound, unlocked Keychain entry; Android backup
is disabled, and Apple Keychain entitlements are included. On web, access tokens
are held only in memory; refresh uses a backend HttpOnly cookie with a credentialed
HTTP client. SharedPreferences contains no tokens. Existing plaintext `auth_token`
values are discarded and require signing in again. Secure-store failures never
fall back to plaintext storage. Device-level keychain/keystore behavior still needs
normal signing and installation testing on the target devices.

Release builds require an HTTPS `API_BASE_URL`, for example:

```sh
flutter build web --dart-define=API_BASE_URL=https://api.example.com/api/v1
flutter run -d chrome --web-port 5173
```

Set the backend `WEB_ORIGINS` to the exact web origin (the local example uses
`http://localhost:5173`). Production web/API origins must be on the same site for
the Strict refresh cookie. Access tokens last fifteen minutes; the shared API
client rotates refresh credentials automatically and returns to sign-in when a
session is revoked. Temporary connectivity failures preserve credentials for retry.
Logout always removes the local pair and reports if server revocation could not
be completed offline.

The eye icon on Home and the security setting share one persisted device preference
for hiding monetary amounts. It covers Dashboard, Wallets, Transactions, Budgets,
Reports, wallet selectors and entry/transfer inputs. Percentages, dates and category
names remain visible. This is a display preference; API authorization remains
enforced by the server.

Security/storage/refresh-race and monetary-visibility widget tests are included
in `flutter test`. Browser storage has a separate test:
`flutter test --platform chrome test/web_storage_test.dart`.

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
