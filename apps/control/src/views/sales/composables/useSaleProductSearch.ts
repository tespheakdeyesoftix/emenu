import { computed, onScopeDispose, ref, watch } from "vue";
import { useSaleFormContext } from "./useSaleForm";
import type { SaleFormLine, SaleProduct } from "../saleForm";
import { SALE_FORM_DEBOUNCE_MS } from "../saleFormTiming";

export function useSaleProductSearch(props: Readonly<{ line: SaleFormLine }>) {
  const form = useSaleFormContext();
  const query = ref("");
  const products = ref<SaleProduct[]>([]);
  const selectedProduct = ref<SaleProduct | null>(null);
  const knownProducts = new Map<string, SaleProduct>();
  const loading = ref(false);
  const error = ref("");
  let request: AbortController | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  const choices = computed(() => {
    const rows = [...products.value];
    if (
      selectedProduct.value &&
      !rows.some((product) => product.id === selectedProduct.value!.id)
    )
      rows.unshift(selectedProduct.value);
    const options = rows.map((product) => ({
      value: product.id,
      label: product.name,
      description: [
        product.code,
        product.name_en,
        form.money(product.price_minor),
      ]
        .filter(Boolean)
        .join(" · "),
    }));
    if (
      props.line.productId &&
      !options.some((option) => option.value === props.line.productId)
    )
      options.unshift({
        value: props.line.productId,
        label: props.line.productName,
        description: props.line.productCode || "",
      });
    return options;
  });
  async function search(productId?: string) {
    request?.abort();
    if (!form.draft.value.branchId) return;
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result = await form.api.products(
        form.scope.value,
        productId ? "" : query.value.slice(0, 120),
        controller.signal,
        productId,
      );
      if (controller.signal.aborted) return;
      result.products.forEach((product) =>
        knownProducts.set(product.id, product),
      );
      if (productId)
        selectedProduct.value =
          result.products.find((product) => product.id === productId) ?? null;
      else products.value = result.products;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : form.t("saleForm.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  function select(value: string | number | null | undefined) {
    request?.abort();
    clearTimeout(timer);
    loading.value = false;
    error.value = "";
    if (value === props.line.productId) return;
    const product =
      knownProducts.get(String(value)) ??
      (selectedProduct.value?.id === value ? selectedProduct.value : null);
    selectedProduct.value = product;
    form.selectProduct(props.line, product);
  }
  watch(selectedProduct, (product) => {
    if (product?.id === props.line.productId) props.line.product = product;
  });
  watch(query, () => {
    request?.abort();
    clearTimeout(timer);
    error.value = "";
    loading.value = false;
    if (selectedProduct.value?.name === query.value.trim()) return;
    timer = setTimeout(() => void search(), SALE_FORM_DEBOUNCE_MS);
  });
  watch(
    () => [
      form.draft.value.branchId,
      form.draft.value.profileId,
      props.line.key,
    ],
    () => {
      selectedProduct.value = null;
      knownProducts.clear();
      products.value = [];
      request?.abort();
      clearTimeout(timer);
      timer = setTimeout(
        () => void search(props.line.productId || undefined),
        SALE_FORM_DEBOUNCE_MS,
      );
    },
    { immediate: true },
  );
  onScopeDispose(() => {
    request?.abort();
    clearTimeout(timer);
  });
  return { query, choices, loading, error, select, search, selectedProduct };
}
