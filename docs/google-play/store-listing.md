# Play Store listing copy (DRAFT)

Limits: title ≤ 30 characters, short description ≤ 80, full description ≤ 4,000.

Google Play metadata policy:
- no prices, promotions, rankings or "best/#1" claims in the title or icon;
- no keyword stuffing;
- no testimonials without attribution;
- no mention of buying on other platforms. That last rule also follows from the Payments policy (audit §3.1).

## App name (title)
**InvoiceNaija: Invoice Maker** (27 characters)

Alternatives:
- `InvoiceNaija – Invoices & Quotes` (32, too long)
- `InvoiceNaija` (12)

## Short description
**Create invoices, quotes & receipts, track expenses and get paid faster.** (71 characters; limit 80)

## Full description

InvoiceNaija helps Nigerian businesses create professional invoices, quotations and receipts in minutes, right from your phone.

Built for freelancers, shop owners, contractors and growing teams, InvoiceNaija keeps your customers, documents and expenses organised in one place, so you always know who owes you and how your business is doing.

**PROFESSIONAL INVOICES**
• Create clean, branded invoices with your business name, logo and bank details
• Add line items, quantities and prices; VAT (7.5%) is calculated automatically
• Track status: unpaid, partly paid, paid or overdue
• Record part payments and see the balance due at a glance
• Share invoices as PDF via WhatsApp, email or any app

**QUOTATIONS & RECEIPTS**
• Send quotations and convert them to invoices with one tap
• Issue receipts for payments received
• Get alerts before quotations expire

**CUSTOMERS**
• Keep customer contacts and notes in one place
• See each customer's invoices and payment history

**EXPENSES & INSIGHTS**
• Record business expenses by category
• View revenue, expenses and net profit summaries on your dashboard

**SMART REMINDERS**
• Due and overdue invoice reminders
• Weekly briefing and monthly summary
• Notifications are generated on your device, and you can turn them off at any time

**TEAM WORKSPACE**
• Invite staff to your business workspace
• Assign roles and permissions so each person sees only what they need
• Owners can view and filter records by team member

**MULTI-CURRENCY**
• Naira by default, with support for USD, GBP, EUR, CAD, AUD, KES, GHS and XOF

**PLANS**
Start with a free allowance of documents. Upgrade to Pro, Business or Pay-As-You-Go units in the app to create more documents and add team members.

**PRIVACY & SECURITY**
Your data is encrypted in transit and protected with per-account access controls. You can delete your account at any time from the app.

Privacy Policy: https://www.invoicenaijaapp.com/privacy
Terms: https://www.invoicenaijaapp.com/terms
Support: [[SUPPORT_EMAIL]]

---

**Check before publishing:**
- Every bullet must match the build that is submitted.
- The "PLANS" paragraph matches the chosen **Option A** (Play Billing in the Play build). Never mention the website, Paystack or the separate APK in the Play listing.
- The watermark claim was removed (2026-12-04): the mobile PDF generator applies no watermark, although `pricing_screen.dart` advertises "watermark-free PDFs". Make the app and the listing agree before release.

## Release notes (v1.0.0)
First release of InvoiceNaija for Android: invoices, quotations, receipts, customers, expenses, dashboard insights, smart reminders and team workspaces.
