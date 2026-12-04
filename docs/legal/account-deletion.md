# Account Deletion — public page copy and in-app specification

> DRAFT. Part A is the text for the public page at `https://www.invoicenaijaapp.com/delete-account`. This URL is entered in Play Console under **Data safety → Data deletion**. Part B is the build specification for Phase 4.
>
> **Google Play requirements for this page:**
> - It must name the app (or developer) as it appears on the store listing.
> - It must explain the steps to request deletion.
> - It must state which data is deleted and which is kept, and for how long.
> - It must work **without installing the app**.

---

## Part A — Public page: "Delete your InvoiceNaija account"

**InvoiceNaija** (by MARVAB TECHNOLOGIES LTD)

You can delete your InvoiceNaija account and its associated data at any time.

### Option 1 — In the app
1. Open the InvoiceNaija app and sign in.
2. Go to **Profile → Delete Account**.
3. Read the summary, type **DELETE** to confirm, and enter your password.

### Option 2 — Without the app
Email **[[PRIVACY_EMAIL]]** from the email address registered to your account, with the subject **"Delete my InvoiceNaija account"**.

For your security, we may ask you to confirm the request. We will finish the deletion within **[[RETENTION_DELETION_DAYS]] days** and email you when it is done.

### Before you delete
- **Subscriptions bought through Google Play are not cancelled automatically.** Cancel them in the Google Play Store under **Payments & subscriptions → Subscriptions**.
- Unused invoice units and any remaining subscription time are forfeited.
- **Workspace owners:** [[OWNER_RULE — see choice below]]
- Download or share any invoices and receipts you need before deleting. Deletion cannot be undone.

### What we delete
- Your account and sign-in details
- Your business profile, logo and bank details
- Invoices, quotations, receipts, customers and expenses that you own [[or: see Option B below]]
- Team invitations you created, and your membership in other workspaces
- Error logs linked to your account

### What we keep, and for how long
<!-- CHOOSE ONE and delete the other -->
**Option A — full deletion:** We keep only records of payments made to us (transaction reference, amount, date, plan) for **[[RETENTION_FINANCIAL_YEARS]] years** to meet tax and accounting law. These records are not linked to your business records.

**Option B — anonymised retention:** We keep payment records as in Option A. Documents that belong to a team workspace owned by someone else stay in that workspace with your name removed.

Backups containing your data are overwritten within **[[RETENTION_BACKUP_DAYS]] days**.

Questions: [[PRIVACY_EMAIL]]

---

## Part B — In-app deletion specification (for Phase 4, not implemented)

**Entry point:** `lib/screens/profile_screen.dart`. Add a "Delete Account" item below **Log Out**, styled as a destructive action.

**Flow:**
1. **Summary sheet** listing what will be deleted. Adjust the wording to the user's state:
   - if the user has an active paid plan: "Cancel your Google Play subscription separately" plus a link to `https://play.google.com/store/account/subscriptions`;
   - if the user owns a workspace with staff: the owner rule;
   - if the user is a staff member: "You will leave [Business]".
2. **Confirmation:** the user types `DELETE`, then re-enters their password. Re-sign-in through `signInWithPassword` confirms their identity.
3. **Call a server endpoint:** `POST {webBaseUrl}/api/delete-account` with the bearer token. **It must run on the server**, because only the service role can delete from `auth.users`. The server:
   - checks the JWT and uses `sub` as the user ID; it never trusts a user ID in the request body;
   - applies the owner and staff rule and the retention option;
   - deletes or anonymises rows across `invoices`, `quotations`, `receipts`, `customers`, `expenses`, `business_profiles`, team tables, `client_error_logs` and storage objects under the user's logo path;
   - calls `auth.admin.deleteUser`;
   - is idempotent, and writes an audit row (no personal data) recording that a deletion happened.
4. **On success:** run `LocalCacheService.clearAll()`, cancel all local notifications, sign out, and show the login screen with a confirmation message.
5. **On failure:** show a masked error with an Error ID. Do not sign out.

**Web counterpart:** the same endpoint is called from the web Profile page. The public `/delete-account` page needs no login and shows Part A.

**Owner rule options (decision needed, audit §5 item 8):**
- (a) Block deletion while staff are active, until the owner removes them.
- (b) Delete the workspace and remove all staff access.
- (c) Transfer ownership to a chosen staff member.
