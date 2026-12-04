# Play Console — App content declarations (DRAFT)

Recommended answers for **Policy → App content**. Items marked ⚠️ need your confirmation.

## Privacy policy
`https://www.invoicenaijaapp.com/privacy`. The page must be live, public and not a PDF before submission (Phase 6).

## Ads
**No.** The app contains no ads. No ad SDKs were found in `pubspec.yaml`.

## App access
See `app-access.md`.

## Content rating (IARC questionnaire)
- **Category:** "All Other App Types". This is a utility/productivity app, not a game.

| Question | Answer |
|---|---|
| Violence, blood, sexual content, nudity, profanity, crude humour | No |
| Controlled substances (drugs, alcohol, tobacco) | No |
| Gambling / simulated gambling | No |
| Users can interact or exchange content with each other | ⚠️ **No**, recommended. Team workspaces share business records among invited colleagues, and admin messages are one-way; there is no public chat or user-to-user messaging. If IARC asks specifically about sharing user-generated content with other users, answer conservatively: **Yes**, limited to invited team members. |
| Shares user's location with other users | No |
| Allows purchase of digital goods | **Yes** (subscriptions / units) |
| Unrestricted internet access (web browser) | No (the Paystack WebView is removed in the Play build) |

Expected rating: **Everyone / PEGI 3 / equivalent**. A "Digital purchases" interactive element may be listed.

## Target audience and content
- **Target age groups:** **18 and over** only (owner decision, 2026-12-04).
- **Appeals to children?** No.
- Because no under-13 age group is selected, the Families policy and Teacher Approved requirements do not apply.

## Data safety
See `data-safety.md`.

## Government apps
**No.** The app is not developed by or for a government.

## Financial features
⚠️ The form asks whether the app provides financial products or services, such as banking, loans, payments and transfers, investments, crypto, or insurance.
- **Recommended answer:** InvoiceNaija **does not provide** these. It creates invoices and records for businesses. It does not hold funds, transfer money, lend, or process payments between users. Payments from customers go directly to the business's own bank account, outside the app.
- Select **"My app doesn't provide any financial features"**, or the closest equivalent in the current form.
- Re-read the options in the Console at submission time, because the list changes.

## Health apps
**No.**

## News apps
**No.**

## COVID-19 contact tracing / status
**No.**

## Store settings
- **App category:** **Business**. The alternative is Productivity; Business fits invoicing better.
- **Tags:** choose from the Console list, e.g. Invoicing, Small business, Accounting.
- **Contact details:** [[SUPPORT_EMAIL]] (required, publicly shown), website `https://www.invoicenaijaapp.com`, phone [[SUPPORT_PHONE]] (optional).

## Countries / regions
- ⚠️ Recommend starting with **Nigeria**. The product is Nigeria-focused (₦, 7.5% VAT, Paystack on the web).
- Other countries can be added later. Adding them affects billing-program eligibility (e.g., UK/EEA) and pricing.

## Account deletion (Data safety → Data deletion)
- **URL:** `https://www.invoicenaijaapp.com/delete-account`
- **In-app path:** Profile → Delete Account
