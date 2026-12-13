# AgriConnect 2.0 — architecture and cutover contract

## Release status

The hosted marketplace uses the 2.0 cutover from PR #29 and the subsequent
migrations under `supabase/releases/v2/`. The legacy FPO tables retain their
original read permissions and reject marketplace writes. The direct market
started with its own stock.

Payments, refunds, and delivery remain simulated. WhatsApp uses approved
test recipients, and ONDC runs in the local sandbox.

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
   each file against its recorded SHA-256 checksum. A storage read interrupted
   by a connection failure gets one automatic retry.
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

## Migration and rollback gates

Apply the active release files from `supabase/releases/v2/`. The staged SQL in
`supabase/v2/` records the earlier development sequence and is used by the
isolated foundation tests. Its operator prototype is retired. The active
marketplace has Farmer and Customer roles, with order support handled by the
selling farmer.

Before applying the cutover to an existing database, verify the migration
history, take a recoverable database snapshot, and back up the related Storage
objects separately. The activation checks for unresolved legacy orders and stock
reservations. Resolve those blockers before applying the cutover. Handle old
stock and order records under their original roles and permissions.

Before rolling back a deployed release, reconcile any orders and stock changes
made since the deployment. Restoring an older snapshot can restore inventory
that customers have already ordered. Rehearse the recovery in a separate
database and Storage bucket before switching the hosted app.

## Pending verification

- Complete the Customer WhatsApp handset run with an approved test recipient.
  Automated fixtures cover the shared cart, checkout, order tracking, and
  direct farmer support. The handset run exercises actual delivery and rendering
  in WhatsApp.
- Rehearse backup and restore of the hosted produce photo bytes using private
  backup and recovery storage. The current rehearsal uses synthetic photos.
  A matching Storage record alone confirms metadata, while the byte-level
  check verifies recoverability.
