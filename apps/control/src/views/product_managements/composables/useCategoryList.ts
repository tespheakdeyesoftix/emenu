import { computed, onMounted, onBeforeUnmount, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type { TreeKey, TreeNode } from "frappe-ui";
import { useAdminStore, type Category } from "../../../stores/admin";
import { saleTimeAgo } from "../../../utils/salesTable";
import { useProductPreference } from "./useProductPreference";

export type CategoryRow = Category & {
  parentName: string;
  productCount: number;
  childCount: number;
  createdAt: string;
  updatedAt?: string;
};
type CategoryPage = {
  categories: CategoryRow[];
  page: number;
  total: number;
  has_more: boolean;
};
type Branch = CategoryPage & { loading?: boolean; error?: string };
export function useCategoryList() {
  const store = useAdminStore(),
    { t, locale } = useI18n();
  const rows = ref<CategoryRow[]>([]),
    loading = ref(false),
    error = ref(""),
    search = ref(""),
    appliedSearch = ref(""),
    searchPending = ref(false),
    active = ref(""),
    sort = ref("name:asc"),
    pageSize = ref("20"),
    view = useProductPreference(
      "product-categories-view",
      ["list", "tree"],
      "list",
    ),
    page = ref(1),
    total = ref(0),
    hasMore = ref(false),
    expanded = ref<TreeKey[]>([]),
    filtersOpen = ref(false);
  const branches = ref<Record<string, Branch>>({});
  let generation = 0,
    request: AbortController | undefined,
    debounce: ReturnType<typeof setTimeout>;
  const branchRequests = new Set<AbortController>();
  const choices = computed(() => [
    { value: "", label: t("productManagement.allStatuses") },
    { value: "1", label: t("pages.catalog.productStatus.active") },
    { value: "0", label: t("pages.catalog.productStatus.inactive") },
  ]);
  const sortChoices = computed(() =>
    ["name", "created", "order"].flatMap((key) =>
      ["asc", "desc"].map((direction) => ({
        value: key + ":" + direction,
        label:
          t("categoryList.sorts." + key) +
          " · " +
          t("customers." + (direction === "asc" ? "ascending" : "descending")),
      })),
    ),
  );
  function query(next: number, child?: string) {
    const [by, direction] = sort.value.split(":"),
      params = new URLSearchParams({
        page: String(next),
        page_size: pageSize.value,
        view: view.value,
        sort: by,
        direction,
      });
    if (child) params.set("parent_id", child);
    else if (appliedSearch.value) params.set("q", appliedSearch.value);
    if (active.value) params.set("active", active.value);
    return params;
  }
  async function load(next = 1) {
    request?.abort();
    branchRequests.forEach((c) => c.abort());
    branchRequests.clear();
    generation++;
    branches.value = {};
    expanded.value = [];
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result: CategoryPage = await store.request(
        "/api/admin/categories?" + query(next),
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      rows.value = result.categories;
      page.value = result.page;
      total.value = result.total;
      hasMore.value = result.has_more;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("productManagement.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  async function loadBranch(id: string, more = false) {
    const previous = branches.value[id];
    if (previous?.loading) return;
    const current = generation,
      controller = new AbortController();
    branchRequests.add(controller);
    branches.value = {
      ...branches.value,
      [id]: {
        categories: previous?.categories || [],
        page: previous?.page || 0,
        total: previous?.total || 0,
        has_more: previous?.has_more ?? true,
        loading: true,
      },
    };
    try {
      const result: CategoryPage = await store.request(
        "/api/admin/categories?" +
          query(more ? (previous?.page || 0) + 1 : 1, id),
        { signal: controller.signal },
      );
      if (controller.signal.aborted || current !== generation) return;
      branches.value = {
        ...branches.value,
        [id]: {
          ...result,
          categories: more
            ? [...(previous?.categories || []), ...result.categories]
            : result.categories,
        },
      };
    } catch (cause) {
      if (!controller.signal.aborted && current === generation)
        branches.value = {
          ...branches.value,
          [id]: {
            ...branches.value[id],
            loading: false,
            error:
              cause instanceof Error
                ? cause.message
                : t("productManagement.loadFailed"),
          },
        };
    } finally {
      branchRequests.delete(controller);
    }
  }
  watch(expanded, (keys) => {
    for (const key of keys) {
      const id = String(key);
      if (!branches.value[id]) void loadBranch(id);
    }
  });
  const treeNodes = computed<TreeNode[]>(() => {
    const node = (row: CategoryRow, seen: Set<string>): TreeNode => {
      const branch = branches.value[row.id],
        next = new Set([...seen, row.id]);
      const children =
        branch?.categories
          .filter((child) => !seen.has(child.id))
          .map((child) => node(child, next)) || [];
      if (
        !appliedSearch.value &&
        row.childCount &&
        (!branch || branch.loading || branch.error || branch.has_more)
      )
        children.push({
          key: row.id + ":more",
          label: branch?.loading
            ? t("common.loading")
            : branch?.error
              ? t("common.tryAgain")
              : t("categoryList.loadMore"),
          parent: row.id,
          pending: !branch || branch.loading,
          more: !branch?.error,
        });
      return {
        key: row.id,
        label: row.nameKm || row.name,
        row,
        children: appliedSearch.value ? [] : children,
      };
    };
    return rows.value.map((row) => node(row, new Set([row.id])));
  });
  const pageActions = computed(() =>
    ["list", "tree"].map((value) => ({
      label: t("categoryList." + value),
      icon: value === "list" ? "lucide-list" : "lucide-list-tree",
      onClick: () => (view.value = value),
    })),
  );
  const hasFilters = computed(() =>
    Boolean(search.value || active.value || sort.value !== "name:asc"),
  );
  function clearFilters() {
    search.value = "";
    appliedSearch.value = "";
    active.value = "";
    sort.value = "name:asc";
  }
  watch(search, (value) => {
    clearTimeout(debounce);
    searchPending.value = true;
    debounce = setTimeout(() => {
      appliedSearch.value = value.trim();
      searchPending.value = false;
    }, 1000);
  });
  watch([appliedSearch, active, sort, pageSize, view], () => void load(1));
  const now = ref(Date.now());
  let timer: ReturnType<typeof setInterval>;
  function timeAgo(row: CategoryRow) {
    return saleTimeAgo(
      { created_at: row.updatedAt || row.createdAt, settled_at: null },
      now.value,
      locale.value,
    );
  }
  function exactDate(row: CategoryRow) {
    const raw = row.updatedAt || row.createdAt;
    if (!raw) return "";
    const date = new Date(
      /(?:Z|[+-]\d\d:\d\d)$/.test(raw) ? raw : raw.replace(" ", "T") + "Z",
    );
    return Number.isNaN(date.getTime())
      ? ""
      : new Intl.DateTimeFormat("en-GB", {
          timeZone: store.business.timezone,
          day: "2-digit",
          month: "2-digit",
          year: "numeric",
          hour: "2-digit",
          minute: "2-digit",
        }).format(date);
  }
  onMounted(() => {
    void load();
    timer = setInterval(() => (now.value = Date.now()), 30000);
  });
  onBeforeUnmount(() => {
    generation++;
    request?.abort();
    branchRequests.forEach((c) => c.abort());
    clearTimeout(debounce);
    clearInterval(timer);
  });
  return {
    rows,
    loading,
    error,
    search,
    searchPending,
    active,
    sort,
    pageSize,
    view,
    page,
    total,
    hasMore,
    expanded,
    choices,
    sortChoices,
    treeNodes,
    pageActions,
    hasFilters,
    clearFilters,
    load,
    loadBranch,
    timeAgo,
    exactDate,
    filtersOpen,
  };
}
