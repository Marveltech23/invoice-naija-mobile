# ANTIGRAVITY PROJECT CONTEXT — InvoiceNaija Mobile (Flutter)

**Last Updated:** 2026-12-08  
**Backend API Base:** `https://www.invoicenaijaapp.com`  
**Sibling Web Repo:** `/Users/book/Desktop/software/invoice-naija`
**Legal Entity:** `MARVAB TECHNOLOGIES LTD` (`CAC Registration No. 8591876`, `658/659, Arab Road, Kubwa, FCT, Nigeria`)

---

## 1. Architecture & Stack
- **Framework:** Flutter 3.47.0 / Dart 3.13.0 (`supabase_flutter`, `firebase_core`, `firebase_messaging`, `webview_flutter`, `http`, `shared_preferences`, `flutter_local_notifications`, `timezone`, `pdf`, `printing`, `share_plus`, `google_fonts`).
- **Git Status:** Local commits on `main` (prior Google Play / legal baseline commit `7efeba2`).
- **Release APK Output:** `build/app/outputs/flutter-apk/app-release.apk` (`67.9 MB`).

## 2. Key Services & Models
- `lib/models/workspace_team.dart`: All 21 canonical permission getters (`WorkspaceSummary`), ownership-scoped `canEdit*` helpers, `raw_token`/metadata key stripping, `OversightScope` (`consolidated`, `ownerOnly`, `member`).
- `lib/models/user_profile.dart`: `UserProfile` entitlement & plan tier getters (`isUnlimited`, `isProActive`, `isPayAsYouGo`, `isStarter`, `isPlanFinished`, `shouldShowUpgradeBanner`).
- `lib/services/workspace_service.dart`: Unified 4-step workspace resolution, `cacheEpoch` race guard, `oversightScopeNotifier`, `getActiveFilterableMembers`, `consolidateWorkspace`, strict `user_id` ownership checks.
- `lib/services/supabase_service.dart`: Strict `business_profile_id` & `created_by` scoping, `matchesOversightScope`, service-level RBAC guards (`WorkspaceValidationException`), quotation `cost_price` stripping for restricted roles, double-year receipt numbering fix.
- `lib/services/paystack_service.dart`: `fetchPlatformPricing`, `initializeCheckout` (`/api/initialize-payment`), `verifyAndActivatePayment` (`/api/verify-payment`), `autoReconcilePendingPayments` (`/api/auto-reconcile-payments`), `refreshEntitlementCachesAfterPayment`.
- `lib/services/notification_service.dart`: Local smart due/overdue alerts, weekly briefing, monthly summary, quotation expiry alerts, subscription expiry countdown (`3d, 2d, 1d, expiry + ongoing`), and `invoicenaija_push_alerts` FCM foreground/background display helper.
- `lib/services/push_notification_service.dart`: Firebase Cloud Messaging setup with `@pragma('vm:entry-point')` `firebaseMessagingBackgroundHandler` (`on_termination` support), foreground local banner, background/cold-start tap payload routing, and `user_push_tokens` Supabase sync/sign-out cleanup.
- `lib/services/app_refresh_service.dart` & `lib/services/local_cache_service.dart`.

## 3. Key Billing & Oversight Screens/Widgets
- `lib/screens/pricing_screen.dart`: In-app **Plans & Billing** (dynamic pricing, Monthly/Annual toggle, Pro Unlimited, Business Workspace, PAYG units, Paystack checkout trigger, pending payment sync).
- `lib/screens/paystack_checkout_screen.dart`: In-app `webview_flutter` Paystack checkout with callback interception & manual verify button.
- `lib/widgets/plan_upgrade_dialog.dart`: Routes directly to `PricingScreen`.
- `lib/widgets/owner_oversight_filter_bar.dart`: Synced Owner Oversight chip filter + `Consolidate` bar across `DashboardScreen`, `InvoicesScreen`, `QuotationsScreen`, `ExpensesScreen`, plus member jump sheet in `TeamWorkspaceScreen`.

## 4. Completed Phases
1. **Production Cleanup + Local Smart Alerts + Subscription Expiry Reminders** (`5a5cdbc`).
2. **Team Workspace Parity, RBAC, Cache Safety & Owner Oversight Filtering** (`30b0c4f`).
3. **Direct In-App Paystack Checkout & Dynamic Plans & Billing** (`4211a29`) — `101 / 101` tests passing, `0` analyzer issues, release APK built.
4. **Google Play Phase 1 Audit & Play Store Drafts** (`7efeba2`) — `GOOGLE_PLAY_AUDIT.md`, `docs/google-play/*`, and initial legal Markdown drafts (`privacy-policy.md`, `terms-and-conditions.md`, `account-deletion.md`, `README.md`) with confirmed CAC entity (`MARVAB TECHNOLOGIES LTD`, `8591876`).
5. **Google Play Phase 2 Legal Documents & Live Unlisted Legal Pages (`/privacy`, `/terms`, `/delete-account`)**:
   - Filled confirmed owner details across all 6 legal `.md`/`.html` files (`Marvity23@gmail.com`, Play developer `PLENTYVIBES TECHNOLOGIES LIMITED`, Supabase region `West EU (Ireland) eu-west-1`, effective date `7 December 2026`) and deployed unlisted `/privacy`, `/terms`, `/delete-account` static pages + `api/delete-account.js` + §3.8 payment verification hardening on `invoice-naija`.
   - Updated `lib/services/paystack_service.dart` (`verifyAndActivatePayment`) to send Supabase Bearer JWT (`6/6` `paystack_payment_test.dart` passing).

6. **Mobile Phase 4: In-App Account Deletion & Legal Links**:
   - Added legal URLs + `launchExternalUrl` in `lib/core/constants.dart` and shared `lib/widgets/legal_links_row.dart`.
   - Added `SupabaseService.deleteOwnAccount` (`AccountDeletionException`) in `lib/services/supabase_service.dart` with password re-authentication, active-staff `409` handling, local notification cancellation, and cache/session clear.
   - Added `LegalLinksRow` to `LoginScreen`, required 18+ Terms & Privacy checkbox + links to `SignupScreen`, and `Legal & Privacy` card + destructive `Delete Account` confirmation flow in `ProfileScreen`.
   - Verified `flutter analyze` (`0` issues) and full `flutter test` (`105 / 105` tests passing including `account_deletion_test.dart` and `overflow_layout_test.dart`).

7. **Mobile Phase 5: Play vs Direct Flavour Billing Isolation (Option B Play-Ready Launch + Direct Paystack Preserved)**:
   - Added `AppConstants.allowsDirectPaystack` (`appFlavor == 'direct'` or `ENABLE_PAYSTACK=true`) in `lib/core/constants.dart`.
   - Play flavour (`play`): removes all Paystack checkout triggers, `PricingScreen` navigation, Paystack copy, and external `invoicenaijaapp.com` renewal steering across `ProfileScreen`, `DashboardScreen`, `TeamWorkspaceScreen`, `MainNavigationScreen`, `PlanUpgradeDialog`, `UserProfile`, `ErrorLoggerService`, and `InvoiceNotificationService`, while honoring all active web/admin plans and adding `Refresh Account Plan` / `Refresh Workspace Plan`.
   - Direct flavour (`direct`): retains the complete in-app Paystack checkout (`PricingScreen` + `PaystackCheckoutScreen`).

8. **Mobile Phase 6: Forgot Password, 6-Digit Email OTP + Resend, & Complete Password Visibility Toggles**:
   - Created `lib/screens/forgot_password_screen.dart` (2-step email -> 6-digit OTP + 60s Resend cooldown + New/Confirm password visibility toggles) and wired `Forgot password?` in `lib/screens/login_screen.dart` (with responsive `Wrap` for 320px).
   - Added password visibility eye toggles to `Password` and `Confirm Password` + in-screen 6-digit email verification OTP & 60s Resend step in `lib/screens/signup_screen.dart`.
   - Added `sendPasswordResetOtp`, `verifyRecoveryOtpAndSetPassword`, `resendSignupOtp`, `verifySignupOtp`, and shared `_ensurePublicUserRow` in `lib/services/supabase_service.dart`, plus OTP error allowlisting in `lib/services/error_logger_service.dart` and `Resend` in `docs/legal/privacy-policy.{md,html}`.
   - Verified `flutter analyze` (`0` issues) and full `flutter test` (`113 / 113` tests passing including `auth_otp_and_visibility_test.dart` and `overflow_layout_test.dart`).

9. **Mobile Phase 7: Remote Push Notifications with `on_termination` Support (FCM):**
   - Added `firebase_core: ^5.2.0` & `firebase_messaging: ^17.1.0`, configured `com.google.gms.google-services:4.4.2` in `android/settings.gradle.kts` & `android/app/build.gradle.kts`, placed `android/app/src/play/google-services.json` (project `invoicenaija-9c7e7`), skipped `processDirect*GoogleServices` cleanly when `src/direct/google-services.json` is absent, added FCM `<meta-data>` defaults (`ic_stat_invoice`, `invoicenaija_push_alerts`) in `AndroidManifest.xml`, and ProGuard rules in `android/app/proguard-rules.pro`.
   - Created `lib/services/push_notification_service.dart` (`firebaseMessagingBackgroundHandler` for killed/terminated data-only delivery, foreground display via `InvoiceNotificationService.showRemoteNotification`, `onMessageOpenedApp` & `getInitialMessage` routing via `tappedPayload`, and automatic `user_push_tokens` sync/cleanup in `lib/main.dart` & `lib/services/supabase_service.dart`).
   - Updated `docs/legal/privacy-policy.{md,html}` and `docs/google-play/data-safety.md` for Firebase Cloud Messaging (`Device or other IDs`).
   - Bumped `pubspec.yaml` to `1.0.0+3` (`versionCode 3`) and verified `flutter analyze` (`0` issues) and `flutter test` (`124 / 124` passing including `push_notification_service_test.dart` & one-time welcome push guard).

10. **Shorebird OTA Code Push (`1.0.0+3`):**
    - Installed Shorebird CLI `1.6.155` (`~/.shorebird/bin`), ran `shorebird init`, and pinned `flutter_version: 3.47.0` in `shorebird.yaml` (`play`: `8aaf31e2-4c26-443f-9e1e-79c31c5c6db8`, `direct`: `79dc5a8f-bde5-4f34-8bfe-1c717a2a6d84`).
    - Published Shorebird releases for `1.0.0+3`: `shorebird release android --flavor play` (`build/app/outputs/bundle/playRelease/app-play-release.aab`, `56M`) and `shorebird release android --flavor direct --artifact apk` (`build/app/outputs/flutter-apk/app-direct-release.apk`, `72M`).
    - **Mobile Phase 8 (`source_platform: 'mobile'` Attribution + OTA Patch 1):** Updated `lib/services/supabase_service.dart` (`_sourcePlatform = 'mobile'` + `_insertWithOptionalColumns`) across `createInvoice`, `createQuotation`, `createExpense`, and `createReceiptForInvoice` so newly created mobile documents record `source_platform: 'mobile'`. Verified `flutter analyze` (`0` issues) and `flutter test` (`124 / 124` passing), and shipped Shorebird OTA **Patch 1** on `1.0.0+3` (`play` & `direct`, `Stable` track).
    - **Mobile Phase 9 (WhatsApp Invoice Assistant UI):** Created `lib/services/whatsapp_service.dart` and `lib/screens/whatsapp_assistant_screen.dart` (linking `LINK <code>`, `wa.me` launch, `Ask Each Time` / `PDF Document` / `Image (PNG)` preference selector, quick voice/text command guide) and surfaced it in `lib/screens/dashboard_screen.dart` (`WhatsApp Bot` quick action) and `lib/screens/profile_screen.dart`, covered by `test/whatsapp_assistant_test.dart`.

## 5. Outstanding / Known Items
- Supabase migrations (`add_user_push_tokens.sql`, `account_deletion_retention_support.sql`, `add_source_platform_tracking.sql`, `add_whatsapp_agent.sql`) active on backend.
- Supabase migrations (`add_user_push_tokens.sql` & `account_deletion_retention_support.sql`) and Vercel `FIREBASE_SERVICE_ACCOUNT_JSON` + redeploy confirmed completed by owner; optional `add_welcome_push_tracking.sql` adds `users.welcome_push_sent_at`.
- Before uploading Shorebird-enabled `app-play-release.aab` (`1.0.0+3`, `versionCode 3`) to Google Play Console, update Play Console Data Safety (`Device or other IDs` → `Collected`) and optionally register `com.invoicenaija.invoicenaija_mobile.direct` in Firebase Console if `direct` builds also need remote push.
- `data-retention-policy.md` still has `[[OWNER TO CONFIRM: confirm final staff attribution anonymisation wording with legal review]]`.

## 6. Next Planned Task
- Update Play Console Data Safety (`Device or other IDs`), then upload Shorebird-enabled `build/app/outputs/bundle/playRelease/app-play-release.aab` (`1.0.0+3`, `versionCode 3`) to Google Play Console; test OTA patching using `shorebird preview --flavor play --release-version 1.0.0+3` and `shorebird patch --platforms=android --flavor=play --release-version=1.0.0+3`.
