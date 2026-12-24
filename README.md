# 🛵 Cheetah Driver & Warehouse Picker Mobile App

[![Flutter Build](https://github.com/ayan2424/cheetah-driver-app/actions/workflows/ios-simulator-build.yml/badge.svg)](https://github.com/ayan2424/cheetah-driver-app/actions/workflows/ios-simulator-build.yml)
[![Flutter SDK](https://img.shields.io/badge/Flutter-3.x-02569B.svg?logo=flutter)](https://flutter.dev)
[![Dart SDK](https://img.shields.io/badge/Dart-3.x-0175C2.svg?logo=dart)](https://dart.dev)
[![iOS Target](https://img.shields.io/badge/iOS-15.5%2B-000000.svg?logo=apple)](https://apple.com/ios)
[![Android Target](https://img.shields.io/badge/Android-7.0%2B%20(API%2024%2B)-3DDC84.svg?logo=android)](https://android.com)
[![License](https://img.shields.io/badge/License-Proprietary-FF4D00.svg)](https://cheetah.creatsify.tech)

**Cheetah Driver App** is an enterprise-grade, offline-resilient mobile companion for the **Cheetah Courier Management System & WMS SaaS** (live at [https://cheetah.creatsify.tech](https://cheetah.creatsify.tech)). Engineered specifically for courier riders on the road and fulfillment staff on the warehouse floor, the app delivers sub-second barcode manifest intake, hardware-backed offline Proof of Delivery (POD) capture, battery-optimized live GPS fleet telemetry, and real-time Cash on Delivery (COD) collection reconciliation.

---

## ⚙️ Buyer Setup — Set Your Own Server First

The app ships with a placeholder server address
(`https://your-domain.example`) that does not resolve, so an unconfigured
build can never send driver credentials, GPS or POD evidence to the
vendor's demo server. **Every build must pass your own Cheetah server:**

```bash
flutter build apk --release --dart-define=BASE_URL=https://courier.your-company.com
```

See **[SETUP.md](SETUP.md)** for the full buyer setup (server prerequisites,
COD cash-collected flow, troubleshooting).

---

## 📑 Table of Contents
- [Architectural Overview](#-architectural-overview)
- [Role-Based Access Control (RBAC)](#-role-based-access-control-rbac)
- [Offline-First POD Engine & Conflict Resolution](#-offline-first-pod-engine--conflict-resolution)
- [Proof of Delivery (POD) & Non-Repudiation Watermarking](#-proof-of-delivery-pod--non-repudiation-watermarking)
- [Battery-Optimized GPS Telemetry & Hardware Guard](#-battery-optimized-gps-telemetry--hardware-guard)
- [Security & Authentication Model](#-security--authentication-model)
- [State Management & Directory Structure](#-state-management--directory-structure)
- [Hardware & OS Compatibility Matrix](#-hardware--os-compatibility-matrix)
- [CI/CD & Local Build Workflows](#-cicd--local-build-workflows)
- [Production Considerations & Known Limitations](#-production-considerations--known-limitations)

---

## 🏛 Architectural Overview

The Cheetah mobile client follows the **Model-View-ViewModel (MVVM)** architectural pattern powered by **GetX** reactive state management. The client communicates with Cheetah's pure PHP 8.0+ REST backend via secure HTTPS endpoints.

```
┌────────────────────────────────────────────────────────────────────────┐
│                        Cheetah Mobile Frontend                         │
├──────────────────────────────────┬─────────────────────────────────────┤
│        Courier Driver Flow       │       Warehouse Picker Flow         │
│  - Active Delivery Manifest      │  - WMS Batch Pick Waves             │
│  - Instant AWB Barcode Search    │  - Zone/Aisle/Shelf Guidance        │
│  - Vector Signature Touch Pad    │  - SKU Barcode Verification         │
│  - Camera Photo Evidence Capture │  - Sales Order Packing State Hook   │
│  - OTP High-Value Authorization  │                                     │
│  - COD Cash Accounting Ledger    │                                     │
│  - GPS only during delivery      │                                     │
└─────────────────┬────────────────┴──────────────────┬──────────────────┘
                  │                                   │
                  ▼                                   ▼
┌────────────────────────────────────────────────────────────────────────┐
│                      Offline Sync & Security Bus                       │
│  - Hive AES-256 Local Encrypted Storage (`offline_pod_queue`)           │
│  - Hardware Secure Storage (`FlutterSecureStorage` Keystore/Keychain)  │
│  - Real-Time Network Transition Listener (`connectivity_plus`)         │
│  - Standalone-Ready Firebase Cloud Messaging (`firebase_messaging`)    │
└─────────────────────────────────┬──────────────────────────────────────┘
                                  │ HTTPS / REST (Bearer SHA-256)
                                  ▼
┌────────────────────────────────────────────────────────────────────────┐
│                Cheetah Backend SaaS (PHP 8+ / MySQLi)                  │
│  - Driver & Branch Isolation Validation                                │
│  - Non-Repudiation Server Watermark Overlay Engine                     │
│  - Real-Time Dispatch Fleet Map Broadcast (`update_location.php`)       │
│  - WMS Inventory & Sales Order State Machine                           │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 👥 Role-Based Access Control (RBAC)

Upon authentication against `api/v1/driver/login.php`, the backend evaluates the user's assigned role and returns identity metadata. The Flutter client dynamically reconfigures the bottom navigation hierarchy:

| Feature / Screen | Courier Driver Role (`driver`) | Warehouse Picker Role (`picker`) |
| :--- | :---: | :---: |
| **Deliveries Manifest** | ✅ Full Access (Filter, Search, Transit) | ❌ Hidden |
| **Camera AWB Scanner** | ✅ Instant Manifest Filter | ❌ Hidden |
| **Proof of Delivery (POD)** | ✅ Signature Pad + Photo Proof | ❌ Hidden |
| **Delivery OTP Verification** | ✅ Enforced on High-Value/COD | ❌ Hidden |
| **COD Cash Ledger** | ✅ Real-Time Shift Balance | ❌ Hidden (Pickers do not collect cash) |
| **Driver Earnings Wallet** | ✅ Commission & Payout Logs | ❌ Hidden |
| **Live GPS Telemetry** | ✅ Only while Out for Delivery, after rider consent | ❌ Never tracked |
| **WMS Batch Pick Tasks** | ❌ Hidden | ✅ Zone → Aisle → Shelf → Bin Guidance |
| **SKU Barcode Verification**| ❌ Hidden | ✅ Automated Item Validation |
| **Theme & Localization** | ✅ Dark / Light / 23 language variants (English, Urdu, Arabic, German, Spanish incl. es-AR/es-CO/es-DO, French, Hindi, Indonesian, Japanese, Korean, Dutch, Portuguese PT/BR, Romanian, Russian, Swahili, Turkish, Vietnamese, Chinese Simplified/Traditional) | ✅ Dark / Light / 23 language variants (English, Urdu, Arabic, German, Spanish incl. es-AR/es-CO/es-DO, French, Hindi, Indonesian, Japanese, Korean, Dutch, Portuguese PT/BR, Romanian, Russian, Swahili, Turkish, Vietnamese, Chinese Simplified/Traditional) |

---

## 📦 Offline-First POD Engine & Conflict Resolution

In real-world logistics, drivers frequently deliver shipments in locations with zero cellular reception (subterranean basements, elevator shafts, cargo containers, rural transit corridors). Cheetah implements a zero-data-loss offline delivery engine:

### 1. Local Encryption (AES-256)
- Queued deliveries are stored in a dedicated Hive box (`offline_pod_queue`) encrypted with `HiveAesCipher`.
- The 256-bit encryption key is generated via `Random.secure()` and persisted inside the device's hardware enclave (Android Keystore / iOS Keychain) via `FlutterSecureStorage`.
- **Zero-Token Storage:** Queued delivery payloads **never** store bearer authentication tokens directly. When connectivity returns, the active, validated token is dynamically loaded from `SessionStore` to prevent token staleness or security exposure in local queue files.

### 2. Payload Structure
```json
{
  "parcelId": "1042",
  "trackingNumber": "CH-882190-PK",
  "status": "Delivered",
  "receiverName": "Hamza Tariq",
  "description": "Left at front reception desk",
  "deliveryOtp": "4819",
  "photo_path": "/data/user/0/me.ayan24.cheetah/app_flutter/pod_1042.jpg",
  "signature_base64": "iVBORw0KGgoAAAANSUhEUgAA..."
}
```

### 3. Conflict Resolution & Idempotency
- **Auto-Sync Watcher:** Listens to `Connectivity().onConnectivityChanged`. The instant mobile data or Wi-Fi is restored, `OfflineSyncService.syncPendingPods()` fires automatically.
- **Idempotent Commit:** The service processes queued items sequentially. A record is **only deleted from local storage** after the backend returns HTTP 200 with `{"success": true}`. If an upload fails due to network drop midway, the item remains safely in the queue for the next retry wave.
- **Server as Authoritative Clock:** Even if an offline delivery syncs hours later, the server logs the exact chronological delivery sequence and updates the consignee's live tracking status.

---

## 📸 Proof of Delivery (POD) & Non-Repudiation Watermarking

To protect merchants and logistics operators against fraudulent claims, Cheetah employs a dual-evidence Proof of Delivery pipeline:

1. **Vector Touch Signature:** Consignees sign directly on a high-precision, low-latency vector canvas (`SignatureController`). On submission, vector strokes are exported as raw PNG raster bytes.
2. **Camera Photo Evidence:** Drivers take a photo of the delivered parcel at the doorstep.
3. **Server-Side Watermarking Engine (`api/v1/driver/update_status.php`):**
   - The server validates image MIME type and pixel dimensions using GD.
   - A semi-transparent dark banner overlay is dynamically composited at the bottom of the raster.
   - Burned text contains: `POD: <trackingNumber> | Date: <UTC YYYY-MM-DD HH:MM:SS> | Driver: <driverName>`.
   - This ensures non-repudiation: merchants and consignees can inspect the delivery certificate on the public tracking portal with cryptographic certainty.
4. **Mandatory Delivery OTP:** High-value or cash orders flagged with `requires_otp == true` require the recipient to provide their 6-digit delivery OTP before the delivery state can transition to `Delivered`.

---

## 📡 Battery-Optimized GPS Telemetry & Hardware Guard

### 1. Sharing only during an active delivery
Location is shared only while the rider has a parcel Out for Delivery
and has accepted the in-app disclosure — never for pickers, never
while idle. Sends are throttled to at most about one every 20 seconds
(25 m distance filter), with a once-a-minute heartbeat while the
rider is stationary so the customer map does not freeze. Only
latitude/longitude and a GPS on/off flag are sent — no speed,
heading, altitude, or battery data. Sharing stops automatically
after the last delivery, on sign-out, or when the rider revokes
consent in Profile settings.

### 2. Hardware GPS Kill-Switch Guard
If a driver turns off the device location toggle to bypass fleet visibility:
- The native hardware status stream (`Geolocator.getServiceStatusStream()`) detects the hardware event.
- The app transmits a `gps_enabled = 0` packet to the server so dispatch/customer maps stop showing a stale position as live.
- A dismissible notice asks the rider to turn GPS back on; the rider can keep working (e.g. finish a POD) with GPS off — only the live map is affected.

---

## 🔒 Security & Authentication Model

1. **Hardware Enclave Isolation:**
   Authentication tokens are never stored in plaintext `SharedPreferences` (which can be inspected via ADB backups or root access). Tokens are strictly saved in `FlutterSecureStorage` (AES-256 GCM on Android Keystore; Keychain on iOS).
2. **SHA-256 Zero-Knowledge Verification:**
   The server generates an unhashed Bearer token string on login, but stores only its SHA-256 hash digest (`users.api_token_hash`) with a 30-day expiry (`users.api_token_expires_at > NOW()`).
3. **Driver Branch & Order Isolation:**
   Every API query on the backend verifies that `parcel.driver_id == authenticated_user_id` and that the parcel belongs to the driver's active `branch_id`. Couriers cannot view or modify shipments outside their manifest.
4. **Graceful Session Invalidation:**
   If a courier's account is revoked or password is changed from the web admin portal, subsequent API requests return HTTP 401. `AuthController.handleSessionExpired()` immediately halts background GPS timers, wipes secure storage, and returns to the login screen with a user alert.

---

## 📂 State Management & Directory Structure

```
cheetah_driver_app/
├── android/                   # Android native wrapper & Gradle build scripts
├── ios/                       # iOS native wrapper & CocoaPods Podfile
├── assets/                    # Static branding, 3D avatars, and app icons
├── lib/
│   ├── main.dart              # App bootstrap, service init, & GetX theme config
│   ├── controllers/           # GetX Reactive ViewModels
│   │   ├── auth_controller.dart      # Session hydration, theme, language, & lifecycle
│   │   ├── parcel_controller.dart    # Manifest state, search, & offline POD submission
│   │   ├── picking_controller.dart   # WMS warehouse pick wave state management
│   │   └── wallet_controller.dart    # Driver commission accounting & payouts
│   ├── models/                # Strongly-typed data models
│   │   └── parcel_model.dart         # ParcelModel, ParcelStats, & payment status getters
│   ├── routes/                # GetX Named Route Management
│   │   └── app_pages.dart            # Route definitions & page bindings
│   ├── services/              # Infrastructure & Device Integration Services
│   │   ├── api_service.dart          # HTTP client, auth headers, & error sanitization
│   │   ├── firebase_service.dart     # Standalone-safe FCM push notification handler
│   │   ├── location_service.dart     # Consent-gated live location during delivery & OS hardware guard
│   │   ├── offline_sync_service.dart # Hive AES-256 encrypted queue & auto-sync
│   │   └── session_store.dart        # Hardware Keystore/Keychain token persistence
│   ├── utils/                 # Design tokens, themes, & localization dictionaries
│   │   ├── app_translations.dart     # Translation dictionary (23 language variants) & string extensions
│   │   └── constants.dart            # Color palettes, typography tokens, & API URLs
│   └── views/                 # Glassmorphic UI Screens & Components
│       ├── home_view.dart            # Primary role-switched scaffold & bottom navigation
│       ├── login_view.dart           # Credential authentication screen (no biometric login)
│       ├── splash_view.dart          # Animated boot splash with session check
│       └── home/
│           ├── qr_scanner_view.dart  # Hardware camera barcode & QR scanner
│           └── tabs/
│               ├── cod_tab.dart      # Real-time Cash on Delivery accounting ledger
│               ├── deliveries_tab.dart # Assigned delivery manifest with search & filter
│               └── picking_tab.dart  # Warehouse picker task fulfillment list
└── analysis_options.yaml      # Static analysis & lint rules
```

---

## 📱 Hardware & OS Compatibility Matrix

### Android
- **Minimum SDK:** Android 7.0 (API Level 24, Flutter default)
- **Target SDK:** API Level 36 (Flutter default for the pinned SDK)
- Store submission (signing, declarations, screenshots, hosted
  privacy policy) is the buyer's responsibility; see
  PRIVACY_POLICY.md for the data-safety summary. No store
  compliance is pre-verified by the vendor.

### iOS
- **Minimum OS:** iOS 15.5 (Podfile deployment target)
- iOS store submission needs the buyer's own Apple Developer
  signing, privacy manifest/labels, and screenshots.

---

## 🚀 CI/CD & Local Build Workflows

### 🤖 Build Android APK & App Bundle
```bash
# Debug APK (for local testing)
flutter build apk --debug --dart-define=BASE_URL=https://courier.your-company.com

# Production Release APK
flutter build apk --release --dart-define=BASE_URL=https://courier.your-company.com

# Google Play Store App Bundle (AAB)
flutter build appbundle --release --dart-define=BASE_URL=https://courier.your-company.com
```

### 🍎 Build iOS Simulator & Release IPA
```bash
# iOS Simulator Build (No Code Signing Required)
flutter build ios --simulator --no-codesign --dart-define=BASE_URL=https://courier.your-company.com

# Production Release IPA (for TestFlight or App Store)
flutter build ipa --release --dart-define=BASE_URL=https://courier.your-company.com
```

---

## ⚠️ Production Considerations & Known Limitations

1. **Firebase Standalone Mode:**
   If the app is deployed without configuring `google-services.json` (Android) or `GoogleService-Info.plist` (iOS), the app automatically runs in **Standalone Mode**. Push notifications will be disabled, but all core functions (delivery management, offline sync, GPS tracking, and WMS picking) operate at 100% functionality.
2. **Device Battery Optimization Settings:**
   On certain aggressively power-managed Android distributions (e.g. Xiaomi MIUI/HyperOS, Huawei EMUI), drivers should allow "Unrestricted Background Battery Usage" in OS settings to ensure GPS telemetry pings remain active when the screen is locked.
3. **Camera Permissions:**
   Camera and Location permissions are required for barcode intake and route tracking. If permanently denied in OS settings, the app presents direct action links to the system application settings screen.

---

## 📄 License & Ownership
Copyright © 2026 Cheetah Courier Management System. Private & Proprietary Software.
