# Cheetah Driver & Picker App — Buyer Setup

> **You must build the app against your own Cheetah server.** The app ships
> with a placeholder server address (`https://your-domain.example`) that does
> not resolve. That is deliberate: an unconfigured build must never send
> driver credentials, GPS locations, or proof-of-delivery evidence to the
> vendor's demo server. Login will simply fail until you set your server.

## 1. Set your server address (required)

Pass your Cheetah installation's base URL at build/run time with
`--dart-define=BASE_URL=...`. Use the public HTTPS address of your own
installation — the same domain where your admin panel lives, with no path
suffix:

```bash
# Run on a connected device/emulator against your server
flutter run --dart-define=BASE_URL=https://courier.your-company.com

# Android release builds
flutter build apk --release --dart-define=BASE_URL=https://courier.your-company.com
flutter build appbundle --release --dart-define=BASE_URL=https://courier.your-company.com

# iOS release build (on macOS)
flutter build ipa --release --dart-define=BASE_URL=https://courier.your-company.com
```

Notes:

- The app appends `api/v1/driver/` and `api/v1/picker/` to this address
  itself — do **not** add `/api/...` to `BASE_URL`.
- A trailing slash is optional; it is normalized automatically.
- Use HTTPS. Driver tokens, GPS and POD photos travel over this connection.
- If Cheetah is installed in a sub-folder (e.g.
  `https://your-company.com/courier`), include that folder in `BASE_URL`.
- The server address is compiled into the build. To point an installed app
  at a different server, rebuild and redistribute it — there is no in-app
  server switcher.
- CI builds (GitHub Actions etc.) must pass the same `--dart-define`, or the
  produced APK/IPA will contain the placeholder and cannot log in.

## 2. Server-side prerequisites

- Your Cheetah web installation is reachable over HTTPS from drivers' phones.
- Driver/picker user accounts exist in your Cheetah admin (role `driver` or
  `picker`) and drivers are assigned parcels; the app logs in with those
  accounts.
- For push notifications, configure your own Firebase project — see
  `FIREBASE_SETUP.md`. Do not reuse anyone else's `google-services.json` /
  `GoogleService-Info.plist`.

## 3. Cash on delivery (COD)

When a rider marks a COD parcel delivered, the POD sheet shows a
**Cash Collected** field pre-filled with the expected cash (the parcel's COD
amount). The rider changes it only if the receiver actually paid a different
amount (partial payment, refusal with partial cash, etc.). The amount is sent
to the server as `cash_collected` — including when the delivery is captured
offline and synced later — so branch COD settlement can flag any variance
instead of assuming the full amount was collected.

## 4. Troubleshooting

| Symptom | Likely cause |
|---|---|
| Login always fails / network error on every screen | App was built without `--dart-define=BASE_URL`, so it still points at the `your-domain.example` placeholder. Rebuild with your server address. |
| Login works in browser but not in app | `BASE_URL` has a path suffix or `http://` instead of `https://`, or the server blocks the API routes. `BASE_URL` must be the site root (plus install sub-folder, if any). |
| App works for drivers but not pickers (or vice versa) | Account role on the server is not `driver`/`picker`, or parcels/tasks are not assigned to that user. |

## White-label branding

App/company names shown in the UI can be set at build time, no source
edit needed:

```bash
flutter build apk --release \
  --dart-define=BASE_URL=https://courier.your-company.com \
  --dart-define=APP_NAME="Acme Driver" \
  --dart-define=COMPANY_NAME="Acme Courier"
```

Still yours to change for a store release: launcher label/icons
(`android/app/src/main/AndroidManifest.xml`, iOS `Info.plist`),
application/bundle ID, and logo assets in `assets/images/`.

## Location sharing behaviour

The app shares the rider's live location **only while a parcel is Out
for Delivery** (after a one-time in-app disclosure the rider accepts),
including in the background via an Android foreground-service
notification / iOS background location. Sharing stops automatically
after the last delivery, and warehouse pickers are never tracked. The
customer live-map on the server must also be enabled in Admin settings
for customers to see the position.

## Release signing

Create `android/key.properties` with your own keystore before building
for Google Play. Without it, release builds are debug-signed (a loud
warning is printed) and Play will reject them. Pass
`-PrequireReleaseSigning=true` in store build pipelines to fail the
build instead of silently debug-signing. `key.properties` and keystore
files are git-ignored — never commit them.
