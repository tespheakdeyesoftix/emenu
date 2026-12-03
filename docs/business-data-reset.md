# Business data resets

In Super Control, open a business and select **Reset data**. Choose a branch or
the whole business, then select the data to clear. Selecting POS sales, cashier
shifts, or working days reveals the **POS profile** selector. It defaults to all
profiles in the selected scope and also lists archived profiles with saved history.
The profile filter applies only to those three POS selections. Other checked data
continues to follow the branch or business scope.

**Reset the selected POS naming counters to 0** is enabled by default for POS
resets. The next issued number starts at 1. Turn it off to preserve numbering.
The backup includes affected `document_series`, `pos_document_ranges`, and profile
settings. Naming rules are updated; profiles and their settings are retained.
Their versions refresh so registers reload the numbering configuration.

Counter resets clear the selected rules' reserved number ranges, increment their
counter epochs and revisions, and invalidate saved range-command responses. Old
offline ranges are rejected. Display numbers may be reused after restarting.
Rules shared with profiles/branches outside the reset, including pending settings,
or still used by retained numbered records block the counter reset. Select the full
affected scope or turn off counter reset to continue safely.

Prepare a backup, download the CSV ZIP, confirm that it was saved, and enter the
exact branch name before deleting. A business-wide reset also requires the existing
business-wide acknowledgement. The preview, ZIP metadata, and audit record include
the selected profile. Changing scope, profile, or selections requires a new backup.

## Related records

| Selection | Included records |
| --- | --- |
| POS sales | Sales, line items, all payments including cancelled/reversed payments, split-bill snapshots, sale reopen history, and invoice-share snapshots/links |
| Cashier shifts | Selected shifts, their sales and sale dependencies, cash floats/movements, closing counts, and shift reopen history |
| Working days | Linked profile shifts, sales, and their dependencies; days themselves follow the shared-day rules below |

The CSV backup includes every affected dependent table, including related
`pos_store_recoveries`. Those recovery records are removed. Matching
`pos_commands` are backed up and changed to HTTP 410 tombstones, preserving their
idempotency keys so an old retry cannot recreate deleted data. Nested split/merge
responses are matched as well as ordinary sale, shift, cash-movement, and day responses.
Open shifts affected by a sales reset get a new activity revision.

Working days belong to a branch and can be shared by profiles. A single-profile
working-day reset removes that profile's linked sales and shifts. It deletes a
day only when the profile uses it and no other profile has a sale or shift on it.
Shared days and days with no profile-linked activity are retained. With all
profiles selected, working days in the chosen branch/business scope are removed.
Dayless shifts and sales require the cashier-shift or sales selection, respectively.

The reset preserves POS profile configuration, grants, credentials, sessions, and
store authority/sequence. With naming-counter reset disabled, document series and
reserved number ranges are also preserved. Physical restaurant tables and table layouts require their separate reset
selections; resetting sales clears their sales occupancy without deleting table setup.

Before preparing a backup or resetting POS data, check every local POS device in
the selected reset scope. Close all cashier shifts, then close the working day on
each device. Sync all device data to the online server and verify that no pending
or failed syncs remain on any device. Keep shifts and working days closed until the
reset is complete. The form displays these steps in a warning whenever sales,
cashier shifts, or working days are selected. This feature resets server records;
local register databases require a separate reset.

## Consistency and access

Options and reset actions use the existing Super Control authentication and Control
Worker service binding. Profile IDs are checked against the business and selected
branch. The signed 15-minute backup binds the actor, branch, scope, profile, selected
tables, and complete row contents. Changed profiles, records, or shared-day ownership
invalidate it. Older reset signatures require a new backup after this release.

The audit insert, command invalidation, dependency deletes, and cache revision update
run in one guarded D1 transaction. Failures roll back every change. References from
refunds, split bills, or payment reversals outside the selection block deletion
instead of leaving dangling records. Concurrent use of one backup succeeds once.

Backups read history in bounded chunks and sign every chunk's contents and range.
The transaction rechecks all chunks and trailing rows before modifying data. A
large history is never aggregated into one oversized SQL value. Backups exceeding
the bounded size, row, or page limits return a clear size error before any reset.

No schema migration is needed. Build and deploy the Control API Worker before
the Super Control Worker and frontend. No reset runs as part of deployment.

## Verification

```powershell
node --test tests/business-reset.test.mjs
node --test --test-name-pattern="reset|Reset data|whole-business" tests/pos-sync.test.mjs
npm run typecheck
npm run build
```

The reset integration tests use isolated local D1 databases. They cover every
current foreign-key dependency of sales, shifts, and days, single/all-profile
scopes, shared days, archived profiles, tenant isolation, stale backups, rollback,
out-of-scope references, concurrent confirmations, multi-megabyte retry histories,
counter resets, shared naming rules, and rejection of old reserved numbers. They
do not clear live data.
