# Table management paging

Admin Control's Tables page loads ten tables per page. `GET /api/admin/tables?page=1&pageSize=10` returns `tables` and `pagination: { page, pageSize, hasMore, nextCursor }`. Subsequent requests pass the returned opaque `cursor`; Previous uses the saved cursor for the preceding page. This avoids reading skipped rows during normal navigation. One extra candidate row determines `hasMore` and is not returned.

`q`, `branchId`, and `groupId` filter in SQL before paging. Search is debounced for 500 ms, and changing a filter resets to page one. Cursors are validated against the business and exact filter scope. All SQL remains tenant scoped. The UI clears table selections when changing pages, and its bulk selection action selects only the current page.

Migration `0151_table_management_paging.sql` adds maintained `table_count` and `active_table_count` values to `table_groups`, plus `group_sort_order` and list indexes on `restaurant_tables`. Insert, edit, delete and group-order triggers keep them consistent. The group sidebar reads group records instead of scanning every table. Branch/group metadata is reused between page changes and refreshed after mutations. Table reorder actions explicitly load the affected group's siblings; they never renumber only a partial page. A newly created table without an explicit sort order is appended by the API.

Requests without paging parameters retain the full list for QR Designer and compatible clients. Switching from Tables to QR Designer reloads that complete selection. Native POS table APIs are unchanged.

The isolated D1 regression test measured 29 total row reads for the first page with either 24 or 1,024 tables, 30 for the following cursor page, and 9 for the group sidebar in both cases. These totals include authentication reads. Selective text searches may inspect more candidates. No deployment was performed.
