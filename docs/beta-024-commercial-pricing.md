# Beta 0.24 — commercial package planning and catalog

Super Admin > الباقات والأسعار contains existing salon subscription/branch prices (edit via خطط الاشتراك), descriptive preview and suggested trial settings for existing plans, and seven unpriced promotion/store package drafts. Direct banner daily rates remain in الإعلانات والمساحات. No duplicate billable product or store SKU is created. The trial field is an informational suggestion; administrators grant actual salon trials in المؤسسات والاشتراكات. No other trial entitlement is granted.

For each package set amount (blank = unpriced, zero = free), currency, duration in days, description, suggested trial, optional lower promotional amount and UTC-inclusive date range. Only explicitly selected, priced packages can be shown, and only when the global preview is enabled. Owner, barber and supplier each receive their own role-specific catalog; customers/cashiers are not shown a commercial page. Salon plans are sourced directly from active existing plans explicitly selected for display.

Global preview is OFF by default. Enabling the preview shows reference prices, not a purchasing option. Existing gateway state and application permissions are unchanged. No actual charge, subscription, entitlement, advertising delivery, promotion or automatic trial results from publishing a catalog package. Existing local ads and hiring tools retain their existing behavior.

Future payments: actual fixed store SKUs, provider verification, entitlement mapping, actual trial redemption and promotional pricing must be implemented before commercial launch. Do not treat the catalog offer price as a payable quote. The existing web checkout uses canonical salon plan and banner daily prices independently of these proposals. UI always labels this catalog as informational.

Verification: execute tests/platform-admin.sql and tests/pricing.sql in a rollback transaction against migrated database; admin-ui.py exercises editing, preview and existing administration.
