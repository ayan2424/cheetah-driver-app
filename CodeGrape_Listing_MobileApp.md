# 🍇 CodeGrape Product Submission Guide — Cheetah Driver & Warehouse Picker App (Flutter)

> **Instructions for Seller:** This document is formatted to match the **CodeGrape Upload Form** field-by-field as shown in your screenshot. Hover over any grey code box to click the **Copy** button, then paste directly into CodeGrape!

---

## 1️⃣ NAME & DESCRIPTION

### Name
*(Copy & paste into the **Name** input box)*

```text
Cheetah - Delivery Driver & Warehouse Picker Mobile App (Flutter)
```

---

### Description
*(Copy & paste this HTML into the **Description** editor. Make sure to click the **`<> Source`** button on the toolbar first, paste the code, and click `Source` again)*

```html
<h3>🛵 Cheetah Driver & Warehouse Picker App — Enterprise Cross-Platform Mobile Suite (Flutter 3.x)</h3>

<p>The <strong>Cheetah Driver & Warehouse Picker Mobile App</strong> is an enterprise-grade, high-performance cross-platform application developed with <strong>Flutter 3.x</strong> and <strong>Dart 3.x</strong>. Engineered as the official mobile companion for the <strong>Cheetah Courier Management & WMS SaaS</strong>, it provides a specialized, role-isolated operational client for both <strong>Courier Delivery Drivers / Riders</strong> and <strong>WMS Warehouse Pickers</strong>.</p>

<p>Requires a separately installed Cheetah server. Driver workflows support Enterprise and Lite. Warehouse picking requires Enterprise.</p>

<hr>

<h3>Testing the app</h3>
<p>Build against a staging installation and test with a driver or picker assigned to that server. Device permissions and connectivity affect delivery updates.</p>

<h3>🌟 Dual-Role Operational Capabilities</h3>

<h4>1. 🛵 Delivery Driver / Courier Rider Portal</h4>
<ul>
  <li><strong>Smart Delivery Pipeline:</strong> View assigned shipments categorized by status (<em>Assigned</em>, <em>Out for Delivery</em>, <em>Delivered</em>, <em>Failed / Returned</em>).</li>
  <li><strong>Branded CHT- Tracking Compatibility:</strong> Natively parses, detects, and displays branded <code>CHT-{ORIGIN_CODE}-{SERIAL}</code> tracking numbers with instant camera barcode recognition.</li>
  <li><strong>Turn-by-Turn GPS Navigation:</strong> One-tap routing integration with Google Maps, Apple Maps, and Waze directly from parcel destination addresses.</li>
  <li><strong>Instant Customer Contact:</strong> 1-tap phone calls and direct WhatsApp chat integration to connect with senders and receivers.</li>
  <li><strong>Proof of Delivery (POD) Suite:</strong>
    <ul>
      <li>Smooth touchscreen digital signature pad with PNG export.</li>
      <li>Drop-off photo capture via device camera or gallery upload with server-side watermarking.</li>
      <li>Customer delivery OTP (One-Time Password) verification support.</li>
      <li>Receiver name and handover delivery remarks logging.</li>
    </ul>
  </li>
  <li><strong>Cash on Delivery (COD) Wallet Ledger:</strong> Real-time tracking of collected COD cash, pending branch vault deposits, and driver payout transaction history with idempotency key protection.</li>
  <li>GPS sharing during delivery requires location permission and connectivity. Test background behavior on each device.</li>
</ul>

<h4>2. 🏭 Warehouse Picker Portal (WMS Fulfillment)</h4>
<ul>
  <li><strong>Real-Time WMS Pick Queue:</strong> Instant synchronization of pending sales order fulfillment batches dispatched by warehouse managers.</li>
  <li><strong>5-Tier Spatial Navigation:</strong> Visual warehouse shelf hierarchy (<em>Warehouse &rarr; Zone &rarr; Aisle &rarr; Shelf &rarr; Bin</em>) to minimize picker walking time and eliminate pick errors.</li>
  <li><strong>High-Speed Camera Barcode & QR Scanner:</strong> Instant SKU barcode detection powered by <code>mobile_scanner</code> with flashlight toggle and haptic vibration feedback.</li>
  <li><strong>Fulfillment Pipeline:</strong> 1-tap status toggling (<em>In Progress</em>, <em>Completed</em>) automatically transitions sales orders to <code>Prepared</code> in Cheetah WMS.</li>
</ul>

<hr>


<h3>🛡️ Enterprise Features & Reliability</h3>

<ul>
  <li>Firebase notifications require your own project and device setup. Verify delivery on each platform.</li>
  <li>Queued delivery updates can retry when connectivity returns. Confirm synchronization before closing a shift.</li>
  <li><strong>🛰️ Hardware GPS Anti-Tampering Guard:</strong> Active OS hardware listeners detect any attempt to disable location services, notifying dispatchers instantly and prompting to re-enable GPS.</li>
    <li>Session storage uses platform services. Check device support and sign in again if secure storage is unavailable.</li>
  <li><strong>🌐 23-Language Support with Full RTL:</strong> Pre-configured with translations for English, Spanish, Arabic (with native RTL layout mirroring), French, German, Hindi, Urdu, Portuguese, Russian, and Chinese.</li>
  <li><strong>🌓 Dark & Light Glassmorphic UI:</strong> Stunning, high-contrast visual design with system auto-detection and manual toggle.</li>
  <li><strong>📱 Universal Device Compatibility:</strong> Fully optimized for smartphones, tablets, and rugged industrial handheld Android barcode scanners (Zebra, Honeywell, Newland).</li>
  <li>GitHub Actions workflows for Android packages and iOS simulator builds. App Store distribution requires separate signing.</li>
</ul>

<hr>

<h3>📦 What You Will Receive</h3>
<ul>
  <li>Full Flutter 3.x & Dart 3.x Source Code (Clean GetX Architecture).</li>
  <li>Postman collection for the companion API.</li>
  <li>Android Project Workspace (Gradle, Android 14/15 Target SDK 34/35, Min SDK 21).</li>
  <li>iOS Xcode Workspace (CocoaPods ready, iOS 15.0 to 18.x compatible).</li>
  <li>Interactive CodeGrape-Compliant Help Guide (<code>Help.html</code>) included in the root.</li>
  <li>Dedicated Firebase Cloud Messaging Setup Guide.</li>
  <li>Android and iOS simulator build workflows.</li>
  <li>Step-by-step App Store & Google Play publishing instructions.</li>
</ul>
```

---

### Tags
*(Copy & paste into the **Tags** input box)*

```text
flutter, delivery app, courier app, driver app, warehouse picker, wms, barcode scanner, proof of delivery
```

---

### Price
*(Enter in the **Price ($ USD)** field)*

```text
49
```

---

## 2️⃣ FILES

*(Upload your files in the Drag & Drop area, then select them in the respective dropdowns below)*

### 1. Thumbnail
- **Requirement:** `80x80 JPEG/PNG`
- **What to upload:** Square app logo or icon sized exactly **80x80 pixels** (e.g. `thumbnail.png`).
- Select your uploaded file from the dropdown.

### 2. Preview Image
- **Requirement:** `590x242 JPEG/PNG` *(As specified on your CodeGrape upload form)*
- **What to upload:** Promotional landscape cover graphic sized exactly **590x242 pixels** (e.g. `preview.jpg`) showcasing the mobile app UI and title.
- Select your uploaded file from the dropdown.

### 3. Screenshots
- **Requirement:** `ZIP - Files of Images (JPEG/PNG)`
- **What to upload:** A `.zip` file containing 5 to 10 screenshots of the app screens (e.g. `screenshots.zip`).
- Select your uploaded zip file from the dropdown.

### 4. Main File(s)
- **Requirement:** `ZIP - All Files for Download`
- **What to upload:** The clean zip of your `Upload` folder (`cheetah_driver_app.zip` containing `lib/`, `android/`, `ios/`, `assets/`, `pubspec.yaml`, and `Help.html`).
- Select your uploaded zip file from the dropdown.

> **⚠️ Important Notice on Corrupt Zip Files:** CodeGrape warns against using 7-Zip, Izarc, or latest WinZip. Use standard Windows built-in zip (Right-click folder -> *Send to* -> *Compressed (zipped) folder*) to ensure 100% compatibility.

---

## 3️⃣ CATEGORY & ATTRIBUTES

### Category
- Select `Mobile Apps` (or `Flutter` / `Android` / `Scripts` depending on dropdown options).

### Demo URL
*(Copy & paste into the **Demo URL** field)*

```text
https://cheetah.creatsify.tech
```


---

## 4️⃣ MESSAGE TO THE REVIEWER

### Comments
*(Copy & paste into the **Comments** text area)*

```text
Hello CodeGrape Review Team,

Thank you for reviewing the Cheetah Driver & Warehouse Picker Mobile App (Flutter 3.x / Dart 3.x).

This package contains the Flutter companion source, setup guides and API collection. It requires a compatible Cheetah installation. Please test driver access with either edition and picker access with Enterprise. Confirm device permissions, delivery confirmation and queued updates before release.
Thank you for your review and support!
```

### Declaration Checkbox
- Check the box:  
  `[x] Any images / sounds / video / code used which are not my own work have been appropriately licensed for resale. Other than these items, this work is entirely my own and I have full rights to sell it on CodeGrape.`

### Action
- Click the green **`Upload`** button!
