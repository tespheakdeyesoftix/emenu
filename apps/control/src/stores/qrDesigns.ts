import { controlTokenStorage } from "../utils/controlToken";
import { defineStore } from "pinia";
import type { QrDesign, RestaurantTable, TableGroup } from "../types/qrDesign";
import type { BranchOption, MenuNode } from "../types/menu";
import { khmerError } from "../utils/khmer";

const API = import.meta.env.VITE_API_BASE_URL || "http://localhost:8787";
export type TablePageFilters = { query: string; branchId: string; groupId: string };

async function request(path: string, init?: RequestInit) {
  const token = controlTokenStorage().getItem("mf_token");
  const response = await fetch(`${API}${path}`, {
    ...init,
    credentials: "include",
    headers: {
      ...(init?.body instanceof FormData
        ? {}
        : { "content-type": "application/json" }),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...init?.headers,
    },
  });
  const data = await response.json();
  if (!response.ok) throw new Error(khmerError(data.error));
  return data;
}

async function requestTables() {
  const [groups, tables, branches] = await Promise.all([
    request("/api/admin/table-groups"),
    request("/api/admin/tables"),
    request("/api/admin/branches"),
  ]);
  return { groups: groups.groups, tables: tables.tables, branches: branches.branches };
}

export const useQrDesignStore = defineStore("qr-designs", {
  state: () => ({
    designs: [] as QrDesign[],
    groups: [] as TableGroup[],
    tables: [] as RestaurantTable[],
    branches: [] as BranchOption[],
    menus: [] as MenuNode[],
    allowCategoryBrowsing: false,
    loading: false,
    loaded: false,
    tablesLoaded: false,
    tableRequestVersion: 0,
    tablePaging: null as (TablePageFilters & { page: number; hasMore: boolean; nextCursor: string | null }) | null,
    tablePageCursors: [null] as (string | null)[],
  }),
  getters: {
    activeBranches: (state) => state.branches.filter((branch) => branch.isActive),
    activeGroups: (state) =>
      state.groups.filter((group) => Boolean(group.isActive) && state.branches.some((branch) => branch.id === group.branchId && branch.isActive)),
    activeTables: (state) =>
      state.tables.filter(
        (table) => Boolean(table.isActive) && Boolean(table.groupIsActive) && state.branches.some((branch) => branch.id === table.branchId && branch.isActive),
      ),
  },
  actions: {
    async loadTables(force = false) {
      if (this.tablesLoaded && !this.tablePaging && !force) return;
      const version = ++this.tableRequestVersion;
      this.loading = true;
      try {
        const data = await requestTables();
        if (version !== this.tableRequestVersion) return;
        Object.assign(this, data);
        this.tablePaging = null;
        this.tablesLoaded = true;
      } finally {
        if (version === this.tableRequestVersion) this.loading = false;
      }
    },
    async loadTablePage(filters: TablePageFilters, page = 1, refreshMetadata = false) {
      const previous = this.tablePaging;
      if (!previous || previous.query !== filters.query || previous.branchId !== filters.branchId || previous.groupId !== filters.groupId) page = 1;
      const version = ++this.tableRequestVersion;
      const params = new URLSearchParams({ page: String(page), pageSize: "10" });
      if (filters.branchId) params.set("branchId", filters.branchId);
      if (filters.groupId) params.set("groupId", filters.groupId);
      if (filters.query.trim()) params.set("q", filters.query.trim());
      const cursor = page > 1 ? this.tablePageCursors[page - 1] : null;
      if (cursor) params.set("cursor", cursor);
      const metadata = refreshMetadata || !this.tablesLoaded;
      this.loading = true;
      try {
        const [result, groups, branches] = await Promise.all([
          request("/api/admin/tables?" + params),
          metadata ? request("/api/admin/table-groups") : null,
          metadata ? request("/api/admin/branches") : null,
        ]);
        if (version !== this.tableRequestVersion) return;
        this.tables = result.tables;
        if (groups) this.groups = groups.groups;
        if (branches) this.branches = branches.branches;
        this.tablePageCursors = page === 1 ? [null] : this.tablePageCursors.slice(0, page);
        this.tablePageCursors[page] = result.pagination.nextCursor;
        this.tablePaging = { ...filters, page, hasMore: result.pagination.hasMore, nextCursor: result.pagination.nextCursor };
        this.tablesLoaded = true;
        this.loaded = false; // QR Designer must reload its complete table selection.
      } finally {
        if (version === this.tableRequestVersion) this.loading = false;
      }
    },
    async refreshTables() {
      if (this.tablePaging) await this.loadTablePage(this.tablePaging, 1, true);
      else await this.loadTables(true);
    },
    async tableSiblings(groupId: string) {
      return (await request("/api/admin/tables?" + new URLSearchParams({ groupId }))).tables as RestaurantTable[];
    },
    async load(force = false) {
      if (this.loaded && !this.tablePaging && !force) return;
      const version = ++this.tableRequestVersion;
      this.loading = true;
      try {
        const [designs, tableData, menus] = await Promise.all([
          request("/api/admin/qr-designs"),
          requestTables(),
          request("/api/admin/menus"),
        ]);
        if (version !== this.tableRequestVersion) return;
        this.designs = designs.designs;
        Object.assign(this, tableData);
        this.menus = menus.menus;
        this.allowCategoryBrowsing = designs.allowCategoryBrowsing === true;
        this.tablesLoaded = true;
        this.loaded = true;
        this.tablePaging = null;
      } finally {
        if (version === this.tableRequestVersion) this.loading = false;
      }
    },
    async refreshCategoryBrowsing() {
      const { allowCategoryBrowsing } = await request("/api/admin/qr-designs?settings=1");
      this.allowCategoryBrowsing = allowCategoryBrowsing === true;
    },
    async createDesign(payload: Partial<QrDesign>) {
      const result = await request("/api/admin/qr-designs", {
        method: "POST",
        body: JSON.stringify(payload),
      });
      await this.load(true);
      return result.id as string;
    },
    async updateDesign(design: QrDesign) {
      await request(`/api/admin/qr-designs/${design.id}`, {
        method: "PUT",
        body: JSON.stringify(design),
      });
      await this.load(true);
    },
    async duplicateDesign(id: string) {
      await request(`/api/admin/qr-designs/${id}/duplicate`, {
        method: "POST",
      });
      await this.load(true);
    },
    async setDefault(id: string) {
      await request(`/api/admin/qr-designs/${id}/default`, { method: "PATCH" });
      await this.load(true);
    },
    async deleteDesign(id: string) {
      await request(`/api/admin/qr-designs/${id}`, { method: "DELETE" });
      await this.load(true);
    },
    async addGroup(name: string, branchId: string) {
      await request("/api/admin/table-groups", {
        method: "POST",
        body: JSON.stringify({ name, branchId, sortOrder: this.groups.filter((group) => group.branchId === branchId).length }),
      });
      await this.refreshTables();
    },
    async updateGroup(group: TableGroup) {
      await request(`/api/admin/table-groups/${group.id}`, {
        method: "PUT",
        body: JSON.stringify(group),
      });
      await this.refreshTables();
    },
    async reorderGroups(groups: TableGroup[]) {
      await request("/api/admin/table-groups/reorder", {
        method: "PUT",
        body: JSON.stringify({
          items: groups.map((group, index) => ({
            id: group.id,
            sortOrder: index,
          })),
        }),
      });
      await this.refreshTables();
    },
    async archiveGroup(group: TableGroup) {
      await request(`/api/admin/table-groups/${group.id}`, {
        method: "DELETE",
      });
      await this.refreshTables();
    },
    async addTable(payload: Partial<RestaurantTable>) {
      await request("/api/admin/tables", {
        method: "POST",
        body: JSON.stringify({ ...payload, ...(this.tablePaging ? {} : { sortOrder: this.tables.length }) }),
      });
      await this.refreshTables();
    },
    async updateTable(table: RestaurantTable) {
      await request(`/api/admin/tables/${table.id}`, {
        method: "PUT",
        body: JSON.stringify(table),
      });
      await this.refreshTables();
    },
    async reorderTables(groupId: string, tables: RestaurantTable[]) {
      await request("/api/admin/tables/reorder", {
        method: "PUT",
        body: JSON.stringify({
          groupId,
          items: tables.map((table, index) => ({
            id: table.id,
            sortOrder: index,
          })),
        }),
      });
      await this.refreshTables();
    },
    async archiveTable(table: RestaurantTable) {
      await request(`/api/admin/tables/${table.id}`, { method: "DELETE" });
      await this.refreshTables();
    },
    async deleteTables(tableIds: string[], groupIds: string[], includeGroupTables: boolean) {
      const result = (await request("/api/admin/tables/bulk-delete", {
        method: "POST",
        body: JSON.stringify({ tableIds, groupIds, includeGroupTables }),
      })) as {
        deletedTableIds: string[];
        deletedGroupIds: string[];
        keptTableCount: number;
        keptGroupCount: number;
      };
      if (this.tablePaging) {
        await this.refreshTables();
        return result;
      }
      const deletedTables = new Set(result.deletedTableIds);
      const deletedGroups = new Set(result.deletedGroupIds);
      this.tables = this.tables.filter(({ id }) => !deletedTables.has(id));

      const countsByGroup = new Map<string, { tableCount: number; activeTableCount: number }>();
      for (const table of this.tables) {
        const counts = countsByGroup.get(table.groupId) ?? { tableCount: 0, activeTableCount: 0 };
        counts.tableCount++;
        if (table.isActive) counts.activeTableCount++;
        countsByGroup.set(table.groupId, counts);
      }
      this.groups = this.groups
        .filter(({ id }) => !deletedGroups.has(id))
        .map((group) => ({
          ...group,
          tableCount: countsByGroup.get(group.id)?.tableCount ?? 0,
          activeTableCount: countsByGroup.get(group.id)?.activeTableCount ?? 0,
        }));
      return result;
    },
  },
});
