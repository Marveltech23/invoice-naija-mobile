# Play Console — Data Safety form answers (DRAFT)

Based on the mobile code as of commit `4211a29` (2026-12-04). **Re-check after Phases 3–5.** Removing `open_filex` media permissions, adding Play Billing or changing the error logger changes these answers. The answers must also match the Privacy Policy.

## Section 1 — Data collection and security

| Question | Answer | Basis |
|---|---|---|
| Does your app collect or share any of the required user data types? | **Yes** | Account, business and diagnostic data are sent to Supabase |
| Is all user data encrypted in transit? | **Yes** | All traffic uses HTTPS (Supabase, `invoicenaijaapp.com`, Paystack); cleartext is not enabled |
| Do you provide a way for users to request that their data is deleted? | **Yes**, *only after Phase 4 is built* | In-app deletion plus the web URL `https://www.invoicenaijaapp.com/delete-account` |

"Collected" means sent off the device. Data that only stays on the device, such as the local cache, does not count.

"Shared" excludes transfers to **service providers** acting on your behalf (Supabase, Vercel, Paystack). Google's definition puts those under "collected", not "shared". → **Shared = No** for every type below.

## Section 2 — Data types

| Data type (Play category) | Collected | Optional? | Purposes | Notes |
|---|---|---|---|---|
| **Personal info → Name** | Yes | Optional | App functionality, Account management | User and business name |
| **Personal info → Email address** | Yes | **Required** | App functionality, Account management, Developer communications | Login; also in error logs |
| **Personal info → Phone number** | Yes | Optional | App functionality | Business phone, printed on invoices |
| **Personal info → Address** | Yes | Optional | App functionality | Business address |
| **Personal info → Other info** | Yes | Optional | App functionality | Tax ID; customers' names, phones, emails and addresses entered by the user; invited staff emails |
| **Financial info → User payment info** | Yes | Optional | App functionality | Bank name, account name and account number the user prints on invoices |
| **Financial info → Purchase history** | Yes | Optional (only if they buy) | App functionality, Account management | Plan, units, transaction reference and amount |
| **Financial info → Other financial info** | Yes | Optional | App functionality, Analytics* | Invoice amounts, expenses, cost prices, profit summaries. *"Analytics" here means in-app reports shown to the user; if unsure, choose App functionality only. |
| **App activity → Other user-generated content** | Yes | Optional | App functionality | Invoice notes, item descriptions, customer notes |
| **App info and performance → Crash logs** | Yes | Required (automatic) | Analytics, App functionality | `client_error_logs`: stack trace, error message |
| **App info and performance → Diagnostics** | Yes | Required (automatic) | Analytics, App functionality | Error ID, error code, screen |
| **Device or other IDs → Device or other IDs** | Yes | Required (automatic, when signed in) | App functionality | Firebase Cloud Messaging (FCM) push registration token stored in `user_push_tokens` for terminated/background alerts; cleared on sign-out and account deletion |

For each type above, also answer:
- **Processed ephemerally?** No.
- **Linked to the user's identity?** Yes. Error logs include `user_id` and `user_email` (`lib/services/error_logger_service.dart:245-246`).

### Not collected. Answer **No**:
- Location (precise or approximate)
- Web browsing history
- Contacts
- Calendar
- Photos and videos
- Audio
- Files and docs. PDFs are generated on the device and shared by the user, so they are not uploaded.
- Messages (SMS/email)
- Health and fitness
- In-app search history
- Installed apps
- Credit score
- Race and ethnicity, political or religious beliefs, sexual orientation

## Conditional changes

| If… | Then update |
|---|---|
| **Play Billing** is added (Option A, **chosen 2026-12-04**) | Purchase history is unchanged. Google Play Billing itself is covered by Google; still declare the purchase records your backend stores. |
| A **logo upload** is added to mobile | Photos and videos → Photos: Collected, Optional, App functionality. |
| Error logs **stop sending email** (recommended: keep `user_id` only) | Email purposes: remove the link to diagnostics. |
| An **analytics or crash SDK** is added (Firebase, Sentry, etc.) | Re-do Section 2. Device IDs are likely affected. |
| The in-app **Paystack WebView** stays in the separate APK (Option C, **chosen**) | Not relevant to the Play form, provided it is fully excluded from the Play build. |

## Security practices (optional badges)

- **Independent security review:** No.
- **UPI/financial compliance:** Not applicable.
