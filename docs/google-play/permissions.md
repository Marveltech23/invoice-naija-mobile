# Android permissions and justifications (DRAFT)

Source: the merged release manifest (`build/app/intermediates/merged_manifests/release/.../AndroidManifest.xml`) and `android/app/src/main/AndroidManifest.xml`, checked 2026-12-04.

## Current permissions

| Permission | Origin | Needed? | User-facing justification |
|---|---|---|---|
| `INTERNET` | App manifest | **Yes** | Syncs your invoices, customers and business data with your InvoiceNaija account. |
| `POST_NOTIFICATIONS` (runtime, Android 13+) | App manifest | **Yes** | Shows invoice due and overdue reminders, quotation expiry alerts, weekly and monthly summaries, and plan expiry reminders. Optional: the app works if declined. |
| `RECEIVE_BOOT_COMPLETED` | App manifest / `flutter_local_notifications` | **Yes** | Restores scheduled invoice reminders after the phone restarts. |
| `VIBRATE` | App manifest | **Yes** | Vibrates when reminder notifications arrive. |
| `…DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | AndroidX (automatic) | Yes (system) | Internal; not shown to users. |
| `READ_MEDIA_IMAGES` | `open_filex` plugin | **No — remove (Phase 3)** | Not used. The app opens only PDFs it generated itself in private storage. |
| `READ_MEDIA_VIDEO` | `open_filex` | **No — remove** | Not used. |
| `READ_MEDIA_AUDIO` | `open_filex` | **No — remove** | Not used. |
| `READ_EXTERNAL_STORAGE` (≤ API 32) | `open_filex` | **No — remove** | Not used. |

Keeping the `READ_MEDIA_*` permissions would trigger the **Photo and Video Permissions** declaration in Play Console. InvoiceNaija does not qualify for it, because broad media access is not core to the app. Removing them avoids the declaration entirely.

## Expected after Phase 3 and 5

| Permission | Notes |
|---|---|
| `com.android.vending.BILLING` | Added automatically by the Play Billing Library if Option A is chosen. Needs no declaration form. |

## Not used (no declaration needed)

Location, camera, microphone, contacts, SMS, call log, `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`, `QUERY_ALL_PACKAGES`, `MANAGE_EXTERNAL_STORAGE`, accessibility services, foreground services.

**Exact alarms:** the app does not declare exact-alarm permissions, so the Play Console "Exact alarm" declaration is not required. Keep it that way: reminders must not depend on exact alarms.
