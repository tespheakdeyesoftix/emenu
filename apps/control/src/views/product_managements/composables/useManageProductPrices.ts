import { computed, onMounted, onBeforeUnmount, ref, watch } from "vue";
import { onBeforeRouteLeave } from "vue-router";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import { useProductPreference } from "./useProductPreference";
import { usePriceAutosave } from "./usePriceAutosave";
import type {
  ManagedPricePage,
  ManagedPriceOptions,
  ManagedPriceList,
  PriceCell,
} from "../../../../../../shared/manageProductPrices";

export function useManageProductPrices() {
  const store = useAdminStore(),
    { t } = useI18n();
  const search = ref(""),
    appliedSearch = ref(""),
    categoryId = ref(""),
    pageSize = useProductPreference(
      "managed-prices-page-size",
      ["20", "50", "100"],
      "20",
    );
  const options = ref<ManagedPriceOptions>({ categories: [], priceLists: [] }),
    data = ref<ManagedPricePage>({
      products: [],
      priceEntries: [],
      page: 1,
      pageSize: Number(pageSize.value),
      total: 0,
      hasMore: false,
    });
  const loading = ref(true),
    error = ref(""),
    ready = ref(false);
  let controller: AbortController | undefined,
    searchTimer: ReturnType<typeof setTimeout>,
    queuedPage: number | null = null;
  const autosave = usePriceAutosave(
    async (cell, amount) => {
      if (store.isReadOnly) throw Error(t("managePricePaging.readOnly"));
      return store.saveProductPrice({
        productId: cell.productId,
        priceListId: cell.priceListId,
        portionId: cell.portionId,
        priceCents: amount,
      });
    },
    (cell, amount) => {
      data.value.priceEntries = data.value.priceEntries.filter(
        (entry) =>
          !(
            entry.productId === cell.productId &&
            entry.priceListId === cell.priceListId &&
            entry.portionId === cell.portionId
          ),
      );
      if (amount !== null)
        data.value.priceEntries.push({
          productId: cell.productId,
          priceListId: cell.priceListId,
          portionId: cell.portionId,
          priceCents: amount,
        });
      if (cell.isNormal && amount !== null) {
        const product = data.value.products.find(
          (product) => product.id === cell.productId,
        );
        if (product) {
          if (cell.portionId) {
            const portion = product.portions.find(
              (portion) => portion.id === cell.portionId,
            );
            if (portion) portion.priceCents = amount;
          } else product.priceCents = amount;
        }
      }
    },
    {
      required: () => t("managePricePaging.required"),
      invalid: () => t("managePricePaging.invalid"),
      failed: () => t("managePricePaging.saveFailed"),
    },
  );
  const rows = computed(() =>
    data.value.products.flatMap((product) =>
      product.portions.length
        ? product.portions.map((portion) => ({
            productId: product.id,
            portionId: portion.id as string | null,
            key: product.id + ":" + portion.id,
            label: product.name + " · " + portion.labelKm,
            normalFallback: portion.priceCents,
          }))
        : [
            {
              productId: product.id,
              portionId: null as string | null,
              key: product.id + ":base",
              label: product.name,
              normalFallback: product.priceCents,
            },
          ],
    ),
  );
  type Row = (typeof rows.value)[number];
  const cell = (row: Row, list: ManagedPriceList): PriceCell => ({
    key: row.key + ":" + list.id,
    productId: row.productId,
    portionId: row.portionId,
    priceListId: list.id,
    isNormal: Boolean(list.isNormal),
  });
  const entry = (row: Row, list: ManagedPriceList) =>
    data.value.priceEntries.find(
      (entry) =>
        entry.productId === row.productId &&
        entry.portionId === row.portionId &&
        entry.priceListId === list.id,
    );
  function normalPrice(row: Row) {
    const normal = options.value.priceLists.find((list) => list.isNormal);
    return normal
      ? (entry(row, normal)?.priceCents ?? row.normalFallback)
      : row.normalFallback;
  }
  watch(
    [rows, () => options.value.priceLists, () => data.value.priceEntries],
    () => {
      for (const row of rows.value)
        for (const list of options.value.priceLists)
          autosave.seed(
            cell(row, list),
            entry(row, list)?.priceCents ??
              (list.isNormal ? row.normalFallback : ""),
          );
    },
    { deep: true },
  );
  async function load(next = 1) {
    if (autosave.pending.value) {
      queuedPage = next;
      return;
    }
    controller?.abort();
    const request = new AbortController();
    controller = request;
    loading.value = true;
    error.value = "";
    const params = new URLSearchParams({
      page: String(next),
      page_size: pageSize.value,
    });
    if (appliedSearch.value) params.set("q", appliedSearch.value);
    if (categoryId.value) params.set("category_id", categoryId.value);
    try {
      const [result, metadata] = await Promise.all([
        store.request("/api/admin/product-prices?" + params, {
          signal: request.signal,
        }) as Promise<ManagedPricePage>,
        ready.value
          ? Promise.resolve(null)
          : (store.request("/api/admin/product-prices/options", {
              signal: request.signal,
            }) as Promise<ManagedPriceOptions>),
      ]);
      if (request.signal.aborted) return;
      autosave.reset();
      data.value = result;
      if (metadata) options.value = metadata;
      ready.value = true;
    } catch (cause) {
      if (!request.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("managePricePaging.loadFailed");
    } finally {
      if (controller === request) loading.value = false;
    }
  }
  watch(search, (value) => {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => (appliedSearch.value = value.trim()), 1000);
  });
  watch([appliedSearch, categoryId, pageSize], () => {
    void load(1);
  });
  watch(autosave.pending, (pending) => {
    if (!pending && queuedPage !== null) {
      const next = queuedPage;
      queuedPage = null;
      void load(next);
    }
  });
  function beforeUnload(event: BeforeUnloadEvent) {
    if (autosave.pending.value) {
      event.preventDefault();
      event.returnValue = "";
    }
  }
  onBeforeRouteLeave(async () => autosave.flush());
  onMounted(() => {
    void load();
    window.addEventListener("beforeunload", beforeUnload);
  });
  onBeforeUnmount(() => {
    controller?.abort();
    clearTimeout(searchTimer);
    window.removeEventListener("beforeunload", beforeUnload);
  });
  const categoryOptions = computed(() => [
    { value: "", label: t("menus.allCategories") },
    ...options.value.categories.map((category) => ({
      value: category.id,
      label: category.name,
    })),
  ]);
  const columns = computed(() => [
    "minmax(16rem,1.2fr)",
    ...options.value.priceLists.map(() => "minmax(12rem,1fr)"),
  ]);
  const showing = computed(() =>
    t("sales.showing", {
      from: data.value.total
        ? (data.value.page - 1) * data.value.pageSize + 1
        : 0,
      to: Math.min(data.value.page * data.value.pageSize, data.value.total),
      total: data.value.total,
    }),
  );
  function status(row: Row, list: ManagedPriceList) {
    const key = cell(row, list).key;
    return (
      autosave.errors[key] ||
      (autosave.statuses[key] === "saving"
        ? t("managePricePaging.saving")
        : autosave.statuses[key] === "saved"
          ? t("managePricePaging.saved")
          : !list.isNormal && String(autosave.drafts[key] ?? "") === ""
            ? t("managePricePaging.fallback", { price: normalPrice(row) })
            : "")
    );
  }
  return {
    store,
    t,
    search,
    categoryId,
    pageSize,
    options,
    data,
    loading,
    error,
    ready,
    rows,
    columns,
    cell,
    normalPrice,
    categoryOptions,
    showing,
    status,
    autosave,
    load,
    blocked: computed(() => loading.value || autosave.pending.value),
    displayListName: (list: ManagedPriceList) =>
      list.name === "Normal Rate" ? t("managePricePaging.normal") : list.name,
  };
}
