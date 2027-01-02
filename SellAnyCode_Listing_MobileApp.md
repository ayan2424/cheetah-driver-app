# SellAnyCode · Cheetah Driver & Picker 1.2.1 · $49 USD

> Internal draft. Keep private until Muhammad Ayan Shamim approves the final copy, files, license and channel price. No submission or publication is authorized.

## Product title

Cheetah Driver & Picker – Flutter Source for Android and iOS

## Short description

Flutter source for assigned deliveries, COD and proof. Requires Cheetah. Picking requires Enterprise.

## Description field · HTML

```html
<div class="cheetah-driver-listing">
  <h1>Cheetah Driver &amp; Picker 1.2.1 · $49 USD</h1>
  <p>Driver &amp; Picker 1.2.1+4 is Flutter/Dart source for Android and iOS, $49 without the backend. Lite plus driver source costs $178. Enterprise already includes the source at $199 total and enables warehouse picking. You do not need a second copy. Build with Android tooling or macOS and Xcode and configure signing. The server requires 64-bit PHP 8.2+, MySQL or MariaDB, HTTPS, cron and private proof storage. Hosting, messaging, customization and third-party services cost extra.</p>
  <p>A driver opens an assigned parcel, checks the expected cash and records the handover on a phone. An Enterprise picker can sign in to a separate task list for warehouse work. The server supplies assignments and makes the final decision on each update.</p>
  <h2>What the buyer receives</h2>
  <ul>
    <li><strong>Driver work</strong> — Sign in with a server-issued account, load assigned parcels, update delivery status and check the wallet. The server controls assignments and payment records.</li>
    <li><strong>At the door</strong> — Review the expected amount, enter actual cash, collect the code and capture both proof images with location. The branch handles any cash difference on the server.</li>
    <li><strong>Scan and check</strong> — Use the camera to read a waybill barcode or QR code. Check the decoded parcel before acting. Enterprise pickers can compare the item and bin with the assigned task and record shortages.</li>
    <li><strong>Connection loss</strong> — Pending delivery updates can queue on the device. Reconnect and check the server response before treating a parcel as delivered. An expired code, a reassignment or changed cash terms can require a fresh review.</li>
    <li><strong>Location and picking</strong> — Driver location sharing depends on disclosure, permission, connectivity and an active delivery. The customer map also needs server configuration. Enterprise picker accounts work with warehouse tasks. Lite driver accounts have no picking workflow.</li>
  </ul>
  <h2>Choose the right edition</h2>
  <ul>
    <li><strong>Enterprise 3.4.1 · $199</strong> — Self-hosted courier source with warehouse management (WMS), picker workflows, Flutter source and a separate embedded Shopify app project that needs its own runtime.</li>
    <li><strong>Express Lite 3.4.1 · $129</strong> — Self-hosted courier source with the driver API. The driver app is separate. Lite excludes WMS, picker workflows and the embedded Shopify project.</li>
    <li><strong>Flutter 1.2.1 · $49</strong> — Separate Android and iOS companion source, build 4. Requires a compatible Cheetah web installation. Enterprise already includes the source. With Lite, use the driver features only.</li>
  </ul>
  <h2>A successful handover</h2>
  <ul>
    <li><strong>Receiver OTP is mandatory, including COD</strong> — Every new delivery, prepaid or cash on delivery, needs the receiver’s six-digit code, a photo, signature and current GPS fix through a compatible driver client. Cash alone cannot close the parcel.</li>
    <li><strong>Email or phone</strong> — For email OTP, save the receiver’s correct email at booking and enable authenticated SMTP. Without a saved receiver email, a working SMS or WhatsApp route to the receiver’s international number is required. For SMS, verify the sender. For WhatsApp, confirm that the approved template permits OTP delivery. Confirm receipt at Out for Delivery.</li>
    <li><strong>Gift orders</strong> — WooCommerce and Shopify do not copy the buyer’s email to the receiver. Collect the shipping phone for a gift. Admin can correct the receiver email before dispatch. On the Merchant API send receiver_email with the first booking. CSV imports need a phone route or an individual email update.</li>
  </ul>
  <h2>Build and connect</h2>
  <ul>
    <li><strong>Build</strong> — Use a compatible Flutter SDK with Dart ^3.12.2 and the supplied lockfile. Set BASE_URL at build time to your own HTTPS Cheetah server. The placeholder cannot log in. Read SETUP.md and TESTING.md.</li>
    <li><strong>Platform work</strong> — Use the Android toolchain and your own release keystore. iOS builds need macOS, Xcode and your own signing and provisioning for device distribution. Configure Firebase for push and replace application IDs and branding.</li>
    <li><strong>First test</strong> — Create a staging driver and assign a test parcel in Admin. Verify login, permissions and server acceptance after reconnect. Use a separate Enterprise picker account for a pick task. The included Android demo is for evaluation. Test the buyer’s signed build on real devices before distribution.</li>
  </ul>
  <h2>Server requirements and costs</h2>
  <ul>
    <li><strong>Web host</strong> — Use HTTPS, 64-bit PHP 8.2 or newer supported 8.x for web and CLI, MySQLi with mysqlnd and MySQL 8 or MariaDB 10.6+ with InnoDB. Check installer extensions, including cURL, GD, mbstring and ZIP. Schedule cron.php every minute. Keep POD_STORAGE_DIR writable by the site user outside the public web root.</li>
    <li><strong>Site access</strong> — Give each team member the correct role. Test access to proof files and tracking before go-live. Retain location, recipient and payment records according to your local requirements.</li>
    <li><strong>Operating costs</strong> — The buyer provides hosting, backups, domain, accounts, credentials and any delivery, card, messaging, AI and app distribution charges. Confirm license and support terms at checkout. No hosted service or guaranteed activation is included.</li>
  </ul>
  <h2>Operating limits</h2>
  <ul>
    <li><strong>Payments</strong> — Stripe payouts are USD-only and require the buyer’s own Stripe account, eligible recipients and completed onboarding. Check provider status and fees. Keep the ledger in USD. JazzCash and EasyPaisa are manual records. Verify funds separately and account for withholding outside the payout calculation.</li>
    <li><strong>Routes and fleet</strong> — The web route planner orders stops by straight-line distance, with grouping when coordinates are missing. It uses no AI, live traffic or road-time prediction. Fleet stores maintenance, fuel and expiry records. It has no vehicle telematics. Location comes from permitted driver phones.</li>
    <li><strong>Testing limits</strong> — Local orders, simulated provider responses, virtual printing, Android emulator checks and iOS simulator startup cover selected flows. Real device and provider verification is pending. Test physical phones, background GPS, push, camera, printer and scanner, Stripe, external email, SMS, WhatsApp and your actual store before launch.</li>
  </ul>
  <p><a href="https://cheetah.creatsify.tech">Explore the Enterprise web demo</a>. Use sample data only. Demo restrictions can prevent saves and provider calls.</p>
  <h2>License pricing</h2>
  <p>Regular price — $49 USD. The seller specifies the product license and enters an item price. SellAnyCode reserves the right to change listing prices. Its public terms do not assign a separate extended price to one party. If an extended or commercial license is offered, its price will be determined at submission under the marketplace rules in force then.</p>
  <h2>What’s new · Flutter 1.2.1+4</h2>
  <ul>
    <li><strong>1 January 2027 · Device checks</strong> — The app reached sign-in on an iOS simulator and passed selected login and camera scanner checks on an Android emulator. Test real phones, location and notifications before rollout.</li>
    <li><strong>1 January 2027 · Delivery setup</strong> — The new buyer guides and listings explain which server to use, where to enter receiver contact and why COD still needs an OTP. The driver app is separate for Lite. Warehouse picking requires Enterprise.</li>
    <li><strong>31 December 2026 · Wallet and delivery proof</strong> — Drivers can check the cash amount at capture. Offline retries keep the original delivery evidence, and the app limits interaction while moving.</li>
  </ul>
  <h2>Companion server updates · Enterprise and Lite 3.4.1</h2>
  <ul>
    <li><strong>1 January 2027 · Receiver contact</strong> — WooCommerce 3.0.3 uses the shipping contact for gifts. The Merchant API saves receiver_email for OTP. Store orders still need the receiver’s own phone or an email added before dispatch.</li>
    <li><strong>31 December 2026 · Web controls</strong> — The web panels added input validation, revised AI provider models and clearer multilingual training. Assistant is the default. Agentic actions need approval cards. These features run on the server.</li>
  </ul>
  <h2>Earlier Flutter releases</h2>
  <ul>
    <li><strong>1.2.0+3 · 22 December 2026</strong> — Assignment refresh and queued delivery retries handle connection changes more carefully. Drivers can review COD and proof before syncing.</li>
    <li><strong>1.1.0+2 · 22 December 2026</strong> — Drivers can follow route stops. Location sharing is tied to active deliveries, and teams can configure branding for their own builds.</li>
  </ul>
  <h2>Buyer questions</h2>
  <p><strong>Can a warehouse manager create every record?</strong> Enterprise includes scoped receiving, inventory adjustments and fulfillment. Admin creates the purchase and sales orders. Lite has no warehouse portal.</p>
  <p><strong>How do I try the driver app?</strong> Use a compatible demo build pointed at the intended HTTPS site and a separately issued driver account. Web administrator credentials do not sign in as a driver. Verify camera and location permissions on a test phone.</p>
  <p><strong>Does a QR scan replace the delivery code?</strong> No. Scanning identifies a shipment. A receiver OTP is mandatory, including COD. Email requires the correct receiver email at booking and configured mail delivery. Otherwise arrange SMS or WhatsApp.</p>
  <p><strong>Will my thermal printer work?</strong> Virtual layouts were checked. Confirm printer width, margins, driver and barcode readability on your own hardware before rollout.</p>
  <p><strong>Can I access Admin in the demo?</strong> Access depends on the operator. Shared trials may restrict writes and provider calls. Use the sign-in page or request private reviewer access. Never enter real customer data.</p>
  <p><strong>What should I budget for changes?</strong> Separate hosting and provider charges from branding, migration and custom workflows. Estimate each change after agreeing on scope and acceptance tests. The license does not include custom development.</p>
</div>
```

## Feature and requirement fields

- **Features** — Driver work, At the door, Scan and check, Connection loss, Location and picking.
- **Requirements** — Use a compatible Flutter SDK with Dart ^3.12.2 and the supplied lockfile. Set BASE_URL at build time to your own HTTPS Cheetah server. The placeholder cannot log in. Read SETUP.md and TESTING.md.
- **First run** — Create a staging driver and assign a test parcel in Admin. Verify login, permissions and server acceptance after reconnect. Use a separate Enterprise picker account for a pick task. The included Android demo is for evaluation. Test the buyer’s signed build on real devices before distribution.
- **Buyer dependency** — Requires the Cheetah server and your own signed build.

## Seller file and review notes

- **File** — CheetahDriver-v1.2.1.zip with SETUP.md, testing and Firebase notes. The web server is a separate requirement.
- **Category** — Mobile source / Flutter / Business. Android and iOS targets. No store approval included.
- **Search terms** — Flutter, Dart, Android, iOS, delivery driver, proof of delivery, COD, GPS, offline sync, warehouse picking.
- **Demo** — https://cheetah.creatsify.tech is a web preview. Use sample data only. Demo mode restricts writes and external calls. Send any required staging access through the platform’s private reviewer channel.
- **Gallery** — Show sign-in, assignments, proof capture, pending sync and wallet. Label picker images Enterprise only. Identify emulator images and obscure locations, codes and personal data.
- **Reviewer walkthrough** — Build against a staging server, assign a driver and test a queued delivery after reconnect. Confirm the shipment once on the server. Check warehouse picking only with Enterprise.
- **Checkout** — Keep the $49 regular price. Confirm the channel’s current fees and license terms separately. No discount, fixed upgrade credit, free campaign or automatic renewal is authorized.
- **Final review** — Verify download, support policy, third-party notices, image rights, privacy terms and platform rules. Leave declarations and submission to the owner.

For SellAnyCode keep the buyer archive separate from the gallery and preview. Verify the regular and extended rights individually.
