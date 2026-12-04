# Store graphics — specification and shot list (DRAFT)

Requirements from the Play Console graphic-asset guidelines. Check them against the Console upload dialog at submission, since limits occasionally change.

## Required assets

| Asset | Specification | Current state |
|---|---|---|
| **App icon** | 512 × 512 px, 32-bit PNG (alpha allowed), ≤ 1 MB. Play applies the rounded mask and shadow, so don't add them. Keep the logo within the central ~66% safe zone; no text like "free" or "new". | `assets/icons/app_icon.png` is 512 × 512 RGBA. ✅ Store icon produced: `assets/app-icon-512.png` (green mark on white, from the supplied logo). |
| **Feature graphic** | 1024 × 500 px, JPEG or 24-bit PNG (**no alpha**), ≤ 15 MB. Shown above the listing and in promotions; keep key content away from the edges and don't rely on small text. | ✅ `assets/feature-graphic-1024x500.png` |
| **Phone screenshots** | 2–8 images, JPEG or 24-bit PNG (no alpha). Each side 320–3,840 px; the long side at most 2× the short side. **To be eligible for recommendations:** at least 4 screenshots, ≥ 1080 px, e.g. **1080 × 1920 (9:16)**. | ⚠️ 3 of the recommended 4+ produced in `assets/`. Recapture the invoices list with clean data. |
| 7" / 10" tablet screenshots | Optional. Same format rules. | Optional; skip for v1 unless tablet layouts are polished. |

## Design direction
- Use the InvoiceNaija brand: **Poppins** for store-graphic text (owner decision, 2026-12-04) and the `AppColors` palette in `lib/core/theme.dart`. The app itself uses Figtree.
- Optional: a short caption band above each device frame (≤ 5 words, Poppins Bold).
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

## Launcher icon (done 2026-12-04)
- **Legacy icons** (`mipmap-*/ic_launcher.png`): 48dp white rounded square with the logo mark.
- **Adaptive icon** (`mipmap-anydpi-v26/ic_launcher.xml`): white background colour, with the mark on a 108dp foreground inside the 66dp safe zone.
- **Monochrome layer**, used for themed icons on Android 13+.
- **Verified:** the release APK resolves its icon to the adaptive-icon XML with background, foreground and monochrome layers. It has not yet been checked on a device's home screen.
- **Note:** `notification_service.dart` falls back to `@mipmap/ic_launcher` as the notification small icon only if `ic_stat_invoice` fails to load. Adaptive icons used as notification icons are known to cause problems on Android 8.0. The primary icon exists, so this path should not run; consider pointing the fallback at a drawable.
