# AgriConnect 2.0 — architecture and cutover contract

## Release status

The fresh marketplace cutover was merged in PR #29. The dedicated hosted
database records both 2.0 migrations. Their original SQL is preserved under
`supabase/releases/v2/` for recovery and tested on a disposable database.
The legacy FPO tables remain available under their existing read permissions
and reject writes. The direct market started without importing legacy stock.

The staged notes below describe decisions and gates as they stood before
cutover. Payments and delivery are still simulated, and the WhatsApp channel
still uses restricted test recipients.

Web checkout can retry after a page reload in the same tab. The browser
stores the request ID and cart revision for the signed-in customer; the
customer re-enters the demo address after reloading.
The website reloads the shared cart when it regains focus or reconnects.
An open cart also refreshes periodically, with synchronization deferred while
the customer edits a quantity or recovers an earlier checkout.

Marketplace search covers all published in-stock listings by crop or farmer.
Customers can combine search with a farmer-declared grade filter across pages.
In WhatsApp, **Find produce** searches by crop or farmer name and **Filter by
grade** narrows the results. Opening a listing and going back preserves the
search, grade, and page.
Web and WhatsApp order history use the checkout timestamp and order ID together
as the cursor, including for orders created in the same multi-farmer checkout.
The WhatsApp menu can open a visible order from any history page.
Order references in WhatsApp match the website. Details show the last recorded
order milestone in IST when a timestamp is available.
From either role, **Delivery timeline** shows recorded milestone times in IST,
the current status, and the next step for that role. Cancelled orders show any
recorded demo refund. An open issue links to order support from the timeline.
Customers can page through all unrated items in a delivered order from WhatsApp.
WhatsApp order statuses, farmer earnings labels and recovery prompts follow the
selected English, Kannada, Telugu or Hindi language.
Customers can choose a suggested weight or type a custom weight in kilograms.
The same cart revision, stock, and price checks apply to both choices.
WhatsApp marks cart items that are unavailable, short on stock, or priced
differently. The customer can fix the cart in chat before continuing to checkout.
After confirming a WhatsApp checkout, the customer sees the demo total and
separate farmer order references. Each reference opens its order in chat.

An approved linked farmer can create or update their public farm name from
**Seller profile** in WhatsApp. First-time farmers can also set their name
when they choose **Publish produce**. The farmer sends
`crop | kg | ₹/kg | grade | YYYY-MM-DD` as text or as the caption of a
JPG or PNG produce photo, then confirms the preview with the uploaded image
inside the WhatsApp message. Expiring drafts
use the same seller and stock rules as the web dashboard. The relay worker
cleans up abandoned private photo uploads.
The web dashboard accepts WebP uploads and converts them to JPEG before
publication so the same photo can appear in WhatsApp crop cards.
From **My inventory**, a farmer can open a listing, choose **Manage listing**,
then change the price or hide or show the crop in WhatsApp. Each change needs
confirmation. If the listing changed in the meantime, the chat shows its
current settings and the farmer can try again.
New web photo uploads expire after one day if they are still unattached. The
same worker deletes expired uploads through the Storage API.
After an interrupted web publication, the farmer can resume the same request
from the same tab after reloading. The tab saves the request and uploaded photo
path until confirmation, and the database returns the existing listing if the
first request already succeeded.

After dispatch, a customer can report an issue from order history on the web
or in WhatsApp. In the chat, open the order and choose **Report an issue** or
**Order support**. Farmers can reply there and customers can accept the reply
or ask for another.
Only the farmer for that order can respond, and the customer can accept
the response or request another. Pending issues pause receipt and rating
actions across web and WhatsApp. The issue and response are visible to
the customer and selling farmer, with a record of each action. Resolving
an issue does not adjust inventory, order history, or simulated payments.
Rankings exclude orders with unresolved issues, and each verified buyer
contributes one equal-weight average per farmer.
WhatsApp customers can open **Farmer rankings** to view the same top-selling
and top-rated lists as the website. Opening a ranked farmer shows that
farmer's available listings with the usual search and grade filters.

The proposed platform-operator role was retired in favor of direct order
support between the customer and the selling farmer. Application roles cannot
call the archived operator or listing-report functions.
Former FPO managers can use their existing sign-in to choose Farmer or Customer
once. Their archived FPO records retain their original read permissions.

## Release acceptance

The hosted site is the restricted demonstration release. Record the Render
commit and the latest applied 2.0 migration together when verifying it. A
database-only release can be newer than the Render commit.

| Check | Evidence |
| --- | --- |
| Farmer and Customer dashboards, sign-in entry points, mobile layout, and installation | Live browser smoke plus dashboard browser suites. Chromium installability and offline fallback were exercised on the hosted build. |
| Publication, private photo access, checkout, order support, ratings, and inventory restoration | Disposable database checks and dashboard browser suites. A hosted database rehearsal verified checkout across two farms, all six recorded order milestones, issue resolution, and cancellation. It rolled back all test records. |
| Recovery and concurrency | The Commerce workflow restores a populated test database and races web and WhatsApp checkout against the restored stock. The photo recovery tool is tested against a disposable Storage API fixture. Provider settings are recovered separately. |
| WhatsApp menu and order handling | Commerce runs one shared web and WhatsApp journey from seller setup and photo publication through checkout, order support, receipt, and rating. The relay workflow verifies transport separately. Earlier handset delivery is confirmed. The scenarios below still need a handset run for the updated release. |

### WhatsApp handset acceptance

Use approved test numbers and the same Farmer or Customer roles as the
website. Use synthetic crop names and a demo delivery address.

1. Send `HI` and verify that the role-specific menu arrives. Change the
   language, reopen **My orders**, and check that an empty history explicitly
   says there are no orders.
2. From a linked Farmer account with a seller profile, choose **Publish
   produce**. Send a JPG or PNG with the crop details in the caption. Check
   the preview, confirm once, and verify that the website shows one listing
   with the right photo, price, and stock.
3. From a linked Customer account, use **Find produce**, open the listing, and
   check the photo. Type a fractional weight such as `1.5` from the quantity
   screen. Compare the chat cart with the website before confirming. Open an
   order reference from the WhatsApp receipt and verify the demo total.
4. Open the same reference as the farmer and advance the order through arrival.
   Compare the recorded **Delivery timeline** times on web and WhatsApp.
   From the Customer account, file a test issue, check the farmer's reply,
   accept it, confirm receipt, and submit a rating.

Record the release, date, role, scenario, and result. Keep phone numbers and
linking codes out of the record. Receipt of the greeting alone verifies the
connection and menu delivery.

### Produce photo backup and recovery

Database backups include Storage metadata. Export the photo bytes separately
and keep the archive with its matching database snapshot. [Supabase backup documentation](https://supabase.com/docs/guides/platform/backups#types-of-backups)

1. Run `psql -X -qAt -f scripts/produce-photo-paths.sql -o photos.txt` against
   the matching database snapshot using a connection with read access to the
   marketplace tables. The file contains the object paths referenced by all
   listings, including hidden listings.
2. Set `AGRI_STORAGE_URL` to the source project origin and `AGRI_STORAGE_KEY`
   to the source server-side Supabase key in the current process. Keep keys
   and archives in access-restricted storage outside the repository. Use a
   new archive folder in an encrypted location.
3. Run `node scripts/produce-photo-recovery.mjs backup photos.txt <archive>`,
   then `node scripts/produce-photo-recovery.mjs verify <archive>`. The
   manifest is written after every object is downloaded. Verification checks
   each file against its recorded SHA-256 checksum.
4. Rehearse in a disposable destination. Apply the application schema and
   restore marketplace records with their original IDs. When preparing a
   logical restore into a new project, let Storage recreate the produce
   photo object rows through its API. Skip the source object metadata for
   that bucket. Point both Storage environment variables at the destination
   and run `node scripts/produce-photo-recovery.mjs restore <archive>`.
   The script uploads missing objects and reads them back. Existing matching
   objects are skipped. A conflicting object or a public bucket stops the
   restore. If the upload reports a conflict while the file is still missing,
   inspect the destination Storage metadata before retrying.
5. Compare the restored photo references with the original paths. Open a
   photo from a farmer account and from an authorized customer account
   to check the restored site and its Storage policies.

Record the database snapshot, verified file count, destination, and rehearsal
result for each backup pair. GitHub runs a synthetic byte-level rehearsal.

## Product direction
AgriConnect has two dashboards, one for independent farmers and one for customers. Each farmer manages orders and handles issues for their own sales directly. Farmers share a searchable marketplace with stock tracked separately for each listing. Each lot carries a stable seller ID, displayed farmer name, declared grade, price, quantity, harvest date and optional produce photo. Seller authorization uses server-controlled account identity.

## Historical implementation notes

The following sections describe the original candidate and release plan. The
release status above describes the active marketplace.

### 08A foundation
Candidate schema in supabase/v2 (not in automatically applied migrations). Legacy accounts, FPOs, orders, photos and ONDC remain unchanged. Private seller mapping and lots; stock conservation constraint; farmer-only registration, publishing, price and visibility updates; own inventory; paginated authenticated catalogue; idempotent publication by seller and request ID; private dedicated photo bucket with seller-scoped uploads and published listing read policy. A seller can unpublish without deleting stock. Photo URLs are not included in catalogue; resolve per listing, then use short-lived signed URLs. No claim of verified quality. Actual storage content validation, upload cleanup and moderation are follow-up work; database tests exercise metadata and policies, not actual image processing.

### Original implementation sequence
08B — Farmer workspace, account onboarding with only two new roles, seller identity and photo upload.
08C — Shared catalogue, farmer attribution, search/filter, private signed photos and listing lifecycle.
08D — Persistent carts and atomic checkout across sellers. Stable lot IDs, server price/stock validation, deterministic lock order, idempotency across website and WhatsApp; one seller-specific order per farmer grouped by customer checkout. Farmer accepts/rejects and fulfils only own order. Customer cancellation before packing restores the exact allocation; define customer receipt/dispute workflow before rating eligibility. Do not implement real payments yet.
08E — Immutable financial snapshots and transparent platform commission. Commission rate not yet agreed. Simulated payment/settlement only; separately validate payment, tax and logistics obligations for commercial launch.
08F — Verified buyer reviews after confirmed delivery, one per eligible delivered line, customer-controlled submission after use; review/ranking abuse controls, moderation and minimum sample size. Separate top-selling and top-rated lists; ranking weights not finalized.
08G — Four-language WhatsApp interactive lists, image-header reply buttons, actual farmer photos, stable opaque action IDs, persistent cart, quantity choices, confirm/cancel, order history, tracking and reviews. Use official catalog/cart only if available and authorized; otherwise server-owned cart and photo messages. No numbered navigation required; free text for names, addresses and custom quantities if needed. Bound message count and enforce current Meta limits. Same backend transaction engine as web.
08H — Consented business-initiated linking verification with approved template; recipient restrictions remain in test mode. No arbitrary public sending, no real message fees without approval.
08I — Operator-only administration, abuse reports, dispute handling and finance controls; no self-assigned administrator role.
08J — Preserve sunset UI and complete PWA work; mobile and laptop acceptance, database/WhatsApp security and failure recovery.

### Migration and rollback gates
Do not apply the candidate schema to live production yet. Existing farmer and customer accounts can be reused. Legacy managers retain historical access only until an explicit conversion/retirement policy is agreed; never silently change permanent account roles. No legacy inventory is copied automatically: that would double-list physical stock. Before cutover reconcile legacy reserved, delivered, available and unpublished quantities per original farmer, finish or preserve outstanding orders in a read-only legacy workflow, obtain seller consent for public names/photos, and import only reconciled available stock with an auditable one-to-one source mapping. Historical orders and financial allocations stay unchanged. No delete or backdated reinterpretation of legacy data. Plan a controlled write freeze, backup/export and restore rehearsal, then explicit switch of website and WhatsApp together. Rollback must not recreate sold stock; reconcile post-cutover orders before any reversal. Neither ONDC nor the legacy live release is modified by 08A.

### Original cost and acceptance criteria
No paid service, new dependency or production schema mutation. Production deployment and actual Meta photo delivery are not part of 08A. PWA PR #27 is separate and requires its failed CI gate to be resolved before claiming installation works. CI uses disposable PostgreSQL with legacy migrations first, then 08A candidate and isolated test fixtures.

### Batched 08C–08F candidate
A shared authenticated market, photo resolution with short-lived signed URLs, server-persisted cart and revision checks, per-farmer orders, atomic checkout, stock restoration and customer-confirmed receipt are implemented in staging-only code. New schema stays under supabase/v2. For now commission is exactly zero: 100% of demo produce value goes to farmer, no delivery fees or actual money movement. Immutable order-line price snapshots and order totals are recorded; cancelled orders have simulated refund status. Reviews are numeric, one per delivered line, with at least three distinct buyers for top-rated visibility; top-selling ranks by delivered order count. This is a baseline, not fraud-resistant reputation scoring. UI search covers loaded catalogue pages; history displays the latest 100 orders. Real storage, concurrent checkout stress, persistent cross-reload checkout recovery, dispute handling, abuse detection, WhatsApp integration and actual payment settlement remain separate gates. No live migration or deployment.

### 08G candidate
New service-role-only WhatsApp prepare path reuses existing authenticated webhook, allowlist, receipt deduplication, linked-account checks and transactional outbox. Disabled unless WA_DIRECT_MARKET_ENABLED=true and relay enabled; do not turn on before full cutover. Four-language menu labels; dynamic seller names, crop names, amounts and some status/error text remain untranslated. Select produce from paged lists, then see its farmer and photo (JPG/PNG, optional image header using short-lived signed URL; WebP falls back to text), select quantity presets, edit/remove first five cart lines, enter a demo address, confirm checkout, track latest five orders, cancel eligible orders with confirmation, confirm receipt and rate delivered lines. Farmer menu supports order transitions and simulated earnings; publishing and inventory remain web-based. Expiring opaque action state is bound to linked account and cart revision; cleanup clears pending address snapshots. No actual Meta delivery verified. Automatic proactive linking (08H), full cart/order pagination, localized dynamic content, farmer photo publishing on WhatsApp and platform administration are not finished. Manual consent-based linking available in both preview workspaces; never disable legacy route or apply candidate schema in production without controlled cutover.

### 08H–08J candidate and release gates
Automatic linking requires explicit consent, a verified test recipient, a configured approved Meta template containing exactly one quick reply (index 0) whose payload is LINK plus the generated UUID, and both server flags WA_DIRECT_MARKET_ENABLED and WA_DIRECT_INVITE_ENABLED. Frontend VITE_WA_DIRECT_INVITE_ENABLED is off by default. The worker reuses the protected scheduler and only attempts the existing allowlist (max five). A queued code is cleared on claim, expiration or cancellation cleanup; no ambiguous retry. The linked phone must actually reply/tap before wa_redeem links it; accepted by provider does not mean delivered. No live message or template creation performed. Manual linking remains available. No automatic template charges authorized. Operator allowlist must be provisioned by DB owner after explicit identity verification; no implicit manager promotion. Operator aggregates exclude addresses and phone numbers; report decisions have reasons and an audit trail; held listings cannot be republished until release; historical orders remain intact. Commission remains zero in simulation. PWA files from verified PR27 are integrated; native install and actual mobile device testing still pending. Run all disposable CI, then isolated staging with a separate database/test sender before production migration. No automatic legacy data import. Existing production remains unchanged. Remaining follow-ups: farmer WhatsApp publishing, full localization and order pagination, actual payment settlement, disputes and ranking-abuse prevention, storage/phone testing, restore rehearsal.
