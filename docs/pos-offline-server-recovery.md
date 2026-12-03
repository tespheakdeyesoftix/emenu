# Reset a lost POS offline server

In Super Control, open **Business detail → Branches → Offline server** for the affected branch.

1. Review the assigned device, active credentials, last synced sequence, and open working-day/shift/unpaid-bill counts.
2. Download and save the JSON assignment backup. It contains assignment/device metadata, not a full database or the lost device's unsynced sales.
3. Confirm the backup and unsynced-data acknowledgement, enter a reason, and type the exact branch name.
4. If the branch has open activity, explicitly acknowledge that it must be resolved before replacement setup. The reset leaves those records intact.
5. Reset the assignment. On the replacement POS, sign in as an owner, select the same branch, resolve any remaining open activity, then use **Settings → Store devices → Set up offline server**. Pair the other devices again.

The reset clears only the selected business/branch's `pos_store_authorities` row. It revokes active credentials for that assigned device/key across the branch's POS profiles and removes their sessions and outstanding device proofs. For an older assignment without a key, it revokes all credentials with that device ID in the selected branch. Other devices, branches, businesses, grants, sales, payments, working days, shifts, and operation history remain unchanged.

Each confirmation uses a signed 15-minute snapshot bound to the Super Control actor, business, branch name, assignment, credential metadata, and activity counts. A changed assignment, sequence, credential list, branch name, or activity requires a new preview and backup. A guarded D1 transaction writes `branch.offline_server_reset` to the existing audit log, stores the previous assignment and reset reason, revokes the scoped credentials, and removes the assignment. A failure rolls everything back.

The backup does not contain private keys, password material, session tokens, or token hashes. Previously synced sales remain in the cloud. Recovering device-only records requires a backup from the lost device; clearing the cloud assignment cannot recover them.

The Super Control endpoints are:

- `GET /api/super/businesses/:businessId/branches/:branchId/offline-server` — preview and backup metadata.
- `POST /api/super/businesses/:businessId/branches/:branchId/offline-server/reset` — confirmed reset.

They use the existing Cloudflare Access authorization and Control Worker service binding. No new database migration is required. Deploy the Control Worker before Super Control.

Run `npm run test:offline-server-reset` for isolated tests with two businesses and multiple branches. Tests cover Super Control authorization, cross-tenant rejection, confirmation requirements, revocation and child sessions, preserved cloud data, replacement enrollment, busy branches, stale/forged previews, legacy keys, rollback, and concurrent resets.
