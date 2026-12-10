import { computed, reactive, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  useAdminStore,
  type Category,
  type MediaImage,
} from "../../../stores/admin";
import { inheritedCategoryDefaults } from "../../../../../../shared/categoryDefaults";
import { useWorkspacePageActions } from "../../../composables/useWorkspacePageActions";
import type { ProductOptions } from "../types";
import { useCategoryList, type CategoryRow } from "./useCategoryList";

export function useProductCategories() {
  const store = useAdminStore(),
    { t } = useI18n();
  const options = ref<ProductOptions>({
    categories: [],
    revenueGroups: [],
    productCodeSeries: [],
    menus: [],
    printers: [],
  });
  const listing = useCategoryList();
  const { rows, loading, error, search, load } = listing;
  const saving = ref(false),
    saveError = ref(""),
    open = ref(false),
    editingId = ref("");
  const seriesOpen = ref(false),
    removing = ref<Category | null>(null),
    deleting = ref(false),
    deleteError = ref("");
  const blank = () => ({
    nameKm: "",
    nameEn: "",
    nameZh: "",
    parentId: "",
    defaultRevenueGroup: "",
    productCodeSeriesId: "",
    isActive: true,
    sortOrder: 0,
    imageMediaId: "",
    images: [] as MediaImage[],
  });
  const draft = reactive(blank());
  const categories = computed(() => options.value.categories);
  async function loadEditorOptions() {
    const result = await store.request("/api/admin/categories/options");
    options.value = { ...options.value, ...result };
    store.catalogProductCodeSeries = result.productCodeSeries;
  }
  async function edit(item?: Category) {
    if (store.isReadOnly) return;
    try {
      await loadEditorOptions();
    } catch (cause) {
      error.value =
        cause instanceof Error
          ? cause.message
          : t("productManagement.loadFailed");
      return;
    }
    editingId.value = item?.id || "";
    Object.assign(
      draft,
      blank(),
      item
        ? {
            nameKm: item.nameKm || item.name,
            nameEn: item.nameEn || "",
            nameZh: item.nameZh || "",
            parentId: item.parentId || "",
            defaultRevenueGroup: item.defaultRevenueGroup || "",
            productCodeSeriesId: item.productCodeSeriesId || "",
            isActive: item.isActive !== false && item.isActive !== 0,
            sortOrder: Number(item.sortOrder || 0),
            imageMediaId: item.imageMediaId || "",
            images:
              item.imageMediaId && item.imageUrl
                ? [{ id: item.imageMediaId, url: item.imageUrl }]
                : [],
          }
        : {},
    );
    saveError.value = "";
    open.value = true;
  }
  const parentOptions = computed(() => {
    const excluded = new Set([editingId.value]);
    let changed = true;
    while (changed) {
      changed = false;
      for (const c of categories.value)
        if (c.parentId && excluded.has(c.parentId) && !excluded.has(c.id)) {
          excluded.add(c.id);
          changed = true;
        }
    }
    return [
      { value: "", label: t("productManagement.noParent") },
      ...categories.value
        .filter((c) => !excluded.has(c.id))
        .map((c) => ({ value: c.id, label: c.nameKm || c.name })),
    ];
  });
  const inherited = computed(() =>
    inheritedCategoryDefaults(categories.value, draft.parentId),
  );
  const revenueOptions = computed(() => [
    {
      value: "",
      label: inherited.value.revenueGroup
        ? t("revenueGroups.useCategoryDefault", {
            name:
              options.value.revenueGroups.find(
                (g) => g.id === inherited.value.revenueGroup,
              )?.name || "",
          })
        : t("revenueGroups.noDefault"),
    },
    ...options.value.revenueGroups
      .filter((g) => g.enabled || g.id === draft.defaultRevenueGroup)
      .map((g) => ({ value: g.id, label: g.name })),
  ]);
  const seriesOptions = computed(() => [
    {
      value: "",
      label: inherited.value.productCodeSeriesId
        ? t("productCodes.inheritSeries", {
            name:
              store.catalogProductCodeSeries.find(
                (s) => s.id === inherited.value.productCodeSeriesId,
              )?.name || "",
          })
        : t("productCodes.noSeries"),
    },
    ...store.catalogProductCodeSeries.map((s) => ({
      value: s.id,
      label: s.name,
    })),
  ]);
  async function save() {
    if (saving.value || store.isReadOnly) return;
    saving.value = true;
    saveError.value = "";
    try {
      const payload = {
        ...draft,
        name: draft.nameKm,
        nameEn: draft.nameEn.trim() || draft.nameKm.trim(),
        nameZh: draft.nameZh.trim() || draft.nameKm.trim(),
        imageUrl: draft.images[0]?.url || "",
      };
      if (editingId.value) await store.updateCategory(editingId.value, payload);
      else await store.addCategory(payload);
      open.value = false;
      await load();
    } catch (cause) {
      saveError.value =
        cause instanceof Error
          ? cause.message
          : t("productManagement.loadFailed");
    } finally {
      saving.value = false;
    }
  }
  function canDelete(item: Category) {
    return (
      !store.isReadOnly &&
      !Number((item as CategoryRow).productCount) &&
      !Number((item as CategoryRow).childCount)
    );
  }
  async function remove() {
    if (!removing.value || deleting.value) return;
    deleting.value = true;
    deleteError.value = "";
    try {
      await store.remove("categories", removing.value.id);
      removing.value = null;
      await load();
    } catch (cause) {
      deleteError.value =
        cause instanceof Error
          ? cause.message
          : t("productManagement.loadFailed");
    } finally {
      deleting.value = false;
    }
  }
  function seriesCreated(id: string) {
    draft.productCodeSeriesId = id;
    seriesOpen.value = false;
  }
  useWorkspacePageActions(
    "productCategories",
    { "new-category": () => edit() },
    () => !loading.value,
  );

  return {
    ...listing,
    store,
    t,
    options,
    categories,
    rows,
    loading,
    saving,
    error,
    saveError,
    search,
    open,
    editingId,
    draft,
    parentOptions,
    revenueOptions,
    seriesOptions,
    seriesOpen,
    seriesCreated,
    removing,
    deleting,
    deleteError,
    load,
    edit,
    save,
    canDelete,
    remove,
  };
}
