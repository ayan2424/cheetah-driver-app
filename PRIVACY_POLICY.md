# Privacy Policy — Cheetah Driver & Warehouse Picker App

> **Buyer template — read this first.**
> This app is white-label software. The company that operates the
> courier server your app connects to (your employer / the courier
> company that gave you this app) is responsible for your data, not
> the software vendor. Before publishing, the operator **must**:
>
> 1. Replace every `[bracketed]` item below with their own company
>    name, contact email, and dates.
> 2. Host the finished policy at a public URL and make sure the
>    in-app links work: the app opens `{your-server}/privacy-policy`
>    and `{your-server}/data-deletion`.
> 3. Review it against their own server configuration and local law.
>    Retention periods and server-side processing depend on the
>    operator's server, which this template cannot describe for them.
>
> Do not publish this file unchanged.

**Effective date:** [operator to set]
**Operator:** [courier company name]
**Contact:** [operator privacy/support email]

This policy describes what the Driver & Warehouse Picker app
collects, why, who it is shared with, and how to ask for deletion.
Accounts are created by the operator's admin — there is no public
sign-up in the app.

---

## 1. What the app collects

### Account information
Your name, email address, phone number, role (driver or picker),
branch assignment, and profile photo (uploaded by you, or a preset
avatar you pick). Used to sign you in and show your assigned work.

### Precise location — only during an active delivery
While at least one of your parcels is **Out for Delivery**, and
only after you accept the in-app location disclosure, the app
shares your precise GPS position (latitude/longitude) with the
operator's server. Dispatch can see it, and the customer waiting
for that parcel can see it on their live tracking map. Sharing
includes while the app is in the background during that delivery
(Android shows a persistent "delivery in progress" notification;
the app does not request Android's background-location permission).
Sends are throttled (at most about every 20 seconds, plus a
once-a-minute heartbeat while stationary).

Sharing stops automatically when your last parcel is delivered or
returned, when you sign out, or when you revoke consent in Profile
settings; the app then sends an explicit "location off" signal so
the map does not keep showing a stale position as live. Warehouse
pickers are never location-tracked, and drivers are not tracked
while they have no active delivery.

The app does **not** send speed, heading, altitude, battery level,
or device manufacturer/model.

A separate one-time GPS position is attached to each delivery
record as proof of where the handover happened.

### Proof of delivery and work records
For each delivery: recipient name, delivery photo, recipient
signature, delivery OTP verification result, cash collected (COD),
remarks, and timestamps. For warehouse work: pick-task status
updates. For drivers: commission/wallet records shown in the app.
These are the operator's business records for dispute resolution
and cash reconciliation.

### Push notification token
If the operator has configured Firebase, the app registers a
Firebase Cloud Messaging (FCM) device token with the operator's
server so dispatch can send assignment alerts. The token is
deleted when you sign out. Notification permission is asked only
after sign-in, and alerts stop if you decline or revoke it in
device settings. If Firebase is not configured, no token exists
and the app works without push.

### Data stored on your device
- Your sign-in token, in the device's secure storage (Android
  Keystore / iOS Keychain) — never in plain preferences.
- Deliveries captured offline, in an AES-256 encrypted local queue
  until they sync. They are not written to disk unencrypted; if
  secure storage is unavailable the app keeps them in memory only
  and warns you.
- Non-sensitive preferences: theme, language, cached display name.

### Third-party requests the app itself makes
- **Google Fonts:** the app downloads its font from Google's
  servers at runtime, which exposes your IP address and basic
  device/request information to Google.
- **DiceBear:** preset avatar images are loaded from
  `api.dicebear.com` when you open the avatar picker; choosing one
  stores that image URL as your profile picture.
- **Firebase (Google):** push delivery, if the operator enabled it
  (see above).
- **Maps / WhatsApp:** when you tap Navigate, Call, or WhatsApp,
  the app hands the destination address or phone number to that
  external app, which is governed by its own privacy policy.

The app contains no advertising and does not sell personal data.

## 2. How data is transmitted and stored

The app requires an HTTPS server address; it refuses plain-HTTP
configuration. The exact TLS version depends on the operator's
server setup. Data on the server (retention, backups, who inside
the company can access it) is controlled by the operator:
[operator to describe retention periods and access here].

## 3. Permissions

| Permission | Why | Optional? |
| :--- | :--- | :--- |
| Location (precise, while in use) + foreground service | Live map during an active delivery only, after your consent | You may decline/revoke; deliveries still work, customers just see no live position |
| Camera | Delivery photos, barcode/QR scanning | Needed for photo proof and scanning |
| Photos/media (picker) | Choosing a delivery photo or avatar from the gallery | Optional |
| Notifications | Assignment alerts | Optional, asked after sign-in |

## 4. Your choices and deletion

- **Location:** decline the disclosure, or revoke later in Profile
  settings; sharing stops immediately.
- **Notifications:** decline or revoke in device settings.
- **Account/data deletion:** use the in-app data-deletion link
  (`{your-server}/data-deletion`) or contact the operator at
  [operator privacy/support email]. Because delivery, cash, and
  commission records may be legal/business records, the operator
  may need to retain some of them for a period required by law or
  accounting: [operator to state what is deleted, what is kept,
  and for how long].

## 5. Children

This is a workforce app for courier drivers and warehouse staff.
It is not directed at children.

## 6. Changes

The operator will post changes at the hosted URL above and update
the effective date: [operator to confirm how riders are notified].

---

### For the operator: store data-safety summary

When completing Google Play Data Safety / Apple Privacy labels for
your build, the app's data flows are: precise location (collected
and shared with dispatch + the waiting customer, only during
delivery, with consent), name/email/phone (account), photos and
signature (proof of delivery), FCM device token (if Firebase is
enabled), and app activity (delivery/pick status). Data is
encrypted in transit (HTTPS). A deletion request route must be
provided at your hosted `data-deletion` URL.
