# InvoiceNaija — Legal Documents (DRAFTS)

**Status:** Phase 2 drafts, prepared 2026-12-04. **Not legal advice.** Have a Nigerian lawyer review these before publishing, in particular for compliance with the Nigeria Data Protection Act 2023 (NDPA) and the GAID 2025.

| File | Purpose | Publish at |
|---|---|---|
| `privacy-policy.md` | Privacy Policy. Required by Google Play and the NDPA. | `https://www.invoicenaijaapp.com/privacy` |
| `terms-and-conditions.md` | Terms of Service | `https://www.invoicenaijaapp.com/terms` |
| `account-deletion.md` | Public deletion page, plus the specification for in-app deletion | `https://www.invoicenaijaapp.com/delete-account` |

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
| `[[SUPPORT_EMAIL]]` | General support email (see above) |
| `[[PRIVACY_EMAIL]]` | Privacy / data-protection contact email (may be the same as support; see above) |
| `[[SUPPORT_PHONE]]` | Optional phone or WhatsApp number. Delete the line if unused. |
| `[[DPO_DETAILS]]` | Data Protection Officer name or contact, if appointed |
| `[[NDPC_STATUS]]` | NDPC registration status or number, if any |
| `[[GOVERNING_STATE]]` | Jurisdiction whose courts hear disputes. The registered office is in the FCT, so "the Federal Capital Territory, Abuja" is the natural option, but it needs the owner's choice. |
| `[[MIN_AGE]]` | Minimum user age (recommended: 18) |
| `[[SUPABASE_REGION]]` | Hosting region of the Supabase project (shown in the Supabase dashboard) |
| `[[RETENTION_*]]` | Retention periods (see `account-deletion.md`) |
| `[[REFUND_POLICY]]` | Your refund and cancellation rules for subscriptions and unit packs |
| `[[EFFECTIVE_DATE]]` | Date the documents take effect |

## Sections that depend on decisions still open

- **Billing (audit §3.1, Option A/B/C):** clauses marked `<!-- IF PLAY BILLING -->` / `<!-- IF PAYSTACK -->`. Keep the ones that match your decision.
- **Deletion retention (audit §5 item 8):** `account-deletion.md` offers options A and B. Choose one.
