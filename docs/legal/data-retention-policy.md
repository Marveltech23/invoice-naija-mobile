# InvoiceNaija Data Retention & Deletion Policy

**Effective date:** 7 December 2026  
**Last updated:** 7 December 2026

> DRAFT — not legal advice. Replace every `[[PLACEHOLDER]]` before publishing.

## 1. Purpose

This Data Retention Policy describes how **MARVAB TECHNOLOGIES LTD** (CAC Registration No. 8591876), 658/659, Arab Road, Kubwa, FCT, Nigeria retains, archives, and deletes personal and business data processed through **InvoiceNaija** (`https://www.invoicenaijaapp.com` and the InvoiceNaija Android app) in alignment with the **Nigeria Data Protection Act 2023 (NDPA)** and Google Play User Data requirements.

---

## 2. Retention Schedule by Data Category

| Data Category | Storage Location | Active Retention | Post-Deletion / Expiry Retention | Reason |
|---|---|---|---|---|
| **Account & Auth Credentials** (`id`, `email`, hashed credentials, role) | Supabase Auth & `users` | While account is active | Permanently deleted within **30 days** of verified deletion request | Core authentication & account management |
| **Business Profile & Branding** (name, contact details, CAC/TIN, bank details, uploaded logo/signature) | `business_profiles`, Supabase Storage | While workspace/account is active | Permanently deleted within **30 days** of owner account deletion | Document generation & branding |
| **Invoices, Quotations, Receipts, Customers, Expenses & Private Costs** | Workspace tables (`invoices`, `quotations`, `receipts`, `customers`, `expenses`, `invoice_item_costs`) | While workspace is active | Hard-deleted within **30 days** when solo user or owner deletes their workspace | Core SaaS service delivery |
| **Team Memberships & Invitations** | `business_members`, `business_invitations`, `business_activity_logs` | While active or pending | Membership removed upon revocation, offboarding, or account deletion | Workspace access control & auditability |
| **Payment & Subscription Transaction Records** (`payment_reference`, `amount`, `currency`, `plan`, `status`, dates) | `payment_transactions`, `subscriptions`, `business_subscriptions` | While account is active | Retained for **6 years** after transaction/deletion (decoupled from deleted business records) | Nigerian tax, financial audit & statutory accounting obligations |
| **Client Diagnostic & Error Logs** (`client_error_logs`: error ID, context, screen/route, stack trace, email) | Supabase `client_error_logs` | Rolling window | Automatically purged after **90 days** (or cleared on account deletion) | Security, debugging & reliability |
| **Encrypted Database Backups** | Managed cloud backups (West EU (Ireland) eu-west-1) | Rolling backup snapshots | Overwritten within **30 days** | Disaster recovery & data integrity |
| **On-Device Cache & Generated PDFs** | Android `SharedPreferences` & private app cache | While signed in on device | Cleared on **Sign Out**, **Account Deletion**, or app uninstall | Offline usability & PDF sharing |

---

## 3. Soft-Deleted vs Hard-Deleted Records

- When you delete an invoice, quotation, customer, or expense during normal app use, records may first be marked with a `deleted_at` timestamp to protect ledger integrity and prevent accidental loss before full workspace cleanup.
- When you execute **Account Deletion**, your personal account and owned business records are scheduled for full permanent deletion within **30 days** (immediately removed from active systems via server-side deletion and purged from backups within 30 days).

---

## 4. Workspace Owners & Staff Account Deletion Rules

- **Workspace Owners with Active Staff:** If you own a Business Workspace with active team members, you must remove or offboard your team members (which transfers their workspace records to the owner's account) before deleting your owner account.
- **Team Staff Members:** Deleting a staff member's personal account removes their login and workspace access immediately; business records issued under the employer's Business Workspace remain part of the owner's business ledger with the staff member's personal link removed (**[[OWNER TO CONFIRM: confirm final staff attribution anonymisation wording with legal review]]**).

---

## 5. How to Request Deletion or Export

- **In the App:** **Profile → Delete Account** (password verification required).
- **Without the App / Support Request:** Visit `https://www.invoicenaijaapp.com/delete-account` or email **Marvity23@gmail.com** from your registered email with the subject `"Delete my InvoiceNaija account"`.

---

## 6. Contact

MARVAB TECHNOLOGIES LTD · 658/659, Arab Road, Kubwa, FCT, Nigeria · Marvity23@gmail.com
