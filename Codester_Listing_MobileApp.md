# 📦 Codester Product Submission Guide — Cheetah Driver & Warehouse Picker App (Flutter)

> **Seller-only file** (export-ignore — never ships in the buyer package).
> Copy verified against app v1.2.0 code + Cheetah Enterprise/Lite system on 2026-12-23.
> This app is a **companion** to the Cheetah Courier Management System. It does
> **not** include a standalone backend — the driver/picker REST API is built
> into the Cheetah system (Enterprise or Lite), which is sold separately.
> Never claim otherwise in the listing.

---

## 1️⃣ ITEM & DESCRIPTION

### Title
*(Copy & paste into the **Title** input box)*

```text
Cheetah Driver & Warehouse Picker App - Flutter Companion for Cheetah Courier System (Android & iOS)
```

### Short description
*(Copy & paste into the **Short description** input box — 152 characters, within the 150-160 limit)*

```text
Flutter driver & picker companion for Cheetah Courier (Enterprise & Lite): ePOD photo/signature/OTP, COD ledger, live GPS in delivery, Postman included.
```

### Description
*(Copy & paste this HTML into the **Description** box)*

```html
<h3>🛵 Cheetah Driver & Warehouse Picker App — Flutter Companion for the Cheetah Courier System</h3>

<p>The <strong>Cheetah Driver & Warehouse Picker Mobile App</strong> is a cross-platform <strong>Flutter</strong> application for <strong>courier delivery drivers / riders</strong> and <strong>warehouse pickers</strong>. It is the official mobile companion for the <strong>Cheetah Courier Management System</strong> (Enterprise and Lite editions, sold separately): the app connects to <strong>your own Cheetah server</strong> through its built-in driver/picker REST API.</p>

<p><strong>White-label ready:</strong> point the app at your server at build time with one flag (<code>--dart-define=BASE_URL=https://your-domain</code>), set your own app/company name (<code>APP_NAME</code> / <code>COMPANY_NAME</code>), and add <strong>your own Firebase project</strong> for push notifications. An official <strong>Postman collection</strong> for the driver API is included so you can test every endpoint against your server.</p>

<hr>

<h3>🌟 Two Roles in One App</h3>

<h4>1. 🛵 Delivery Driver / Courier Rider</h4>
<ul>
  <li><strong>Assigned Deliveries in Route Order:</strong> Today's parcels listed in planned Smart Route stop order (stop number and distance from the previous stop), filtered by status, with pickup, delivery and return actions that follow the server workflow.</li>
  <li><strong>Barcode & QR Scanning:</strong> Scan parcel tracking labels (including branded <code>CHT-</code> tracking numbers) with the device camera.</li>
  <li><strong>Navigation & Contact:</strong> One-tap directions in Google Maps, plus 1-tap phone calls and WhatsApp chat to senders and receivers.</li>
  <li><strong>Electronic Proof of Delivery (ePOD):</strong>
    <ul>
      <li>Touchscreen digital signature pad.</li>
      <li>Drop-off photo capture (camera or gallery); the server watermarks the photo with tracking number and timestamp.</li>
      <li>Customer delivery OTP verification.</li>
      <li>Receiver name and delivery remarks.</li>
    </ul>
  </li>
  <li><strong>COD Wallet & Ledger:</strong> Collected cash-on-delivery amounts, pending branch deposits, settled COD history and commission history, with server-side protection against double-counting.</li>
  <li><strong>Live GPS During Delivery:</strong> While a parcel is Out for Delivery, the app shares the rider's live location with dispatch and the customer live-map (Android foreground-service notification keeps it running in the background) and stops automatically after the last delivery. Pickers are never tracked.</li>
  <li><strong>Offline-First Proof of Delivery:</strong> No signal? POD records are stored in an AES-256 encrypted on-device queue and sync automatically when connectivity returns.</li>
  <li><strong>Push Notifications (FCM):</strong> New assignments, route-ready, COD settled and commission-paid alerts via your own Firebase project. The app also refreshes assignments automatically, so work appears even without push.</li>
</ul>

<h4>2. 🏭 Warehouse Picker (Cheetah Enterprise)</h4>
<p><em>Picker/WMS features require the Cheetah Enterprise edition. The driver features above work with both Enterprise and Lite.</em></p>
<ul>
  <li><strong>Pick Task Queue:</strong> Warehouse pick tasks assigned from the Cheetah WMS.</li>
  <li><strong>Item Guidance:</strong> Every line item with SKU, barcode, quantity and Zone/Aisle/Shelf/Bin location label.</li>
  <li><strong>Camera Barcode & QR Scanner:</strong> Fast SKU scanning with flashlight toggle.</li>
  <li><strong>Item-Level Picking:</strong> Confirm every line item on its own with its picked quantity — scan the product barcode, SKU or shelf/bin code to verify you are at the right item (a wrong scan is rejected), or confirm manually. Picking less than required asks for a short-pick reason (item missing, damaged, wrong location, not enough stock), task progress (e.g. 3/7 items) is always visible, and a task can only be completed once every item is picked or short-picked.</li>
  <li><strong>Offline Picks:</strong> Picks confirmed without internet are kept in the same AES-256 encrypted on-device queue, shown as sync-pending, and sync automatically when connectivity returns.</li>
  <li><strong>Pick Progress:</strong> Mark tasks In Progress / Completed; completed picks update the sales order in Cheetah WMS.</li>
</ul>

<hr>

<h3>🛡️ Reliability & Security</h3>
<ul>
  <li><strong>Secure Token Storage:</strong> Login token kept in Android Keystore / iOS Keychain backed storage; tokens are hashed server-side.</li>
  <li><strong>AES-256 Encrypted Offline Queue:</strong> Queued POD/status updates encrypted on-device (Hive) with automatic retry.</li>
  <li><strong>Driver Isolation:</strong> A rider only ever sees their own assigned parcels; logging out clears the previous rider's data from the device.</li>
  <li><strong>12-Language UI with RTL:</strong> English, Urdu, Arabic (RTL), Spanish, French, German, Portuguese, Russian, Turkish, Indonesian, Swahili and Chinese.</li>
  <li><strong>Dark & Light Themes:</strong> System auto-detection with manual toggle.</li>
  <li><strong>Cloud Builds Included:</strong> Pre-configured GitHub Actions workflows build the Android APK/AAB and an iOS simulator build in the cloud — handy if you don't own a Mac. (App Store release still needs your Apple Developer account and signing.)</li>
</ul>

<hr>

<h3>📊 Live Demo</h3>
<p>See the Cheetah system this app connects to: <a href="https://cheetah.creatsify.tech" target="_blank"><strong>https://cheetah.creatsify.tech</strong></a></p>
<p>An Android demo APK is available from the demo link on this listing. Demo login details are provided to the review team; buyers connect the app to their own Cheetah server.</p>

<hr>

<h3>📦 What You Will Receive</h3>
<ul>
  <li>Full Flutter source code (Android & iOS) for the driver + picker app.</li>
  <li><strong>Official Postman Collection</strong> for the driver/picker API (test against your own Cheetah server).</li>
  <li>Android project (APK & Google Play AAB ready) and iOS Xcode workspace (iOS 15+).</li>
  <li>Buyer documentation (<code>Documentation.html</code>), setup guide and Firebase push setup guide (<code>FIREBASE_SETUP.md</code>).</li>
  <li>GitHub Actions cloud-build workflows for Android (APK/AAB) and iOS simulator builds.</li>
</ul>
<p><strong>Please note:</strong> this is the mobile companion app. It requires the Cheetah Courier Management System (Enterprise or Lite, sold separately) running on your server — the API it connects to is built into that system. Warehouse picker/WMS features require the Enterprise edition.</p>

<hr>

<h3>⚙️ Technical Requirements</h3>
<ul>
  <li><strong>Cheetah Courier Management System</strong> (Enterprise or Lite) installed on your server with HTTPS — sold separately.</li>
  <li><strong>Flutter SDK</strong> (current stable, Dart 3.x) with Android Studio or VS Code; JDK 17.</li>
  <li><strong>Your own Firebase project</strong> (free tier is fine) if you want push notifications.</li>
  <li><strong>iOS builds:</strong> macOS with Xcode and CocoaPods, plus your Apple Developer account for App Store release.</li>
</ul>
```

### Features
*(Copy & paste into the **Features** box)*

```text
• Flutter source code for Android & iOS — driver and warehouse picker roles in one app
• Official companion app for the Cheetah Courier Management System (Enterprise & Lite, sold separately)
• White-label: your server (BASE_URL), your app/company name, your own Firebase project
• Assigned deliveries in Smart Route stop order with stop number and leg distance
• Electronic proof of delivery: photo, touchscreen signature, customer OTP, receiver name & remarks
• Server watermarking of proof-of-delivery photos (tracking number + timestamp)
• COD wallet: collected cash, pending deposits, settled COD history, commission history
• Live GPS location sharing during Out for Delivery for dispatch + customer live-map, auto-stops after delivery
• AES-256 encrypted offline queue with automatic sync when connectivity returns
• Firebase Cloud Messaging push alerts (new assignment, route ready, COD settled, commission paid)
• Automatic assignment refresh even without push notifications
• Camera barcode & QR scanner for parcel labels and warehouse SKUs
• Warehouse pick tasks with SKU/barcode/quantity and Zone/Aisle/Shelf/Bin labels (Enterprise edition)
• Item-level picking: per-item quantity confirmation, scan-to-verify (product/SKU/shelf/bin), short-pick reasons, task progress, offline pick queue with auto-sync
• One-tap Google Maps directions, phone calls and WhatsApp chat
• Official Postman collection for the driver/picker API included
• Secure token storage (Android Keystore / iOS Keychain), driver data isolation, clean logout
• 23 language variants UI including Urdu and Arabic RTL, dark & light themes
• GitHub Actions cloud builds: Android APK/AAB and iOS simulator build
• Buyer documentation, setup guide and Firebase setup guide included
```

### Requirements
*(Copy & paste into the **Requirements** box)*

```text
• Cheetah Courier Management System (Enterprise or Lite) running on your own server with HTTPS — sold separately; this app connects to its built-in driver/picker API
• Warehouse picker/WMS features require the Cheetah Enterprise edition
• Flutter SDK (current stable, Dart 3.x) with Android Studio or VS Code
• JDK 17 (bundled with Android Studio)
• Your own Firebase project (free tier OK) for push notifications — optional, app works without it
• macOS with Xcode + CocoaPods and an Apple Developer account only for iOS App Store release
• Postman (optional, for testing the included API collection)
```

### Instructions
*(Copy & paste into the **Instructions** box)*

```text
1. Extract the downloaded package.
2. SERVER: This app is the mobile companion for the Cheetah Courier
   Management System (Enterprise or Lite). Install/point it at your own
   Cheetah server — the driver/picker API is built into that system,
   there is no separate backend folder to upload.
3. MOBILE APP SETUP:
   a. Open the Flutter project in Visual Studio Code or Android Studio.
   b. Run: flutter pub get
   c. Build/run with your server address (HTTPS required):
      flutter run --dart-define=BASE_URL=https://courier.yourdomain.com
      Optional branding: --dart-define=APP_NAME="Your Driver App"
                         --dart-define=COMPANY_NAME="Your Courier"
   d. For push notifications, add YOUR OWN Firebase project files
      (android/app/google-services.json, ios/Runner/GoogleService-Info.plist)
      — see FIREBASE_SETUP.md. Without them the app runs with push disabled
      and still refreshes assignments automatically.
4. TO TEST APIS DIRECTLY WITH POSTMAN:
   Import "postman/Cheetah_Driver_App_API.postman_collection.json" and
   set your server URL + a test driver login in your own environment.
5. FOR PRODUCTION BUILDS (always pass BASE_URL):
   - Android App Bundle (Google Play): flutter build appbundle --release --dart-define=BASE_URL=https://courier.yourdomain.com
   - Android APK: flutter build apk --release --dart-define=BASE_URL=https://courier.yourdomain.com
   - Apple iOS IPA: flutter build ipa --release --dart-define=BASE_URL=https://courier.yourdomain.com
6. For branding, custom icons and store publishing steps, open
   "Documentation.html" included in the package.
```

---

## 2️⃣ FILES
*(Upload your files and fill in URLs as shown in the "Files" section)*

- **Upload file:** Upload the buyer zip rebuilt from the current tree (v1.2.0+) — never an old zip.
- **Demo URL:** Google Drive demo APK folder (seller: confirm the APK inside is the current v1.2.0 build before submitting).
- **Screenshots:** Real app screenshots only (device/emulator), light + dark.

---

## 3️⃣ CATEGORY & ATTRIBUTES
*(Select EXACTLY these — do not tick PHP/SQL/native: this package contains no PHP backend)*

```text
Category:
- Flutter

Files included (Check these):
[x] .dart
[x] .kt
[x] .swift
[x] .html
[x] .json
[x] .yml/.yaml
[x] .md
[x] pubspec.yaml
(Only tick .apk if a demo APK is actually inside the uploaded zip.)

Operating Systems:
[x] Android (versions supported by the current Flutter SDK defaults)
[x] iOS 15.0 and above

Programming language (Check these):
[x] Dart
[x] Kotlin
[x] Swift

App framework / engine (Check these):
[x] Flutter
```

---

## 4️⃣ PRICING
*(Codester adds a $7 buyer fee on top of the field value)*

- **Regular licence — price FIELD value (what you type):**
```text
42
```
  Buyer sees **$49** displayed (42 + $7 fee). Do not type 49 in the field —
  that would display $56. Price stays premium; do not lower it.
- **Extended licence:** verify the current field value on the live edit page
  before submitting and keep the same displayed price as today (field =
  displayed − 7). Do not change extended pricing without seller approval.

---

## 5️⃣ TAGS
*(15 tags — within the form limit)*

```text
flutter app, driver app, rider app, delivery app, courier app, epod, proof of delivery, cod, gps tracking, barcode scanner, qr scanner, warehouse picker, wms, android app, ios app
```

---

## 6️⃣ MESSAGE TO REVIEWER

### Message
*(Copy & paste into the **Message to Reviewer** / **Comments** box)*

```text
Dear Codester Review Team,

This update corrects and refreshes our item "Cheetah Driver & Warehouse
Picker App". To be fully transparent about what the buyer receives:

- This is the official Flutter companion app (Android & iOS) for our
  Cheetah Courier Management System (Enterprise & Lite editions, also
  sold on Codester). The driver/picker REST API is built into that
  system; the app connects to the buyer's own Cheetah server. No
  standalone backend is included, and the listing now says so clearly.
- Warehouse picker/WMS features require the Enterprise edition; driver
  features work with both editions. This is stated in the description.
- Included in the package: full Flutter source, official Postman
  collection for the driver/picker API, buyer documentation, Firebase
  setup guide, and GitHub Actions cloud-build workflows (Android
  APK/AAB + iOS simulator build).
- White-label: buyer sets their server URL and branding at build time
  and uses their own Firebase project for push notifications.

Demo: Android demo APK via the demo link; system demo at
https://cheetah.creatsify.tech (demo login details are in our previous
submission / available on request).

Thank you for your time and re-evaluation!
```

- **Apply for Free file of the week:** Seller decision.
- **Apply for Flash Deal:** Seller decision (price stays premium — no discounting without seller approval).

---

## 7️⃣ SUBMIT

- **I have the rights to sell this item:** Check this box `[x] Yes`
- Submit only after seller approval of this copy.
