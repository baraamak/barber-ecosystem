# Barber Ecosystem RC 0.26 — final general test, not store release

## Test locations
- App: https://baraamak.github.io/barber-ecosystem/preview/auth.html?v=026
- Platform administrator: https://baraamak.github.io/barber-ecosystem/preview/admin.html?v=026
- Android package ID com.baraamak.barberecosystem, version code 26, name 0.26-rc1.
- iOS/iPadOS: Safari, Share, Add to Home Screen / Open as Web App. No signed native IPA. Desktop: ordinary supported browser.
- Live backend (online) is retained. Isolated SQL fixtures roll back; no customer or payment data is reset. Real manual tests should use obvious TEST names and separate verified emails; avoid public spam or real transactions.

## Automated scope
Ran rollback-only database test groups for salon-public, branch-presence, local-ads, targeted-offers, supplier-banners, branch-operations, hiring-ratings, career, platform-admin + security-payments + revenue, platform-admin + pricing, platform-admin + growth, walkin + visit-reviews. All passed; pricing rerun after tool confirmation expired. Results do not prove physical device/email delivery or penetration-test coverage.
Security check: all public tables have RLS enabled; private tables intentionally have no direct RLS policy/grant for browser clients. MFA-protected admin tested. Auth leaked password protection currently disabled; evaluate enabling it under appropriate project plan. No test orders or test users persisted. No live gateway or connected payment account.
Automated web browser tests against mocked API and existing booking regression; Android build through GitHub CI. User acceptance tests still required.

## Money / activation boundaries
No collection from haircut invoices. Existing payment order, settlement, refund, subscription record and reporting tests use isolated verified-provider fixtures, not a live provider or provider sandbox. No payment page, production merchant key, App Store/Play SKU, Galaxy IAP SDK, native AdMob app/ad IDs or AdSense account has been connected. Existing promotional campaigns can be manually trialed as described in the interface. No real charge or automatic ad purchase from the current user app.
To link: confirm account and channel. Store purchases for digital subscriptions/boosts normally must use the relevant store billing (subject to permitted regional programs/exceptions). Create products, implement actual native checkout, verify purchase tokens on a trusted backend, bind entitlement to organization/campaign, test renewals/cancellation/refunds/replay, then enable only verified provider. Web checkout requires a separately eligible merchant/provider account; do not use to bypass store rules. AdMob: personal account, verified payee and bank, consent/privacy, SDK with test ad IDs, app-ads.txt, verify before real ads. No secret keys in clients, shared chats or public repository.
Legal/tax and work authorization in Türkiye must be checked before first real collection.

## Release gates
Physical testing (Android and iPhone/iPad), password/magic links + recovery with actual email, privacy and account deletion in-app/external, reporting/moderation and disclosure screens, accessibility and performance, store-ready native builds and signed keys, verified developer accounts and actual store policy review. App Store minimum functionality must be addressed beyond repackaging website. New personal Play accounts need closed test according to current requirements. Do not submit the debug APK or unsigned AAB.
