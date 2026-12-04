# User branch access and default branch

Admin Control and the authenticated API enforce branch access on the server. Owners have all branches. Existing memberships keep their previous access until an owner saves an explicit branch selection. The user editor requires at least one active branch; inactive selected branches retain history access.

`memberships.branch_access_restricted` distinguishes legacy unrestricted access from explicit grants in `user_branch_grants` (`business_id`, `user_id`, `branch_id`). Composite foreign keys prevent cross-business assignments. Grants are read on every authenticated request, including existing native API sessions. Removing a profile's branch blocks that profile immediately. No POS application source changes are required for this backend access check.

`memberships.default_branch_id` stores a separate default per user and business. The default is resolved against active permitted branches, with the business default or first eligible branch as fallback. It never grants access. `GET /api/admin/workspace-branch` reads `{ branches, defaultBranchId }`; branch choices include their addresses, and `PATCH` accepts `{ branchId }`. Workspace and workspace-access responses include the same selection as `branchSelection`. The sidebar card opens a popover on desktop and a bottom sheet on mobile, and is hidden when there is only one eligible active branch. Choosing a card saves immediately; a failed save leaves the chooser open and the current selection intact.

The default initializes branch-aware lists, dashboards, reports, and new transaction forms. Explicit page filters can select another permitted branch or all permitted branches. Existing transactions retain their saved branch. Workflow-specific eligibility, such as Booking being enabled for a branch, still applies.

The request-scoped database in `worker/branchAccess.ts` adds branch conditions before SQLite runs reads, joins, subqueries, aggregates, exports, and direct ID lookups. It also covers sale, shift, online-order, and booking child tables. UPDATE/DELETE targets receive a branch condition as well; insertion and branch changes continue to validate their references in their API handlers. Main-qualified reads, numbered bind parameters, recursive CTEs, SQLite row IDs, and index hints are handled explicitly. The schema inventory test fails when a migration introduces a branch-bearing table absent from this boundary.

KV directories, cached report data, booking results, and calendar revision tokens include the permission scope, so unrestricted or previously permitted data cannot satisfy a restricted request. The native profile check also enforces current branch grants when delivering real-time order events.

Business-wide resources without a branch, anonymous customer website routes, and business integration-key APIs keep their existing authorization contracts. These user permissions apply to authenticated Admin Control and native user sessions; they do not redefine public-link or business integration-key authorization.

Local migrations: `0158_user_default_branch.sql` and `0159_user_branch_access.sql`.

Run `npm run test:branch-access` for schema coverage, tenant guards, SQL boundaries and defaults. `npm run test:pos-api` includes the end-to-end branch-access case and cache/session revocation checks.
