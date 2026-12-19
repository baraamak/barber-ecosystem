# Beta 0.9 — salon credit rewards
Deployed database migration 20261219231024 on 2026-12-20 (Istanbul).
- Owner opt-in per salon and currency, fixed amount or % paid, every N paid visits, configurable expiry.
- Customer-booked appointments only; paid checkout confirmed manually by assigned active barber or authorized manager.
- One earliest-expiring credit per checkout; unused portion remains; no cash out or other-salon use.
- Wallet foreground refresh every 12 seconds or on return. No OS push notifications or payment gateway.
- No automatic retrospective rewards, including legacy bookings created before this migration. Existing behavior points remain separate.
- Initial SQL trial: 25 checks. Final migration rollback trial and live rollback-only test both 16/16; no test receipts or credits remained. CI run 50507169516 passed booking and reward browser regressions.
- No real signed-in end-to-end testing on a physical device yet. A receipt-bearing appointment/shop is protected against permanent deletion by restrictive foreign keys.
