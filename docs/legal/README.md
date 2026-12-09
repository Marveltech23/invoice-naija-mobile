# InvoiceNaija — Legal Documents (DRAFTS)

**Status:** Phase 2 drafts, prepared 2026-12-04. **Not legal advice.** Have a Nigerian lawyer review these before publishing, in particular for compliance with the Nigeria Data Protection Act 2023 (NDPA) and the GAID 2025.

| File | Purpose | Publish at |
|---|---|---|
| `privacy-policy.md` / `privacy-policy.html` | Privacy Policy (responsive HTML + Markdown). Required by Google Play and the NDPA. | `https://www.invoicenaijaapp.com/privacy` |
| `terms-and-conditions.md` / `terms-and-conditions.html` | Terms and Conditions of Service (responsive HTML + Markdown). | `https://www.invoicenaijaapp.com/terms` |
| `refund-and-cancellation-policy.md` / `refund-and-cancellation-policy.html` | Refund and Cancellation Policy covering Google Play + Paystack (responsive HTML + Markdown). | `https://www.invoicenaijaapp.com/refund-policy` |
| `subscription-policy.md` / `subscription-policy.html` | Subscription & Billing Policy covering Starter, PAYG Units, Pro & Business tiers (responsive HTML + Markdown). | `https://www.invoicenaijaapp.com/subscription-policy` |
| `data-retention-policy.md` / `data-retention-policy.html` | Data Retention & Deletion Schedule (responsive HTML + Markdown). | `https://www.invoicenaijaapp.com/data-retention` |
| `account-deletion.md` / `account-deletion.html` | Public deletion page + Phase 4 in-app deletion spec (responsive HTML + Markdown). | `https://www.invoicenaijaapp.com/delete-account` |

> Note: All HTML files include `<meta name="robots" content="noindex, nofollow">` so they can be hosted at unlisted direct URLs for Google Play Console without appearing in public search or site navigation until ready.

These URLs are proposals. Google Play needs a public, non-PDF page that does not require login.

## Placeholders to fill in

Every `[[PLACEHOLDER]]` must be replaced before publishing. None were invented.

### Already filled from the CAC documents the owner supplied (2026-12-04)

| Detail | Value used | Where it appears |
|---|---|---|
| Legal name | MARVAB TECHNOLOGIES LTD | Privacy Policy, Terms, deletion page |
| CAC registration no. | 8591876 | Privacy Policy, Terms |
| Company type | Private company limited by shares, Nigeria | Privacy Policy, Terms |
| Registered office | 658/659, Arab Road, Kubwa, FCT, Nigeria | Privacy Policy, Terms |

Left out of public documents on purpose: the date of incorporation, the CAC status report itself, and any details about directors or shareholders. **Do not commit the CAC documents to this repository.**

### Email: needs the owner's confirmation

A contact email is listed on the CAC status report. It has **not** been used as the support or privacy email. The owner must confirm which address should be published:
- use the CAC-listed email for support and/or privacy requests; or
- create dedicated addresses (recommended, e.g. on the `invoicenaijaapp.com` domain) and use those.

Until then, `[[SUPPORT_EMAIL]]` and `[[PRIVACY_EMAIL]]` stay as placeholders.

### Still to provide

| Placeholder | What to provide |
|---|---|
| `SUPPORT_EMAIL` | Confirmed: `Marvity23@gmail.com` |
| `PRIVACY_EMAIL` | Confirmed: `Marvity23@gmail.com` |
| `SUPPORT_PHONE` | Omitted from Privacy Policy contact line (not supplied). |
| `SUPABASE_REGION` | Confirmed: `West EU (Ireland) eu-west-1` |
| `EFFECTIVE_DATE` | Set to `7 December 2026`. |
| `PLAY_DEVELOPER_NAME` | Confirmed: `PLENTYVIBES TECHNOLOGIES LIMITED` (launches on personal Play account; remove "on behalf of" wording after transfer to MARVAB organisation account). |

## Decisions applied (owner, 2026-12-04)

| Decision | Applied as |
|---|---|
| Billing | **Option A + C**: Google Play Billing in the Play build, plus a separate Paystack APK distributed outside Play. Plans bought on the website are honoured in the app. |
| Minimum age | **18** |
| Courts | Laws of Nigeria; courts of **the Federal Capital Territory, Abuja** |
| Refunds | **No refunds except where the law requires**; cancel anytime; Google Play's refund rules also apply to Play purchases |
| Account deletion | **Full deletion.** Only payment records kept, for **6 years**. Deletion within **30 days**; error logs kept **90 days**; backups overwritten within **30 days**. |
| Workspace owners | **Deletion blocked** while active staff remain |
| Publishing entity | **Launch on the personal Play account, transfer to a MARVAB organisation account later.** The legal documents say the app is published by `PLENTYVIBES TECHNOLOGIES LIMITED` on behalf of MARVAB. |
| NDPC / DPO | **Neither yet.** The Privacy Policy names the privacy email as the contact, with no DPO line. Get advice on whether NDPC registration or a DPO is required for MARVAB's processing volume. |

## Still open

- Email addresses (above).
- Staff-member deletion: confirm that records a staff member created stay in the owner's workspace with their name removed (see `account-deletion.md`, Part B).
- Legal review of all three documents before publishing.
