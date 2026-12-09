# AgriConnect 2.0

AgriConnect is a mobile-first direct marketplace for independent farmers and customers. Farmers publish their own produce and manage their orders. Customers shop across farms in a shared cart, with separate orders and tracking for each farmer. Payments, refunds and deliveries are simulated. The WhatsApp assistant is restricted to approved test recipients, and ONDC remains a local sandbox.

[Open the hosted app](https://agriconnect-q7c2.onrender.com/)

## Local development

Use Node.js 22, copy `.env.example` to `.env.local`, and set the URL and publishable key for a dedicated development Supabase project. Keep service-role keys in server-side secret storage. The example enables the direct marketplace and leaves automatic WhatsApp invitations off.

```sh
npm ci
npm run dev
npm test
npm run build
```

The frontend needs the active 2.0 database functions. On a **fresh development project**, apply `supabase/migrations/` in filename order, then apply each file in `supabase/releases/v2/` in its own transaction, also in filename order. The release directory includes the original cutover and subsequent updates. For an existing 2.0 project, check its recorded migrations and apply only the missing updates before deploying the matching frontend. The SQL in `supabase/v2/` contains the earlier development stages used by the original integration tests. Applying both sets would define the marketplace twice.

The activation archives the legacy FPO write workflow and refuses to proceed while legacy orders or stock reservations are unresolved. For any populated database, review its migration history and the [cutover and rollback gates](docs/v2-architecture.md#migration-and-rollback-gates) before activation. The [06G runbook](docs/release-06g.md) covers earlier WhatsApp infrastructure and operations. GitHub Actions rehearses the 2.0 cutover and restores a synthetic database backup into a fresh disposable database. The rehearsal covers database records, permissions and policies. Hosted storage objects and provider configuration require separate recovery.

## Install on your phone

Open the deployed HTTPS website in Chrome on Android or Safari on iPhone. Use **Install app** in the footer, or the browser's Add to Home Screen option. Chrome/Edge on desktop can install it too. No store listing or APK is provided. The production build generates application icons and a manifest; a service worker caches only a public offline notice and icon. Sign-in and all agricultural operations require internet connectivity. No offline mutations or private data are cached by the service worker.
