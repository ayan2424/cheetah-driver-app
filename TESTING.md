# 🧪 Cheetah Driver App — Quality Assurance & Testing Matrix

Use an isolated Enterprise test server and a build configured with `--dart-define=BASE_URL=https://your-domain.example`. The checks below are manual scenarios, with results to record for each device and build.

---

## 🎯 Test Objectives
1. Verify role-based routing and bottom navigation switches (`driver` vs `picker`).
2. Verify proof capture, pending uploads and retries after a connection loss.
3. Confirm that the intended dispatcher can view the proof.
4. Check GPS permissions, location updates and recovery on your device.
5. Compare counted cash with the server handover report.
6. Test the app with push notifications disabled.

---

## Test users

Create separate driver and warehouse picker accounts on the test server. Assign fictional parcels and pick tasks. Use an administrator in the web portal to check the results. Keep sign-in details out of screenshots and logs.

---

## 📋 Comprehensive Test Matrix

### 1. Authentication & Session Security

| ID | Test Scenario | Steps | Expected Result | Status |
| :--- | :--- | :--- | :--- | :---: |
| **AUTH-01** | Driver login | Sign in as the assigned driver. | Driver manifest opens. | Pending |
| **AUTH-02** | Picker login | Sign in as the assigned picker. | Warehouse picking opens. | Pending |
| **AUTH-03** | Invalid password | Try an incorrect password. | Sign-in fails and no session starts. | Pending |
| **AUTH-04** | Hardware Token Persistence | 1. Log in.<br>2. Kill and restart the mobile app. | Splash screen reads token from Keystore/Keychain and restores active session without re-prompting login. | Pending |
| **AUTH-05** | Session Revocation (401) | 1. Revoke driver session on backend.<br>2. Perform any API action in app. | Halts background GPS tracking, wipes secure token, redirects to Login with session expired alert. | Pending |

---

### 2. Delivery Manifest & Barcode Search

| ID | Test Scenario | Steps | Expected Result | Status |
| :--- | :--- | :--- | :--- | :---: |
| **DELIV-01**| Manifest Isolation | 1. Log in as Driver A.<br>2. Inspect deliveries tab. | Only displays shipments where `driver_id == Driver A` and `branch_id == Driver A branch`. | Pending |
| **DELIV-02**| Substring Search | 1. Type partial tracking # or recipient name in search bar. | List instantly filters matching items in real time. | Pending |
| **DELIV-03**| Hardware Barcode Scan | 1. Tap barcode scanner icon.<br>2. Scan printed AWB label barcode. | Camera closes, search bar populates with scanned AWB, and matching parcel is highlighted. | Pending |
| **DELIV-04**| Multi-Status Filter Chips | 1. Tap 'Out for Delivery', 'In Transit', 'Delivered'. | List immediately re-renders shipments matching the selected status chip. | Pending |
| **DELIV-05**| Pull-to-Refresh | 1. Pull down on delivery list. | Triggers `fetchParcels()`, updates parcel list and summary stats from backend. | Pending |

---

### 3. Proof of Delivery (POD) & Offline Queueing

| ID | Test Scenario | Steps | Expected Result | Status |
| :--- | :--- | :--- | :--- | :---: |
| **POD-01** | Online delivery | Enter the recipient’s six-digit code, actual cash count and required proof. Submit once. | Verify the delivery and count on the server. | Pending |
| **POD-02** | Handover code | Leave the code empty or enter the wrong one. | Server does not mark the parcel delivered. | Pending |
| **POD-03** | Proof | Check the submitted photo as an authorized dispatcher. | Proof belongs to the correct delivery. | Pending |
| **POD-04** | Offline delivery | Disable the network before submitting proof. | Verify that an unsynced submission is clearly pending. | Pending |
| **POD-05** | Reconnect | Change the amount due on the server before reconnecting. | Verify the stale amount is rejected and review the pending delivery with dispatch. | Pending |

---

### 4. Location updates

| ID | Test Scenario | Steps | Expected Result | Status |
| :--- | :--- | :--- | :--- | :---: |
| **GPS-01** | Location reporting | Allow location on an active shift. | Record actual update intervals and check the dispatch map. | Pending |
| **GPS-02** | Location unavailable | Switch off location services. | Check the warning and the time of the last reported position. | Pending |
| **GPS-03** | Recovery | Restore permission and location services. | Verify a new position reaches dispatch. | Pending |
| **GPS-04** | App Minimized / Resumed | 1. Minimize app while on duty.<br>2. Open app after 5 minutes. | `WidgetsBindingObserver` re-enforces location check and syncs current coordinates. | Pending |

---

### 5. Warehouse Management System (WMS) Picking

| ID | Test Scenario | Steps | Expected Result | Status |
| :--- | :--- | :--- | :--- | :---: |
| **WMS-01** | Pick Task Ingestion | 1. Log in as Picker.<br>2. Open 'Warehouse Pick Tasks'. | Displays assigned sales orders, bin locations (Zone/Aisle/Shelf), and required unit quantities. | Pending |
| **WMS-02** | Start Picking Transition | 1. Tap 'Start Picking' on a pending task. | Updates task status to `In Progress` in Cheetah WMS database. | Pending |
| **WMS-03** | Complete Pick Task | 1. Tap 'Complete Task'. | Updates task to `Completed`. Backend automatically transitions linked sales order to `Prepared` state. | Pending |

---


### 6. Cash and commissions

| ID | Test Scenario | Steps | Expected Result | Status |
| :--- | :--- | :--- | :--- | :---: |
| **COD-01** | Cash in hand | Compare a missing count and an explicit zero with an earlier unsettled balance. | The missing count needs review. Zero adds nothing. Expected COD is excluded. | Pending |
| **COD-02** | Shift handover | Submit a counted delivery, refresh and reconcile it at the branch. | The settled amount leaves the driver balance once. | Pending |
| **COD-03** | Driver Commission Wallet | 1. Open 'Wallet' tab.<br>2. Verify pending commission balance and disbursement history. | Reflects earned per-parcel commissions and approved payouts from branch accounting. | Pending |

---

### 7. Localization & Themes

| ID | Test Scenario | Steps | Expected Result | Status |
| :--- | :--- | :--- | :--- | :---: |
| **UI-01** | Dark / Light Theme Toggle | 1. Tap theme button on AppBar or Profile tab. | All UI cards, texts, borders, and modal bottom sheets cleanly transition between dark and light themes. | Pending |
| **UI-02** | 9-Language Switching | 1. Select language (English, Swahili, Urdu, Arabic, French, Spanish, German, Turkish, Chinese). | Entire UI immediately updates to selected language dictionary with proper RTL support for Urdu & Arabic. | Pending |

---

## Record results

Record the app revision, server version, device, OS, date, outcome and discrepancies for every run. Keep customer information out of the test report.

## 1.2.1+4
Verify wallet history, COD amounts, queue recovery, stale GPS, delivery evidence and coded returns. Test motion controls on a simulator or as a passenger. During consented GPS sharing the app covers controls above 5 m/s and suppresses foreground push banners. It unlocks at 1 m/s or less, after a 90-second timeout or when sharing ends. This cannot prevent OS alerts or detect all motion. Never use the app while driving. After a reboot or forced stop, reopen the app and check the queue.
