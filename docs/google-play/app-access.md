# Play Console — App access (reviewer instructions) (DRAFT)

The app requires sign-in on first launch, so choose **"All or some functionality is restricted"** and add the instructions below.

## Before submitting, you must

1. Create a **dedicated reviewer account** in the production Supabase project, using a reviewer-only email you control (not a personal account).
2. Give it a stable password (no OTP, no email-link login, no 2FA). Don't commit the password to git; enter it only in Play Console.
3. Fill it with sample data:
   - a business profile with a logo;
   - 5+ customers;
   - invoices in several states (paid, partly paid, overdue);
   - 2 quotations, 2 receipts, 5 expenses.
4. Give it a **Business Workspace plan** that won't expire during review (≥ 90 days), so every feature, including team, can be reached without buying. Grant this through the admin panel or the service role; it cannot be granted from the client.
5. Optional: add one invited **staff** account to show role-based access.
6. Keep the account active. Do not delete it, change its password or let its plan expire while a review is in progress.

## Text to paste into Play Console

> **Username:** [[REVIEWER_EMAIL]]
> **Password:** [[REVIEWER_PASSWORD — enter only in Play Console]]
>
> **Steps:**
> 1. Open the app and tap **Log In**.
> 2. Enter the email and password above. No verification code is needed.
> 3. The dashboard shows revenue and profit summaries. Use the bottom navigation for Invoices, Quotations, Customers and Expenses. Profile contains Team Workspace, Plans & Billing, Privacy Policy, Terms and Delete Account.
> 4. This account already has an active Business plan, so no purchase is needed to review any feature.
> 5. **Please do not use "Delete Account" on this reviewer account.** If you need to test deletion, sign up for a new account with any email address, confirm it, then go to Profile → Delete Account.
>
> Notifications are optional; the app works fully if permission is declined.

**Note:** if new signups require email confirmation, mention it in step 5. Reviewers can sign up but need access to an inbox to confirm.
