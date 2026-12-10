import { ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";

export function useProductFormDelete(
  current: () => { id: string; name: string },
  blocked: () => boolean,
  onDeleted: () => void,
) {
  const store = useAdminStore(),
    { t } = useI18n();
  const open = ref(false),
    busy = ref(false),
    error = ref("");
  const target = ref({ id: "", name: "" });
  function show() {
    if (blocked() || store.isReadOnly || !current().id) return;
    target.value = { ...current() };
    error.value = "";
    open.value = true;
  }
  function close() {
    if (!busy.value) open.value = false;
  }
  async function submit() {
    if (
      !open.value ||
      busy.value ||
      blocked() ||
      store.isReadOnly ||
      !target.value.id ||
      current().id !== target.value.id
    )
      return;
    busy.value = true;
    error.value = "";
    try {
      const id = target.value.id;
      const result = (await store.request("/api/admin/products/bulk-actions", {
        method: "POST",
        body: JSON.stringify({ action: "delete", productIds: [id] }),
      })) as { deletedIds: string[]; softDeletedIds: string[] };
      if (![...result.deletedIds, ...result.softDeletedIds].includes(id))
        throw Error(t("productFormActions.deleteFailed"));
      store.products = store.products.filter((product) => product.id !== id);
      store.recentProducts = store.recentProducts.filter(
        (product) => product.id !== id,
      );
      store.priceEntries = store.priceEntries.filter(
        (entry) => entry.productId !== id,
      );
      store.dashboardCounts.products = Math.max(
        0,
        store.dashboardCounts.products - 1,
      );
      store.notify(t("productFormActions.deleted"));
      open.value = false;
      onDeleted();
    } catch (cause) {
      error.value =
        cause instanceof Error
          ? cause.message
          : t("productFormActions.deleteFailed");
    } finally {
      busy.value = false;
    }
  }
  return { open, busy, error, target, show, close, submit };
}
