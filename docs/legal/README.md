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
| `[[SUPPORT_EMAIL]]` | Dedicated support address on `invoicenaijaapp.com`. The owner will create it and supply the exact address. |
| `[[PRIVACY_EMAIL]]` | Dedicated privacy address on `invoicenaijaapp.com`. The owner will create it and supply the exact address. |
| `[[SUPPORT_PHONE]]` | Optional phone or WhatsApp number. Not decided; delete it from the Privacy Policy contact line if unused. |
| `[[SUPABASE_REGION]]` | Hosting region of the Supabase project (shown in the Supabase dashboard under Project Settings). |
| `[[EFFECTIVE_DATE]]` | Set on the day the documents are published. |
| `[[PLAY_DEVELOPER_NAME]]` | The exact developer name shown on the personal Play Console account. The app launches there and moves to a MARVAB organisation account later (audit D11). Remove the "published on behalf of" wording after the transfer. |

## Decisions applied (owner, 2026-12-04)

| Decision | Applied as |
|---|---|
| Billing | **Option A + C**: Google Play Billing in the Play build, plus a separate Paystack APK distributed outside Play. Plans bought on the website are honoured in the app. |
| Minimum age | **18** |
| Courts | Laws of Nigeria; courts of **the Federal Capital Territory, Abuja** |
| Refunds | **No refunds except where the law requires**; cancel anytime; Google Play's refund rules also apply to Play purchases |
| Account deletion | **Full deletion.** Only payment records kept, for **6 years**. Deletion within **30 days**; error logs kept **90 days**; backups overwritten within **30 days**. |
| Workspace owners | **Deletion blocked** while active staff remain |
| Publishing entity | **Launch on the personal Play account, transfer to a MARVAB organisation account later.** The legal documents say the app is published by `[[PLAY_DEVELOPER_NAME]]` on behalf of MARVAB. |
| NDPC / DPO | **Neither yet.** The Privacy Policy names the privacy email as the contact, with no DPO line. Get advice on whether NDPC registration or a DPO is required for MARVAB's processing volume. |

## Still open

- Email addresses (above).
- Staff-member deletion: confirm that records a staff member created stay in the owner's workspace with their name removed (see `account-deletion.md`, Part B).
- Legal review of all three documents before publishing.
