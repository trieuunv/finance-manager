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

Run `flutter pub get`, `flutter analyze`, and `flutter test`. Windows development
with plugins requires Developer Mode/symlink support. iOS compilation and Apple
account authorization require macOS/Xcode and Apple provisioning.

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
