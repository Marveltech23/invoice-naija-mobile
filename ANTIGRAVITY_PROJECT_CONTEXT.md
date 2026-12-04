# ANTIGRAVITY PROJECT CONTEXT — InvoiceNaija Mobile (Flutter)

**Last Updated:** 2026-12-04  
**Backend API Base:** `https://www.invoicenaijaapp.com`  
**Sibling Web Repo:** `/Users/book/Desktop/software/invoice-naija`

---

## 1. Architecture & Stack
- **Framework:** Flutter 3.47.0 / Dart 3.13.0 (`supabase_flutter`, `webview_flutter`, `http`, `shared_preferences`, `flutter_local_notifications`, `timezone`, `pdf`, `printing`, `share_plus`, `google_fonts`).
- **Git Status:** Local commits on `main` (no git remote configured). Latest commit: `4211a29`.
- **Release APK Output:** `build/app/outputs/flutter-apk/app-release.apk` (`67.9 MB`).

## 2. Key Services & Models
- `lib/models/workspace_team.dart`: All 21 canonical permission getters (`WorkspaceSummary`), ownership-scoped `canEdit*` helpers, `raw_token`/metadata key stripping, `OversightScope` (`consolidated`, `ownerOnly`, `member`).
- `lib/models/user_profile.dart`: `UserProfile` entitlement & plan tier getters (`isUnlimited`, `isProActive`, `isPayAsYouGo`, `isStarter`, `isPlanFinished`, `shouldShowUpgradeBanner`).
- `lib/services/workspace_service.dart`: Unified 4-step workspace resolution, `cacheEpoch` race guard, `oversightScopeNotifier`, `getActiveFilterableMembers`, `consolidateWorkspace`, strict `user_id` ownership checks.
- `lib/services/supabase_service.dart`: Strict `business_profile_id` & `created_by` scoping, `matchesOversightScope`, service-level RBAC guards (`WorkspaceValidationException`), quotation `cost_price` stripping for restricted roles, double-year receipt numbering fix.
- `lib/services/paystack_service.dart`: `fetchPlatformPricing`, `initializeCheckout` (`/api/initialize-payment`), `verifyAndActivatePayment` (`/api/verify-payment`), `autoReconcilePendingPayments` (`/api/auto-reconcile-payments`), `refreshEntitlementCachesAfterPayment`.
- `lib/services/notification_service.dart`: Local smart due/overdue alerts, weekly briefing, monthly summary, quotation expiry alerts, subscription expiry countdown (`3d, 2d, 1d, expiry + ongoing`).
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

## 5. Outstanding / Known Items
- No git remote configured on `invoicenaija_mobile` (commits remain local on `main`).

## 6. Next Planned Task
- Await owner's next phase instruction.
