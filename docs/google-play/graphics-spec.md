# Store graphics — specification and shot list (DRAFT)

Requirements from the Play Console graphic-asset guidelines. Check them against the Console upload dialog at submission, since limits occasionally change.

## Required assets

| Asset | Specification | Current state |
|---|---|---|
| **App icon** | 512 × 512 px, 32-bit PNG (alpha allowed), ≤ 1 MB. Play applies the rounded mask and shadow, so don't add them. Keep the logo within the central ~66% safe zone; no text like "free" or "new". | `assets/icons/app_icon.png` is 512 × 512 RGBA. ⚠️ Check that it has a full-bleed background (not transparent corners) and that the logo is inside the safe zone. |
| **Feature graphic** | 1024 × 500 px, JPEG or 24-bit PNG (**no alpha**), ≤ 15 MB. Shown above the listing and in promotions; keep key content away from the edges and don't rely on small text. | **Missing.** |
| **Phone screenshots** | 2–8 images, JPEG or 24-bit PNG (no alpha). Each side 320–3,840 px; the long side at most 2× the short side. **To be eligible for recommendations:** at least 4 screenshots, ≥ 1080 px, e.g. **1080 × 1920 (9:16)**. | **Missing.** |
| 7" / 10" tablet screenshots | Optional. Same format rules. | Optional; skip for v1 unless tablet layouts are polished. |

## Design direction
- Use the existing InvoiceNaija brand: Figtree font and the `AppColors` palette in `lib/core/theme.dart`.
- Optional: a short caption band above each device frame (≤ 5 words, Figtree SemiBold).
- Use **sample data only**: fictional businesses and customers, no real names, phone numbers or account numbers. Use the reviewer account's seed data.
- No prices in screenshots, because prices can differ by region and change over time. Under Option B, avoid any purchase UI.

## Screenshot shot list (phone, 1080 × 1920)
1. **Dashboard:** revenue, expenses and net profit cards. Caption: "Know how your business is doing"
2. **Create invoice:** line items, VAT toggle. Caption: "Invoices in minutes"
3. **Invoice detail / PDF preview** with logo and bank details. Caption: "Professional, branded PDFs"
4. **Invoices list** with paid, overdue and partly-paid chips. Caption: "Track who owes you"
5. **Quotation → Invoice conversion.** Caption: "Quote, convert, get paid"
6. **Customers list / detail.** Caption: "All your customers in one place"
7. **Expenses.** Caption: "Record every expense"
8. **Team workspace** with roles. Caption: "Work together with your team"

## Feature graphic concept
Brand-colour background. Left: the InvoiceNaija logo and the line "Invoices, quotes & receipts for Nigerian businesses". Right: an angled phone showing the dashboard.

## Launcher icon follow-up (Phase 3)
Add an adaptive icon (`mipmap-anydpi-v26/ic_launcher.xml` with foreground, background and monochrome layers) so launchers and themed icons on Android 13+ display correctly.
