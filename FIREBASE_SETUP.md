# Optional assignment notifications

First connect the app to your installation over HTTPS as described in SETUP.md. Log in with a test driver and confirm an assigned parcel appears after a manual refresh. You can use this workflow without Firebase. Test with fictional shipments in an isolated environment.

## Server configuration

1. Use a Firebase project that you control. The server uses FCM HTTP v1. Enable the messaging API for that project.
2. In the admin Integrations Hub, open Firebase & Push. Enable Firebase, enter the project ID and configure the service account JSON for a principal permitted to send messages. Save and check the displayed configuration status.
3. Keep the service account on the server. Limit access to the panel, database and backups. Do not include server credentials in app sources, mobile configuration files, support messages or release archives.

## Android build

Register the application ID used by your Android build with the same project. Place your project’s Android client configuration at `android/app/google-services.json` before building. The Gradle script checks for the file when configuring the project. Rebuild using the server address and signing steps in SETUP.md. Check notification permissions, channel settings and background restrictions on each target device.

## iOS build

The source includes camera and photo library usage descriptions. The buyer must configure and sign the push-enabled target.

1. Register the Runner bundle identifier with your Apple team and Firebase project. Add your own `GoogleService-Info.plist` to the Runner target in Xcode and confirm it is included in the app bundle.
2. In Signing & Capabilities enable Push Notifications. Check the resulting APS environment entitlement against the provisioning profile for each build configuration. Verify the Remote notifications background mode if you use background delivery.
3. Configure APNs authentication for that iOS app in Firebase. Keep the private signing material out of this repository. Install a signed build on a physical device.

## Verify delivery and fallback

- Sign in and allow notifications. After permission is granted the app checks APNs readiness on iOS before requesting an FCM registration. If APNs is unavailable, check the bundle identifier, provisioning and network, then sign in again. Permission denial leaves manual refresh available.
- In the Integrations Hub send a test notification to the test driver. Check the actual phone. A provider acceptance response alone cannot confirm receipt. Repeat with the app open, backgrounded and the phone locked.
- Assign a test parcel and compare the phone’s refreshed manifest with the web panel. Try offline recovery, revoked permission, battery saver and a second test account after logout. Confirm the previous account’s alerts stop. Record device model, OS version, build and results without recording tokens or customer details.
- Delivery timing depends on device settings, connectivity and the provider. Dispatchers should confirm time-sensitive assignments directly with the driver.
