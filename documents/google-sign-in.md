# Google Sign-In setup

Google Sign-In creates a normal Finance Manager session. The backend verifies
the Google ID token and uses Google's stable subject as the account identifier.
Email matching alone never links a Google identity to an existing password or
Apple account. Users link Google from Profile after confirming their password.

## OAuth configuration

Create an OAuth 2.0 **Web application** client in Google Cloud and set its client
ID as `GOOGLE_CLIENT_ID` in `backend/.env`. The same public client ID is passed
to Flutter as a Dart define; it is not a client secret. Enable the Google Sign-In
API / OAuth consent screen and add local or deployed origins to the web client's
authorized JavaScript origins.

For Android, also create an Android OAuth client for the app's application ID
and signing certificate SHA-1 (debug and release certificates as needed). The
Web client ID remains the server audience used to verify tokens.

For iOS, create an iOS OAuth client for the bundle ID and pass it as
`GOOGLE_IOS_CLIENT_ID`. Add its reversed client ID as a URL scheme in
`frontend_app/ios/Runner/Info.plist` so Google can return to the app. The
Runner plist uses the `GOOGLE_IOS_REVERSED_CLIENT_ID` Xcode build setting for
that scheme; set it to the reversed iOS client ID in the Runner configuration.

## Run locally

Apply the account migration and configure the backend:

```powershell
cd backend
npx prisma migrate deploy
npm run start:dev
```

For Chrome, authorize `http://localhost:7357` in the Google Web client and
include it in the backend `WEB_ORIGINS` setting. Run Flutter with:

```powershell
cd frontend_app
flutter run -d chrome --web-hostname localhost --web-port 7357 --dart-define=GOOGLE_CLIENT_ID=YOUR_WEB_CLIENT_ID
```

On Android, pass `--dart-define=GOOGLE_CLIENT_ID=YOUR_WEB_CLIENT_ID`. On iOS,
also pass `--dart-define=GOOGLE_IOS_CLIENT_ID=YOUR_IOS_CLIENT_ID` and configure
the reversed client ID URL scheme in the Runner target. Configure the same web
client ID in the backend environment; never accept a user ID or profile fields
from the client as proof of identity.
