# Admin sale invoices

Sales → open a sale → Preview / Print → Invoice A4, Invoice A5 or Tax invoice. The preview offers Print, PDF download and a formatted Excel invoice. Exported amounts use the saved bill totals and keep payment currencies separate. Printing and export do not change sale status or issue a document number.

Share → Generate link creates a read-only invoice snapshot, valid for 30 days. Anyone holding the link can view, print and download that snapshot without a staff login. The share panel lists active links and lets an owner, manager or authorized Super Admin support session revoke them. Changes to a bill do not change an existing shared snapshot; generate another link to share an updated invoice.

Public snapshots omit internal notes, staff identities, payment references, voided items, correction reasons and bill history. Tokens contain 256 random bits and only their SHA-256 hash is stored. The database enforces the sale/business relationship; admin requests also require enabled Sales access. Public reads reject expired, revoked or inactive-business links and use no-store/noindex/no-referrer headers.

- GET/POST /api/admin/pos/sales/:saleId/invoice-shares — list active link metadata or create a snapshot (body: format a4/a5/tax; locale en/km).
- DELETE /api/admin/pos/sales/:saleId/invoice-shares/:shareId — revoke a link.
- GET /api/public/invoices/:token — read the shared invoice without authentication.
- /invoice/:token — standalone customer preview in the Admin Control frontend.

Migration: 0125_sale_invoice_shares.sql. It has been applied only to the local database. Links use the current frontend origin; a localhost link is available only where that local server is reachable. Production requires the normal API migration and frontend/API deployment. No POS client changes are included.

PDF captures the isolated invoice layout with embedded fonts, repeating item headings on continuation pages and keeping totals and the footer together. Excel uses the same invoice information and saved amounts, with typed currency cells, wrapped descriptions, a separate logo area and A4/A5 print sizing. Oversized Excel descriptions use merged continuation rows to stay within Excel’s row-height limit. Logos must permit cross-origin reads to be embedded in downloads.
