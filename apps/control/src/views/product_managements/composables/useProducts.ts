import {
  computed,
  onBeforeUnmount,
  onMounted,
  reactive,
  ref,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import { useAdminStore } from "../../../stores/admin";
import { useWorkspacePageActions } from "../../../composables/useWorkspacePageActions";
import { formatCurrency } from "../../../utils/currency";
import {
  createTableExport,
  type TableExportFormat,
} from "../../../utils/tableExport";
import { downloadBlob } from "../../../utils/downloadBlob";
import { saleTimeAgo } from "../../../utils/salesTable";
import { useProductFilterLayout } from "./useProductFilterLayout";
import { useProductPreference } from "./useProductPreference";
import { productTypeCodes } from "../../../../../../shared/productTypes";
import type { ProductFilterChoices } from "../productFilters";
import {
  defaultProductColumns,
  emptyProductFilters,
  productColumnKeys,
  type ProductColumn,
  type ProductOptions,
  type ProductPage,
  type ProductRow,
} from "../types";
import type ProductEditorDialog from "../components/ProductEditorDialog.vue";

export function useProducts() {
  const route = useRoute();
  const store = useAdminStore(),
    { t, locale } = useI18n();
  const editor = ref<InstanceType<typeof ProductEditorDialog>>();
  const products = ref<ProductRow[]>([]),
    options = ref<ProductOptions>({
      categories: [],
      revenueGroups: [],
      productCodeSeries: [],
      menus: [],
      printers: [],
    });
  const loading = ref(false),
    error = ref(""),
    optionsError = ref(""),
    opening = ref(false);
  const page = ref(1),
    total = ref(0),
    hasMore = ref(false),
    pageSize = useProductPreference(
      "products-page-size",
      ["20", "50", "100"],
      "20",
    );
  const search = ref(""),
    appliedSearch = ref(""),
    searchPending = ref(false);
  const filters = reactive(emptyProductFilters()),
    draftFilters = ref(emptyProductFilters()),
    filtersOpen = ref(false);
  function readRouteFilters() {
    const next = emptyProductFilters();
    for (const key of Object.keys(next) as (keyof typeof next)[]) {
      if (key !== "tagIds" && typeof route.query[key] === "string")
        next[key] = route.query[key] as string;
    }
    Object.assign(filters, next);
    search.value = typeof route.query.q === "string" ? route.query.q : "";
    appliedSearch.value = search.value.trim();
  }
  readRouteFilters();
  watch(() => route.query, readRouteFilters);
  const filterLayout = useProductFilterLayout(filters);
  const filterValues = computed({
    get: () => ({ ...filters, tagIds: [...filters.tagIds] }),
    set: (value) => Object.assign(filters, value),
  });
  const columnsOpen = ref(false),
    exportOpen = ref(false),
    exporting = ref(false),
    exportError = ref("");
  const exportFormat = ref<TableExportFormat>("xlsx"),
    exportScope = ref("page"),
    exportKeys = ref<ProductColumn[]>([]);
  const preferenceKey = computed(
    () => "products-columns-v1:" + store.business.id + ":" + store.user.id,
  );
  function readColumns(): ProductColumn[] {
    try {
      const saved: unknown = JSON.parse(
        localStorage.getItem(preferenceKey.value) || "null",
      );
      if (Array.isArray(saved)) {
        const valid = [
          ...new Set(
            saved.filter((key): key is ProductColumn =>
              productColumnKeys.includes(key),
            ),
          ),
        ];
        if (valid.length) return valid;
      }
    } catch {
      /* Optional browser preferences. */
    }
    return [...defaultProductColumns];
  }
  const visibleColumns = ref<ProductColumn[]>(readColumns());
  watch(preferenceKey, () => (visibleColumns.value = readColumns()));
  watch(
    visibleColumns,
    (value) => {
      try {
        localStorage.setItem(preferenceKey.value, JSON.stringify(value));
      } catch {
        /* Optional. */
      }
    },
    { deep: true },
  );
  const columns = computed(() => [
    ...visibleColumns.value.map((key) => ({
      key,
      label: t("productManagement.columns." + key),
      width:
        key === "name"
          ? "minmax(220px, 1fr)"
          : key === "priceCents"
            ? "120px"
            : "160px",
      align: key === "priceCents" ? "end" : "start",
    })),
    { key: "actions" as const, label: "", width: "48px", align: "end" },
  ]);
  const minWidth = computed(() =>
    visibleColumns.value.reduce(
      (sum, key) =>
        sum + (key === "name" ? 236 : key === "priceCents" ? 136 : 176),
      // Action column + inner/row padding + optional checkbox and its gap.
      48 + 32 + (store.isReadOnly ? 0 : 30),
    ),
  );
  const categoryOptions = computed(() => [
    { value: "", label: t("menus.allCategories") },
    ...options.value.categories.map((c) => ({
      value: c.id,
      label: c.nameKm || c.name,
    })),
  ]);
  const revenueOptions = computed(() => [
    { value: "", label: t("revenueGroups.all") },
    ...options.value.revenueGroups.map((g) => ({ value: g.id, label: g.name })),
  ]);
  const activeOptions = computed(() => [
    { value: "", label: t("productManagement.allStatuses") },
    { value: "1", label: t("pages.catalog.productStatus.active") },
    { value: "0", label: t("pages.catalog.productStatus.inactive") },
  ]);
  const yesNoOptions = computed(() => [
    { value: "", label: t("productManagement.any") },
    { value: "1", label: t("productManagement.yes") },
    { value: "0", label: t("productManagement.no") },
  ]);
  const sortOptions = computed(() =>
    ["name", "code", "category", "price", "created", "updated"].map(
      (value) => ({ value, label: t("productManagement.sorts." + value) }),
    ),
  );
  const filterChoices = computed<ProductFilterChoices>(() => ({
    category_id: categoryOptions.value,
    product_type: [
      { value: "", label: t("productService.allTypes") },
      ...productTypeCodes.map((value) => ({
        value,
        label: t("productService.types." + value),
      })),
    ],
    active: activeOptions.value,
    revenue_group: revenueOptions.value,
    allow_sale: yesNoOptions.value,
    published: yesNoOptions.value,
    menu_id: [
      { value: "", label: t("productManagement.allMenus") },
      ...(options.value.menus || []).map((menu) => ({
        value: menu.id,
        label: menu.name,
      })),
    ],
    printer_id: [
      { value: "", label: t("productManagement.allPrinters") },
      ...(options.value.printers || []).map((printer) => ({
        value: printer.id,
        label: printer.name,
      })),
    ],
    printer_assignment: [
      { value: "", label: t("productManagement.anyPrinterAssignment") },
      { value: "assigned", label: t("productManagement.hasPrinter") },
      { value: "unassigned", label: t("productManagement.noPrinter") },
    ],
    menu_assignment: [
      { value: "", label: t("productOverview.anyMenu") },
      { value: "assigned", label: t("productOverview.hasMenu") },
      { value: "unassigned", label: t("productOverview.noMenu") },
    ],
    sort: sortOptions.value.flatMap((option) =>
      ["asc", "desc"].map((direction) => ({
        value: option.value + ":" + direction,
        label:
          option.label +
          " · " +
          t(
            direction === "asc"
              ? "customers.ascending"
              : "customers.descending",
          ),
      })),
    ),
  }));
  const filterCount = computed(
    () =>
      [
        filters.category_id,
        filters.product_type,
        filters.revenue_group,
        filters.active,
        filters.published,
        filters.featured,
        filters.missing_photo,
        filters.missing_price,
        filters.allow_sale,
        filters.menu_id,
        filters.menu_assignment,
        filters.printer_id,
        filters.printer_assignment,
        ...filters.tagIds,
      ].filter(Boolean).length,
  );
  const hasFilters = computed(() =>
    Boolean(
      search.value ||
      filterCount.value ||
      filters.sort !== "name" ||
      filters.direction !== "asc",
    ),
  );
  const quickFilterKeys = [
    "published",
    "active",
    "featured",
    "missing_photo",
    "missing_price",
  ] as const;
  const quickFilters = [
    { id: "all", values: {} },
    { id: "published", values: { published: "1" } },
    { id: "unpublished", values: { published: "0" } },
    { id: "active", values: { active: "1" } },
    { id: "inactive", values: { active: "0" } },
    { id: "featured", values: { featured: "1" } },
    { id: "missingPhoto", values: { missing_photo: "1" } },
    { id: "missingPrice", values: { missing_price: "1" } },
  ] satisfies {
    id: string;
    values: Partial<Record<(typeof quickFilterKeys)[number], string>>;
  }[];
  const quickFilterOptions = computed(() =>
    quickFilters.map((filter) => ({
      id: filter.id,
      label: t("productQuick." + filter.id),
    })),
  );
  const selectedQuickFilter = computed(
    () =>
      quickFilters.find((filter) =>
        filter.id === "all"
          ? !filterCount.value && !search.value
          : quickFilterKeys.every(
              (key) =>
                filters[key] ===
                ((
                  filter.values as Partial<
                    Record<(typeof quickFilterKeys)[number], string>
                  >
                )[key] || ""),
            ),
      )?.id || "",
  );
  function selectQuickFilter(id: string) {
    const preset = quickFilters.find((filter) => filter.id === id);
    if (!preset) return;
    if (id === "all") {
      clearFilters();
      return;
    }
    for (const key of quickFilterKeys) filters[key] = "";
    Object.assign(filters, preset.values);
  }
  function query(nextPage = 1) {
    const params = new URLSearchParams({
      page: String(nextPage),
      page_size: pageSize.value,
      sort: filters.sort,
      direction: filters.direction,
    });
    if (appliedSearch.value) params.set("q", appliedSearch.value);
    for (const key of [
      "category_id",
      "product_type",
      "revenue_group",
      "active",
      "published",
      "featured",
      "missing_photo",
      "missing_price",
      "allow_sale",
      "menu_id",
      "menu_assignment",
      "printer_id",
      "printer_assignment",
    ] as const)
      if (filters[key]) params.set(key, filters[key]);
    for (const id of filters.tagIds) params.append("tag_id", id);
    return params;
  }
  let request: AbortController | undefined,
    optionsRequest: AbortController | undefined,
    exportRequest: AbortController | undefined;
  async function load(nextPage = 1) {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result: ProductPage = await store.request(
        "/api/admin/products?" + query(nextPage),
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      products.value = result.products;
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
  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    optionsError.value = "";
    try {
      const result: ProductOptions = await store.request(
        "/api/admin/products/options",
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      options.value = result;
      store.catalogProductCodeSeries = result.productCodeSeries;
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value =
          cause instanceof Error
            ? cause.message
            : t("productManagement.loadFailed");
    }
  }
  async function refresh() {
    await Promise.all([load(page.value), loadOptions()]);
  }
  function openNewProduct() {
    if (!store.isReadOnly && !opening.value) editor.value?.openNewProduct();
  }
  function editProduct(row: ProductRow) {
    return openProduct(row, false);
  }
  function duplicateProduct(row: ProductRow) {
    return openProduct(row, true);
  }
  function rowActions(row: ProductRow) {
    return [
      {
        label: t("common.edit"),
        icon: "lucide-pencil",
        disabled: store.isReadOnly || opening.value,
        onClick: () => editProduct(row),
      },
      {
        label: t("productDuplicate.duplicate"),
        icon: "lucide-copy",
        disabled: store.isReadOnly || opening.value,
        onClick: () => duplicateProduct(row),
      },
    ];
  }
  async function openProduct(row: ProductRow, duplicate: boolean) {
    if (store.isReadOnly || opening.value) return;
    opening.value = true;
    error.value = "";
    try {
      const detail = await store.fetchCatalogProduct(row.id);
      if (!detail.product) throw Error(t("productManagement.notFound"));
      if (duplicate)
        await editor.value?.openDuplicateProduct(
          detail.product,
          detail.priceEntries,
        );
      else editor.value?.openEditProduct(detail.product, detail.priceEntries);
    } catch (cause) {
      error.value =
        cause instanceof Error
          ? cause.message
          : t("productManagement.loadFailed");
    } finally {
      opening.value = false;
    }
  }
  async function saved(wasEditing: boolean) {
    await load(wasEditing ? page.value : 1);
    await loadOptions();
  }
  function openFilters() {
    draftFilters.value = { ...filters, tagIds: [...filters.tagIds] };
    filtersOpen.value = true;
  }
  function applyFilters() {
    Object.assign(filters, {
      ...draftFilters.value,
      tagIds: [...draftFilters.value.tagIds],
    });
    filtersOpen.value = false;
  }
  function clearFilters() {
    search.value = "";
    appliedSearch.value = "";
    Object.assign(filters, emptyProductFilters());
  }
  const relativeNow = ref(Date.now());
  let relativeTimer: ReturnType<typeof setInterval>;
  function activityLabel(row: ProductRow) {
    return saleTimeAgo(
      { created_at: row.updatedAt || row.createdAt || "", settled_at: null },
      relativeNow.value,
      locale.value,
    );
  }
  function toggleColumn(key: ProductColumn, checked: boolean) {
    if (checked && !visibleColumns.value.includes(key))
      visibleColumns.value = [...visibleColumns.value, key];
    else if (!checked && visibleColumns.value.length > 1)
      visibleColumns.value = visibleColumns.value.filter(
        (item) => item !== key,
      );
  }
  function moveColumn(key: ProductColumn, offset: number) {
    const list = [...visibleColumns.value],
      index = list.indexOf(key),
      target = index + offset;
    if (index < 0 || target < 0 || target >= list.length) return;
    [list[index], list[target]] = [list[target], list[index]];
    visibleColumns.value = list;
  }
  function cellValue(row: ProductRow, key: ProductColumn): string | number {
    if (key === "productType")
      return t("productService.types." + (row.productType ?? "standard"));
    if (key === "serviceDurationMin") return row.serviceDurationMin ?? "";
    if (key === "revenueGroup")
      return (
        options.value.revenueGroups.find((g) => g.id === row.revenueGroup)
          ?.name ||
        row.revenueGroup ||
        ""
      );
    if (key === "tags") return row.tags.map((tag) => tag.name).join(", ");
    if (key === "isActive")
      return t(
        row.isActive
          ? "pages.catalog.productStatus.active"
          : "pages.catalog.productStatus.inactive",
      );
    if (
      [
        "allowSale",
        "isAvailable",
        "isFeatured",
        "requireSelectEmployee",
      ].includes(key)
    )
      return t(row[key] ? "productManagement.yes" : "productManagement.no");
    if (key === "createdAt" || key === "updatedAt") {
      if (!row[key]) return "";
      const raw = String(row[key]);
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
            hourCycle: "h23",
          }).format(date);
    }
    const value = row[key];
    return typeof value === "string" || typeof value === "number" ? value : "";
  }
  let exportSnapshot: { rows: ProductRow[]; query: string; total: number } = {
    rows: [],
    query: "",
    total: 0,
  };
  function openExport() {
    if (loading.value || searchPending.value || !products.value.length) return;
    exportSnapshot = {
      rows: [...products.value],
      query: query().toString(),
      total: total.value,
    };
    exportKeys.value = [...visibleColumns.value];
    exportError.value = "";
    exportOpen.value = true;
  }
  async function exportProducts() {
    if (exporting.value || !exportKeys.value.length) return;
    const controller = new AbortController();
    exportRequest = controller;
    exporting.value = true;
    exportError.value = "";
    try {
      let rows = exportSnapshot.rows;
      if (exportScope.value === "all") {
        rows = [];
        const seen = new Set<string>();
        for (let next = 1; ; next++) {
          const params = new URLSearchParams(exportSnapshot.query);
          params.set("page", String(next));
          params.set("page_size", "100");
          const result: ProductPage = await store.request(
            "/api/admin/products?" + params,
            { signal: controller.signal },
          );
          if (result.total !== exportSnapshot.total)
            throw Error(t("productManagement.exportChanged"));
          for (const row of result.products) {
            if (seen.has(row.id))
              throw Error(t("productManagement.exportChanged"));
            seen.add(row.id);
            rows.push(row);
          }
          if (!result.has_more) break;
          if (!result.products.length)
            throw Error(t("productManagement.loadFailed"));
        }
      }
      if (exportScope.value === "all" && rows.length !== exportSnapshot.total)
        throw Error(t("productManagement.exportChanged"));
      const keys = [...exportKeys.value],
        blob = await createTableExport(
          exportFormat.value,
          keys.map((key) => t("productManagement.columns." + key)),
          rows.map((row) => keys.map((key) => cellValue(row, key))),
          [],
          "Products",
        );
      if (controller.signal.aborted) return;
      downloadBlob(blob, "products." + exportFormat.value);
      exportOpen.value = false;
    } catch (cause) {
      if (!controller.signal.aborted)
        exportError.value =
          cause instanceof Error
            ? cause.message
            : t("productManagement.loadFailed");
    } finally {
      exporting.value = false;
    }
  }
  function closeExport() {
    exportRequest?.abort();
    exportOpen.value = false;
  }
  const pageActions = computed(() => [
    {
      label: t("sales.showHideColumns"),
      icon: "lucide-columns-3",
      onClick: () => (columnsOpen.value = true),
    },
    {
      label: t("sales.exportTitle"),
      icon: "lucide-download",
      disabled: loading.value || searchPending.value || !products.value.length,
      onClick: openExport,
    },
  ]);
  useWorkspacePageActions(
    "products",
    { "new-product": openNewProduct },
    () => !loading.value,
  );
  let debounce: ReturnType<typeof setTimeout>;
  watch(search, (value) => {
    clearTimeout(debounce);
    searchPending.value = true;
    debounce = setTimeout(() => {
      appliedSearch.value = value.trim();
      searchPending.value = false;
    }, 1000);
  });
  watch(
    () => JSON.stringify([filters, appliedSearch.value, pageSize.value]),
    () => void load(1),
  );
  onMounted(() => {
    void Promise.all([load(), loadOptions()]);
    relativeTimer = setInterval(() => (relativeNow.value = Date.now()), 30000);
  });
  onBeforeUnmount(() => {
    clearTimeout(debounce);
    request?.abort();
    optionsRequest?.abort();
    exportRequest?.abort();
    clearInterval(relativeTimer);
  });
  return {
    quickFilterOptions,
    selectedQuickFilter,
    selectQuickFilter,
    ...filterLayout,
    filterValues,
    filterChoices,
    activityLabel,
    store,
    t,
    editor,
    products,
    options,
    loading,
    opening,
    error,
    optionsError,
    page,
    total,
    hasMore,
    pageSize,
    search,
    searchPending,
    filters,
    draftFilters,
    filtersOpen,
    columnsOpen,
    visibleColumns,
    columns,
    minWidth,
    productColumnKeys,
    defaultProductColumns,
    exportOpen,
    exporting,
    exportError,
    exportFormat,
    exportScope,
    exportKeys,
    categoryOptions,
    revenueOptions,
    activeOptions,
    yesNoOptions,
    sortOptions,
    filterCount,
    hasFilters,
    load,
    refresh,
    openNewProduct,
    editProduct,
    rowActions,
    saved,
    openFilters,
    applyFilters,
    clearFilters,
    toggleColumn,
    moveColumn,
    cellValue,
    openExport,
    exportProducts,
    closeExport,
    pageActions,
    money: (amount: number) => formatCurrency(amount, store.business.currency),
  };
}
