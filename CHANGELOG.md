# Cheetah Driver & Picker changelog

## [1.2.1+4] — 2026-12-31

### 1 January 2027 · Verification and buyer guidance

- **1 January 2027 · Device checks** — The app reached sign-in on an iOS simulator and passed selected login and camera scanner checks on an Android emulator. Test real phones, location and notifications before rollout.
- **1 January 2027 · Delivery setup** — The new buyer guides and listings explain which server to use, where to enter receiver contact and why COD still needs an OTP. The driver app is separate for Lite. Warehouse picking requires Enterprise.

### 31 December 2026 · Delivery and wallet

- Drivers see expected and collected cash separately. The wallet distinguishes pending and paid amounts. Recheck the server after a connection drops.
- The offline queue preserves the handover details for retry. A changed assignment or amount needs review. Avoid reinstalling the app while evidence is waiting to sync.
- Controls are limited while moving. Stop safely before scanning a parcel or recording a handover.
- A new delivery requires the receiver’s six-digit OTP, photo, signature and current GPS location, including cash on delivery. Capture real receipts only with the receiver’s consent.

## Companion server updates · Enterprise and Lite 3.4.1

- **1 January 2027 · Receiver contact** — WooCommerce 3.0.3 uses the shipping contact for gifts. The Merchant API saves receiver_email for OTP. Store orders still need the receiver’s own phone or an email added before dispatch.
- **31 December 2026 · Web controls** — The web panels added input validation, revised AI provider models and clearer multilingual training. Assistant is the default. Agentic actions need approval cards. These features run on the server.

## [1.2.0+3] — 2026-12-22

- Assignment refresh, proof capture, cash entry and retries after an interrupted connection received additional checks.

## [1.1.0+2] — 2026-12-22

- Drivers gained route stops and delivery-only location sharing. Buyers can customize branding and configure the server for their build.

## Earlier work

- Android and iOS source included camera scanning, delivery navigation, local queuing and Firebase configuration. The buyer supplies a compatible server and project credentials.
