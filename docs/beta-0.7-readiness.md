# Beta 0.7 — Booking workspace and launch readiness
Date: 2026-12-18

## Changed
- Existing authenticated customer workspace: chronological slot ordering, city and service filters, shop/barber/service search, price/time display, and single active booking feedback.
- Booking availability remains server-authoritative; booking controls fail closed when agenda cannot be verified. Refresh both agenda and slot directory after booking/cancellation.
- Barber workspace: retry service loading, validate the 72-hour window, and show publishing feedback.
- Manager appointment status changes now check that the database returned an updated row before announcing success; cancellation requires confirmation.
- Responsive styling for phone/desktop; no fake salon or customer records in production code.

## Verification
- Live read-only metadata: project ACTIVE_HEALTHY; 19/19 public tables have RLS enabled; active booking unique index and barber overlap exclusion constraint exist; none of the nine mobile RPCs executable by anon.
- Node 24: unit regression tests passed (`node tests/booking-workspace.unit.mjs`); scripts passed syntax checks.
- Browser regression test is included at `tests/booking-workspace.spec.cjs`; requires Playwright and Chromium (optionally set CHROMIUM_PATH). Local browser unavailable; GitHub Actions subsequently ran the browser regression successfully on Ubuntu 24.04. Test uses synthetic data only. See https://github.com/baraamak/barber-ecosystem/actions/runs/50231678320.
- Live aggregate checks found zero linked users with multiple active bookings, zero cross-branch appointment/customer/service mismatches, and zero active appointments with an unassigned barber. These snapshot checks do not prove future enforcement.
- No database rows, roles, policies, or functions changed.

## Before merging and public launch
1. Re-run browser regression when code changes, and run a real test-account end-to-end flow for customer, barber and owner, including multi-tenant isolation.
2. Review nine exposed SECURITY DEFINER RPCs. Confirm each caller authorization, move privileged implementation to private schema where appropriate, and check explicit privileges. Two RLS-enabled internal tables without policies are intentionally not directly accessible pending review.
3. Existing unique active-booking index uses branch-specific customer_id; mobile_book additionally serializes on profile and checks across branches. Enforce this guarantee across manager/API creation paths and verify concurrent calls.
4. Validate branch/service/customer/barber consistency server-side; check manager updates and onboarding transactions. Avoid self-editable metadata as an authorization source.
5. Review leaked-password protection in the Supabase auth settings and pricing/availability before enabling.
6. Live mobile RPCs and their tables exist but are missing from GitHub migrations 001–007; reconcile versioned database migrations against live schema before fresh deployments. Do not blindly reapply SQL.
7. GitHub Pages publishes repository root; root and preview currently differ. Confirm redirects and email callback allow-list, then consolidate the intended deployment build. Verify PWA icons/installability and produce signed Android bundle only after acceptance.
8. Marketplace, job listings, full subscription billing, marketing consent, Arabic/Turkish/English localization and native mobile builds remain development items.

This branch is a staged beta improvement, not a production release. Main and Supabase data are unchanged.