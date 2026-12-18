# Beta 0.8 readiness — 2026-12-18

## Verified live database
- 25 role/integrity assertions passed on the live project using synthetic UUIDs, authenticated roles and a forced rollback; no QA records remained.
- Global one-active-booking enforcement for linked customer accounts, including manager inserts across branches; invalid cross-branch service/customer/barber references and spoofed account links rejected.
- Owner cancellation, customer late cancellation loyalty deduction, invitation role isolation and booking access tested.
- Nine privileged mobile RPC implementations moved to private schema behind compatible invoker wrappers; security advisor warnings for these functions resolved.
- Remaining advisor warning: leaked-password protection disabled. Internal tables without direct RLS policies intentionally use vetted RPCs. Account-deletion cascade has not been tested.
- Migration files are synchronized to the actual Supabase migration history; renamed original seven files to applied timestamps without changing SQL. Do not replay old filenames against the linked project.

## Web beta
- Existing root and /preview routes use the same allowlisted source and PWA assets.
- Installable web manifest with icons and network-only service worker; no authenticated data is cached.
- The real signed-in browser workflow and email delivery still require validation with controlled test accounts. Existing regression checks mock frontend RPCs, not real email delivery.
- No payment, marketing delivery, store marketplace, job marketplace, Android APK/AAB, iOS build or production store listing yet. Beta release only.

## Test matrix
See `supabase/tests/role_integrity_rollback.sql`. Run as privileged SQL role in an isolated test environment first; it creates synthetic records in a protected block and forces rollback. Expected output is a JSON report with 25 successful assertions. Never use real customer credentials in test data.

Root source mirrors the preview release for compatibility with branch-backed or cached legacy routes. Keep the 10 allowlisted files identical; build fails on a mismatch.
