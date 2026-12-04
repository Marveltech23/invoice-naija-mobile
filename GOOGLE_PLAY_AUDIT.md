# InvoiceNaija Mobile — Google Play Readiness Audit (v2)

**Audit date:** 2026-12-04
**Type:** Read-only. No code, config or backend was changed.
**Supersedes:** The Antigravity audit of the same date (v1). Its findings were re-checked against the code, and corrections are marked **[v1 correction]**.
**App ID:** `com.invoicenaija.invoicenaija_mobile` · `versionName 1.0.0` / `versionCode 1`
**Toolchain:** Flutter 3.47.0 · Dart 3.13.0 · AGP 9.1.0 · Kotlin 2.4.0 · `minSdk 24` · `targetSdk 36` · `compileSdk 36`

**Overall status: NOT READY.** There are 7 blockers. The largest is a **policy decision**: the in-app Paystack checkout breaks Google Play's Payments policy for a Nigerian audience.

---

## 0. State of earlier work (Antigravity)

| Phase | State on disk |
|---|---|
| Phase 1: Audit (`GOOGLE_PLAY_AUDIT.md` v1) | Done. Mostly accurate. Re-checked below. |
| Phase 2: Legal documents | **Not started on disk.** `docs/legal/` and `docs/google-play/` do not exist in either repo, and there are no draft legal files anywhere. Phase 2 restarts from zero. |
| Earlier feature commits (`5a5cdbc`, `30b0c4f`, `4211a29`) | Done: smart alerts, team RBAC, in-app Paystack checkout. |
| Untracked files | `GOOGLE_PLAY_AUDIT.md` and `ANTIGRAVITY_PROJECT_CONTEXT.md` are not committed. The repo has no git remote, so commits exist only locally. |

### Feature check (claimed vs. present in mobile code)

| Feature | Present | Where |
|---|---|---|
| Invoices | ✅ | `create_invoice_screen.dart`, `invoices_screen.dart`, `invoice_detail_screen.dart` |
| Quotations | ✅ | `create_quotation_screen.dart`, `quotations_screen.dart` |
| Receipts | ✅ | `receipts_screen.dart`, `receipt_detail_screen.dart` |
| Customers | ✅ | `customers_screen.dart`, `customer_detail_screen.dart` |
| Expenses | ✅ | `expenses_screen.dart` |
| Financial analytics | ✅ (dashboard only) | `dashboard_screen.dart` (revenue, net profit). The web app has a separate `/analytics` page; mobile does not. |
| Subscription plans | ✅ | `pricing_screen.dart`, `paystack_checkout_screen.dart` |
| Team and employee management | ✅ | `team_workspace_screen.dart`, `workspace_service.dart` |
| Admin messages / alerts | ✅ (not in your list) | `messages_screen.dart`, `admin_alert_banner_overlay.dart` |
| PDF generation and sharing | ✅ (not in your list) | `pdf_generator_service.dart` (`pdf`, `printing`, `share_plus`, `open_filex`) |

---

## 1. Already completed (verified PASS)

1. **Target API.** `targetSdk 36` meets the current rule: new apps and updates must target **Android 16 (API 36)** from **31 Aug 2026**. **[v1 correction]** v1 cited "API 35+". The bar is now 36, and the app already meets it.
2. **R8 minify and resource shrinking** are on for release, with ProGuard keep rules for the plugins (`android/app/build.gradle.kts`, `proguard-rules.pro`).
3. **Exported components.** Only `MainActivity` and `ProfileInstallReceiver` (protected by `DUMP`) are exported. Notification receivers and FileProviders are not.
4. **Notifications.** Declares `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED` and `VIBRATE`. No `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM`. Has a custom monochrome icon, `ic_stat_invoice.xml`.
5. **No server secrets in the client.** `lib/core/constants.dart` holds only the Supabase URL and the public anon/publishable key. That key is safe to ship *provided RLS is correct*; see §3.4. Paystack secret and service-role keys are only in the Vercel API.
6. **HTTPS only.** No cleartext traffic is enabled.
7. **Server-authoritative price at checkout.** `/api/initialize-payment` reads the price from `app_settings.pricing_config` or `subscription_plans` / `unit_packages`, and takes the user from the bearer token.
8. **DB entitlement lockdown.** The trigger `trg_protect_sensitive_user_columns` (`BEFORE UPDATE ON public.users`) blocks non-admin clients from changing `payment_units`, `role` and `pro_ends_at`. It is defined in the web repo's migrations. *Whether it is deployed to the live DB could not be verified (read-only).*
9. **Sign-out clears the local cache** (`SupabaseService.signOut` → `LocalCacheService.clearAll`).
10. **Hi-res icon source exists.** `assets/icons/app_icon.png` is 512×512, which suits the Play hi-res icon. Its alpha and padding still need checking.
11. **Tests.** v1 reports `flutter analyze` with 0 issues and 101/101 tests passing. This audit did not re-run them because it was read-only.

---

## 2. Incomplete

| # | Item | Status |
|---|---|---|
| 1 | Release signing (upload keystore, `key.properties`) | Missing. Release is signed with the **debug** key (`build.gradle.kts:42`). |
| 2 | Android App Bundle (`.aab`) | Never built. Only an APK exists. |
| 3 | Privacy Policy (public URL + in-app link) | Missing. No `/privacy` route in the web app and no link in login, signup or profile. |
| 4 | Terms and Conditions (public URL + in-app link + signup acceptance) | Missing. |
| 5 | In-app account deletion | Missing. `profile_screen.dart` has only **Log Out**. |
| 6 | Public account-deletion web page | Missing. |
| 7 | Google Play Billing | Not implemented. The app sells digital plans through Paystack. |
| 8 | Data Safety form answers | Not drafted. |
| 9 | Store listing text, feature graphic, screenshots | Not prepared. |
| 10 | Reviewer demo account and App Access instructions | Not prepared. |
| 11 | Content rating (IARC), target audience, ads, financial-features and government declarations | Not prepared. |
| 12 | Adaptive launcher icon and branded splash | Missing (polish). |
| 13 | `pubspec.yaml` description is still "A new Flutter project."; template TODOs remain in Gradle | Cleanup. |

---

## 3. What could prevent Google Play approval

### 3.1 BLOCKER: In-app Paystack sales of digital subscriptions and units
**Evidence:** `pricing_screen.dart` → `paystack_checkout_screen.dart` loads the Paystack checkout in a `WebView` to sell Pro and Business subscriptions and consumable "invoice units". `AppConstants.launchWebPricing()` also exists to open the web pricing page (currently unused).

**Policy, checked against official pages on 2026-12-04:**
- The Payments policy requires Play Billing for in-app digital features and subscriptions. It names "cloud software and services" and *financial management software* explicitly. The exceptions (physical goods, peer-to-peer, some gambling) do not cover InvoiceNaija.
- The policy also forbids leading users to other payment methods "via in-app webviews, buttons, links, messaging…" unless the developer is enrolled in an eligible regional program.
- **Alternative billing and external links are not available for Nigeria.** The *Billing choice program* covers UK and EEA (30 Jun 2026), Australia and Japan (30 Sep 2026), and the US under its existing programs. Google's fee rollout lists "Rest of World" for **30 Sep 2027**. Nigeria is not named anywhere.
- **Conclusion:** A Play build that keeps the Paystack checkout, or a "Buy on our website" button or link, will very likely be rejected, and repeated violations can lead to a developer account strike.

**Allowed paths for Nigerian users:**
- **Option A (recommended, and matches your goal of buying inside the app):** Use **Google Play Billing** for Android purchases.
  - Subscriptions: Pro and Business, monthly and yearly.
  - Consumable in-app products: unit packs. Units must be usable only inside the app, which they are.
  - Prices come from the Play Console product catalogue, not from code.
  - The server verifies each purchase through the Google Play Developer API and Real-time Developer Notifications (Pub/Sub) before granting the entitlement in Supabase.
  - Paystack stays on the web. A plan bought on the web can still be *recognised* in the app as long as the app never steers users to the web to pay.
- **Option B:** A "consumption-only" Android build with no purchase UI and no pricing or payment links. Users who reach a limit see a neutral message. This ships faster but conflicts with your stated goal.
- **Option C:** Keep Paystack for a separate APK distributed outside Play. This can be combined with A.

**Fee note:** The June 2026 announcement sets a 10% service fee on the first $1M of annual earnings and on auto-renewing subscriptions. That applies now in the US, EEA and UK. Nigeria moves to the new structure on 30 Sep 2027. Check the current Nigeria rate in Play Console.

### 3.2 BLOCKER: Release signed with the debug key
Play rejects uploads signed with a debug key. This needs an upload keystore, `key.properties` (both already git-ignored, which is correct), a release `signingConfig`, and enrolment in Play App Signing.

### 3.3 BLOCKER: Account deletion
Apps that let users create an account must:
- offer deletion **inside the app**;
- offer a **public web URL** where users can request deletion without the app; that URL is declared in the Data Safety form;
- disclose which data is deleted and which is retained.

**Nothing exists yet.** A **service-role server endpoint** is required, because `auth.users` cannot be deleted from the client. It also needs rules for workspace owners and staff, for active subscriptions, and for any financial records that must be kept (your decision; see §5).

### 3.4 BLOCKER: Privacy Policy and Terms
A public, non-PDF, non-geo-blocked Privacy Policy URL is required in Play Console, and the policy must also be linked inside the app. Neither exists. Terms should be accepted at signup (`signup_screen.dart`).

### 3.5 BLOCKER: Media permissions merged from `open_filex`
The merged release manifest contains `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO` and `READ_EXTERNAL_STORAGE` (≤32). These are subject to the Photo and Video Permissions policy, and the app has no core need for them. The app only opens PDFs it generated itself (in `invoice_detail_screen.dart`, `quotation_detail_screen.dart` and `receipt_detail_screen.dart`).

**Fix:** Remove them with `tools:node="remove"`, or replace `open_filex` with `share_plus` / `printing`.

### 3.6 BLOCKER: App access for reviewers
The app opens on a login wall, so Play reviewers need a working email and password demo account (no OTP) with sample data, a workspace, and at least one paid-plan state.

### 3.7 BLOCKER (conditional): Closed-testing requirement
If the Play developer account is a **personal** account created after 13 Nov 2023, you need a closed test with **at least 12 testers opted in for 14 consecutive days** before production access. Internal and open testing do not count. Third-party sources say **organisation** accounts (which need a D-U-N-S number) are exempt; check this in Play Console. Your company is MARVAB TECHNOLOGIES LTD, so an organisation account is likely the better fit.

### 3.8 HIGH (backend, web repo): Payment verification does not check the amount paid
`api/verify-payment.js` is **unauthenticated**. It verifies a Paystack reference and then calls `activateVerifiedPayment` (`api/_activate-payment.js`), which:
- grants units or plans using `metadata.type`, `metadata.units` and `metadata.plan`. If metadata is missing, it falls back to the **request body** (`fallbackType`, `fallbackUnits`, `fallbackUserId`);
- **never compares `amountNaira` with the expected price** for that plan or pack.

**Risk:** Paystack metadata can be set by whoever starts a transaction. A low-value payment made outside `/initialize-payment` could carry inflated `units` or `plan` metadata, or rely on the body fallback, and be credited in full.

**Fix (server-side):**
- Re-price from `pricing_config`.
- Reject any amount or currency mismatch.
- Require that the reference exists in your own `pending` transactions table created by `/initialize-payment`.
- Drop the body fallbacks.
- Require a bearer token whose user matches the transaction.

This matters for the web app regardless of the Play Billing decision.

### 3.9 MEDIUM: Local data at rest and backup
- `android:allowBackup` is not set, so it defaults to `true`, and there are no `dataExtractionRules`.
- `shared_preferences` stores cached invoices, customers, expenses, receipts and the profile in **plain text**.
- `supabase_flutter` stores the session (refresh token) in SharedPreferences by default.

**Fix:**
- Set `allowBackup="false"`, or add backup and data-extraction rules that exclude prefs.
- Consider an encrypted `LocalStorage` for the Supabase session (for example, one backed by `flutter_secure_storage`).

The Data Safety form must reflect whatever is decided.

### 3.10 LOW and MEDIUM items
- **Client-trusted signup values.** `SupabaseService.signUp` upserts `role: 'user_free', payment_units: 3` from the client. The protective trigger covers `UPDATE` only. Check that an `INSERT` policy or trigger stops a client inserting its own `users` row with arbitrary `payment_units` or `role`.
- **Fallback prices in code.** `PlatformPricing.defaults` hardcodes ₦3,000, ₦30,000 and so on as a fallback when price lookup fails. You asked for no hardcoded prices. With Play Billing, prices must come from `ProductDetails`, and these defaults should go.
- **Package visibility.** `<queries>` declares no `https` intent, which `url_launcher` needs for external links on API 30+.
- **Error logging.** `ErrorLoggerService` sends errors to `client_error_logs`. Declare this as diagnostics (crash logs) in Data Safety.
- **Polish.** No adaptive or monochrome launcher icon; the splash screen is the default.

---

## 4. Required code changes (none made yet)

| Area | File(s) | Change |
|---|---|---|
| Signing | `android/app/build.gradle.kts`, new `android/key.properties` (git-ignored) | Release `signingConfig` read from `key.properties`. |
| Permissions | `android/app/src/main/AndroidManifest.xml` | Remove the media and storage permissions; add `https` `<queries>`; set backup rules. |
| Billing | `pubspec.yaml` (`in_app_purchase`), `pricing_screen.dart`, new `play_billing_service.dart` | Play Billing for Android Play builds; remove the Paystack WebView and web-pricing links from the Play build. A build flavour or flag can keep Paystack in a non-Play APK. |
| Billing backend (web repo, needs your approval) | New `api/google-play-verify.js`, an RTDN webhook, Supabase tables | Verify purchase tokens with the Play Developer API, acknowledge purchases, grant entitlements, handle renewals, cancellations and refunds. |
| Deletion | `profile_screen.dart`, new service method, new `api/delete-account.js` | Confirmation flow, re-authentication, call the server to delete or anonymise, then sign out. |
| Legal links | `login_screen.dart`, `signup_screen.dart`, `profile_screen.dart`, `constants.dart` | Privacy and Terms links; Terms acceptance checkbox at signup. |
| Web pages (web repo, needs your approval) | `src/App.jsx` + new pages | `/privacy`, `/terms`, `/delete-account`. |
| Payment security (web repo) | `api/verify-payment.js`, `api/_activate-payment.js` | Fixes listed in §3.8. |
| Session storage | `main.dart` | Optional secure storage for the Supabase session. |
| Metadata | `pubspec.yaml` | Real description; version policy. |
| Polish | `res/mipmap-anydpi-v26/`, `launch_background.xml` | Adaptive icon; branded splash. |

---

## 5. Information I need from you (I will not invent it)

> **Update 2026-12-04:** most items below are answered. See **§5b** for the decisions and what is still open.

**Legal and business**
1. ✅ **Received 2026-12-04 from CAC documents:** MARVAB TECHNOLOGIES LTD, CAC No. 8591876, private company limited by shares. Now in the drafts.
2. ✅ **Received:** registered office at 658/659, Arab Road, Kubwa, FCT, Nigeria. Now in the drafts.
3. **Support email**, a **privacy / data-protection contact email**, and an optional phone or WhatsApp number. ⚠️ An email appears on the CAC report. It has **not** been used yet: confirm whether to publish it, or provide dedicated addresses.
4. Whether you have a **Data Protection Officer** or are registered with the **NDPC** under the Nigeria Data Protection Act 2023, and the details if so.
5. Governing law and venue (for example, Nigeria and a named state), and the minimum user age (for example, 18+).
6. **Refund and cancellation policy** for subscriptions and units.
7. Third parties to name as processors: Supabase (and its hosting region), Vercel, Paystack, Google. Are any other analytics or email providers in use?

**Deletion and retention**

8. When a user deletes their account:
   - Should their invoices, receipts and customers be **hard-deleted**, or **retained or anonymised**, and for how long (tax or audit reasons)?
   - What happens when a **workspace owner** has staff? Are staff removed, or is ownership transferred?
   - What happens to an **active paid plan**? (For Play subscriptions, the user must also cancel in Play. The app should say so.)
   - Should a **grace period** apply (for example, 30 days), or should deletion be immediate?

**Billing**

9. **Choose Option A, B or C** (§3.1). If A: confirm the Play product IDs, and whether web plans bought through Paystack should be honoured in the app (recommended).
10. A **Google Play merchant / payments profile** is required for Option A. Is one set up?

**Play Console**

11. Is the developer account **personal or organisation**? Is it already created?
12. Do you already have an **upload keystore** for this package ID? If not, may I generate one locally? You would store and back it up yourself.
13. A **dedicated reviewer demo account** (email and password) with sample data. You create it; I will write the instructions.

---

## 5b. Owner decisions (2026-12-04)

| # | Topic | Decision |
|---|---|---|
| D1 | Billing | **A + C.** Google Play Billing in the Play build for Pro, Business and unit packs. A separate Paystack-enabled APK distributed outside Play. |
| D2 | Web purchases | **Honoured in the app.** One account, one entitlement. The Play app never points users to the website to pay. |
| D3 | Play developer account | **Personal, already exists** |
| D4 | Upload keystore | **Generate a new one** in Phase 3. The owner sets the passwords and keeps a backup; enrol in Play App Signing. |
| D5 | Public emails | **New addresses on `invoicenaijaapp.com`** (support, privacy). Exact addresses still to come. The CAC email is not used. |
| D6 | Deletion | **Full deletion.** Only payment records kept, for **6 years**. Deletion within **30 days**; error logs **90 days**; backups **30 days**. |
| D7 | Workspace owner with staff | **Deletion blocked** until the staff are removed |
| D8 | Age and courts | **18+**; Nigerian law; **FCT Abuja** courts |
| D9 | Refunds | **None, except where the law requires**; cancel anytime; Google Play refund rules also apply |
| D10 | NDPC / DPO | **Neither yet.** Owner to get advice on whether registration applies. |
| D11 | Publishing entity | **Launch on the personal account, then transfer the app to an organisation account for MARVAB later** (option iii) |

### Consequences that need attention (raised, not decided)

1. **Personal account vs. company in the legal documents (D3).**
   - The Privacy Policy and Terms name **MARVAB TECHNOLOGIES LTD**, but a personal account publishes under an individual's verified identity. Google requires the privacy policy to identify the same entity the store listing shows as developer, so a mismatch can cause a policy rejection.
   - With a personal account, Play Billing income is paid to the individual's payments profile, not to the company. That is an accounting and tax question for you.
   - **Options:**
     - (i) Create an **organisation account** for MARVAB (needs a D-U-N-S number) and publish there. This also removes the 12-tester rule.
     - (ii) Publish from the personal account and change the legal documents to name the individual as the developer, with MARVAB as the operator. This needs legal advice.
     - (iii) Launch on the personal account, then transfer the app to an organisation account later. Google supports app transfers.
   - **Decided (D11): option (iii).** What that means for launch:
     - The legal drafts now state that the Play app is published under the developer name `[[PLAY_DEVELOPER_NAME]]` on behalf of MARVAB TECHNOLOGIES LTD. Fill this in with the **exact developer name shown in Play Console**, so the Privacy Policy, deletion page and store listing all name the same entity. A lawyer should confirm the wording and whether MARVAB or the individual is the data controller during this period.
     - Until the transfer, Play Billing revenue goes to the personal payments profile. Agree the accounting and tax treatment with your accountant.
     - The 14-day, 12-tester closed test still applies (consequence 2).
   - **At transfer time:**
     - create and verify a MARVAB organisation account (needs a D-U-N-S number), then transfer the app through Google's app-transfer process;
     - remove the "on behalf of" wording from the legal documents and update the store listing contact details;
     - check that subscriptions, Play App Signing and the merchant profile carry over as Google's transfer documentation describes.
2. **Closed-testing rule (D3).** A personal account created after 13 Nov 2023 needs a **closed test with at least 12 testers opted in for 14 consecutive days** before production access. Plan for 15–20 testers to allow for dropouts.
3. **Two Android builds (D1).**
   - Play App Signing re-signs the Play build with Google's key, so a sideloaded APK signed with the upload key cannot update a Play install, and the reverse also fails.
   - **Recommendation for Phase 3:** a build flavour with a different `applicationId` for the APK (e.g. `com.invoicenaija.invoicenaija_mobile.direct`). Paystack code and the WebView are compiled **only** into that flavour.
   - The Play listing and app must not link to or promote the APK.
4. **Merchant availability.** Selling through Play Billing needs a Play payments (merchant) profile, and payout to a Nigerian account must be supported. Check this in Play Console under **Monetisation setup** before Phase 5.
5. **Staff-member deletion (D6).** Still to confirm: records a staff member created stay in the owner's workspace, with their name removed.

### Still needed from you
- The exact support and privacy email addresses, once created.
- The Supabase project region.
- Whether to publish a support phone or WhatsApp number.
- The exact **developer name** shown on your personal Play Console account (for `[[PLAY_DEVELOPER_NAME]]`).
- Confirmation of consequence 5 (staff-member deletion).
- Reviewer demo account details, at Phase 7.

---

## 5c. Phase 3 results: Android release preparation (2026-12-04)

Approved plan: owner chose keytool for the upload key, a private copy for the OPEN button, and the rest as proposed. Nothing was pushed or deployed. Supabase, migrations and payment code were not touched.

### Changes

| Area | Change | Files |
|---|---|---|
| Signing | Release builds read `android/key.properties` (git-ignored). **Debug-key fallback removed**: with no key file, release builds are unsigned and Gradle prints a warning. A template with no secrets is provided. | `android/app/build.gradle.kts`, `android/key.properties.example` |
| Flavours | `play` keeps `com.invoicenaija.invoicenaija_mobile`. `direct` is `com.invoicenaija.invoicenaija_mobile.direct`. `default-flavor: play` keeps plain `flutter run` / `flutter build` working. | `build.gradle.kts`, `pubspec.yaml` |
| Target API | `targetSdk = 36` pinned explicitly (it was `flutter.targetSdkVersion`) | `build.gradle.kts` |
| Permissions | `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO` and `READ_EXTERNAL_STORAGE` removed with `tools:node="remove"` | `AndroidManifest.xml` |
| OPEN button | The "OPEN" action after saving a PDF or PNG now opens a private cache copy through `PdfGeneratorService.openSavedFile`, so no storage permission is needed. Saving to Download is unchanged. | `pdf_generator_service.dart`, `invoice_detail_screen.dart`, `quotation_detail_screen.dart`, `receipt_detail_screen.dart` |
| Backup | `allowBackup="false"`. `dataExtractionRules` exclude all data from cloud backup **and** device-to-device transfer (Android 12+); `fullBackupContent` excludes all data (Android 11 and below). | `AndroidManifest.xml`, `res/xml/data_extraction_rules.xml`, `res/xml/backup_rules.xml` |
| Package visibility | `<queries>` added for `VIEW https` and `VIEW tel`, used by `url_launcher` | `AndroidManifest.xml` |
| Metadata | Real `pubspec.yaml` description. Template TODO comments removed. App ID, name "InvoiceNaija" and version `1.0.0+1` unchanged. | `pubspec.yaml`, `build.gradle.kts` |

### Verification (actually run)

| Check | Result |
|---|---|
| `flutter analyze` | ✅ No issues |
| `flutter test` | ✅ 101 / 101 passed |
| `flutter build appbundle --release --flavor play` | ✅ `app-play-release.aab` (64.3 MB) |
| `flutter build apk --release --flavor direct` | ✅ `app-direct-release.apk` (67.9 MB) |
| `flutter build apk --debug` with no flavour given | ✅ Built `assemblePlayDebug` (default flavour works) |
| Merged release manifest, both flavours | ✅ Only `INTERNET`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `VIBRATE` and the system `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. `allowBackup=false`, extraction and backup rules present, `targetSdk 36`, `minSdk 24`, `versionCode 1`. App IDs correct per flavour. |
| Release signing | ⚠️ **Unsigned, as expected.** No upload key exists yet. `apksigner verify` reports "DOES NOT VERIFY / Missing META-INF/MANIFEST.MF" for the APK, and `jarsigner` reports "no manifest" for the AAB. Neither is debug-signed any more. |

### Not verified, or still open
- **Upload key:** to be created by the owner with `keytool`, then `android/key.properties` filled in locally. After that, re-run both release builds and check the certificate fingerprint with `keytool -printcert -jarfile` (shows the fingerprint only, no secrets).
- **OPEN button on a real device:** not tested on a device or emulator. The logic follows the `open_filex` 5.0.0 source: files in app-private storage need no permission, and the app can read files it created itself in Download on Android 11+. Test on Android 11, 12 and 13+ before release.
- **The `play` build still contains the Paystack checkout.** Removing it from the `play` flavour is Phase 5. **Do not upload the `play` build before Phase 5.**
- **Debug builds use the production Supabase project**, because no development project exists. The payment callback also accepts `*.vercel.app` hosts. Review both in Phase 5.
- **Deferred to the store-assets phase:** adaptive launcher icon (foreground, background, monochrome) and a branded splash screen.
- **Backup trade-off accepted:** after moving to a new phone, users must sign in again and turn notifications back on if they had changed that setting. Business data comes back from the server.

---

## 5a. Phase 2 progress (2026-12-04): drafts written, no code changed

| File | Status |
|---|---|
| `docs/legal/README.md` | Placeholder index and open decisions |
| `docs/legal/privacy-policy.md` | Draft, NDPA-oriented, based on actual data flows |
| `docs/legal/terms-and-conditions.md` | Draft |
| `docs/legal/account-deletion.md` | Public page copy plus Phase 4 build specification |
| `docs/google-play/data-safety.md` | Draft answers for each data type |
| `docs/google-play/permissions.md` | Justifications; permissions to remove |
| `docs/google-play/app-access.md` | Reviewer account setup and instructions |
| `docs/google-play/app-content-declarations.md` | Ads, IARC, audience, financial features, category, countries |
| `docs/google-play/store-listing.md` | Title, short and full description, release notes |
| `docs/google-play/graphics-spec.md` | Icon, feature graphic, screenshot specs and shot list |

**Still open from Phase 2:**
- Fill in the `[[PLACEHOLDERS]]` (§5).
- Choose the billing and retention options.
- Have the documents reviewed by a lawyer.
- Publish `/privacy`, `/terms` and `/delete-account` on the website (Phase 6, web repo).
- The PDF generator (`pdf_generator_service.dart`) has no watermark code, so the "remove the watermark" claim in the store listing needs checking.

---

## 6. Recommended next phase

**Phase 2 (restart): Legal documents and Play Console declarations, as drafts only.**
1. Draft `docs/legal/privacy-policy.md`, `terms-and-conditions.md` and `account-deletion.md` from the data flows found in this audit. Your details from §5 go in as placeholders until you supply them.
2. Draft `docs/google-play/data-safety.md`, `permissions.md`, `app-access.md`, `content-rating.md`, `store-listing.md` and `graphics-spec.md`.

This phase needs no code changes, so it can start now while you decide on billing.

**Proposed order after that** (each step waits for your approval):
- **Phase 3.** Android hardening: signing, removing the permissions, backup rules, `<queries>`, metadata. Then build an AAB.
- **Phase 4.** In-app account deletion plus the server endpoint and web deletion page.
- **Phase 5.** Billing per your Option A/B/C decision, plus the payment-verification fixes in §3.8.
- **Phase 6.** Legal links in the app, the signup Terms checkbox, and the web `/privacy` and `/terms` pages.
- **Phase 7.** Store assets, closed testing, then submission.

**Do first regardless:** the §3.8 payment-verification fix protects your live web revenue today.

---

## Sources (official, checked 2026-12-04)
- Payments policy: https://support.google.com/googleplay/android-developer/answer/9858738
- Billing choice program (regions): https://support.google.com/googleplay/android-developer/answer/17161464
- Service fee changes and rollout: https://support.google.com/googleplay/android-developer/answer/16954621
- Expanded billing choice (Jun 2026): https://android-developers.googleblog.com/2026/06/play-expanded-billing.html
- Target API requirements: https://support.google.com/googleplay/android-developer/answer/11926878 · https://developer.android.com/google/play/requirements/target-sdk
- Testing requirement for new personal accounts: https://support.google.com/googleplay/android-developer/answer/14151465
