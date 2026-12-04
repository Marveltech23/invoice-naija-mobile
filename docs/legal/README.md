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

| Placeholder | What to provide |
|---|---|
| `[[COMPANY_LEGAL_NAME]]` | Exact name as registered with CAC (expected: MARVAB TECHNOLOGIES LTD) |
| `[[RC_NUMBER]]` | CAC registration number |
| `[[REGISTERED_ADDRESS]]` | Registered or correspondence address |
| `[[SUPPORT_EMAIL]]` | General support email |
| `[[PRIVACY_EMAIL]]` | Privacy / data-protection contact email (may be the same as support) |
| `[[SUPPORT_PHONE]]` | Optional phone or WhatsApp number. Delete the line if unused. |
| `[[DPO_DETAILS]]` | Data Protection Officer name or contact, if appointed |
| `[[NDPC_STATUS]]` | NDPC registration status or number, if any |
| `[[GOVERNING_STATE]]` | Nigerian state whose courts have jurisdiction (e.g., Lagos State) |
| `[[MIN_AGE]]` | Minimum user age (recommended: 18) |
| `[[SUPABASE_REGION]]` | Hosting region of the Supabase project (shown in the Supabase dashboard) |
| `[[RETENTION_*]]` | Retention periods (see `account-deletion.md`) |
| `[[REFUND_POLICY]]` | Your refund and cancellation rules for subscriptions and unit packs |
| `[[EFFECTIVE_DATE]]` | Date the documents take effect |

## Sections that depend on decisions still open

- **Billing (audit §3.1, Option A/B/C):** clauses marked `<!-- IF PLAY BILLING -->` / `<!-- IF PAYSTACK -->`. Keep the ones that match your decision.
- **Deletion retention (audit §5 item 8):** `account-deletion.md` offers options A and B. Choose one.
