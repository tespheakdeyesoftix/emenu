import { computed, onMounted, onBeforeUnmount, ref } from "vue";
import {
  productFilterOrder,
  productFilterPriority,
  productFilterWidths,
  type ProductFilterKey,
} from "../productFilters";
import type { emptyProductFilters } from "../types";

export function useProductFilterLayout(
  filters: ReturnType<typeof emptyProductFilters>,
) {
  const filterRow = ref<HTMLElement | null>(null),
    filterActions = ref<HTMLElement | null>(null),
    rowWidth = ref(0),
    actionsWidth = ref(0);
  let observer: ResizeObserver | undefined;
  const media = window.matchMedia("(max-width: 767px)"),
    mobileAdvancedFilters = ref(media.matches);
  const changeLayout = (event: MediaQueryListEvent) =>
    (mobileAdvancedFilters.value = event.matches);
  function measure() {
    rowWidth.value = filterRow.value?.clientWidth ?? 0;
    actionsWidth.value =
      filterActions.value?.getBoundingClientRect().width ?? 0;
  }
  const inlineFilterKeys = computed(() => {
    let remaining = rowWidth.value - actionsWidth.value - 176 - 10;
    const visible = new Set<ProductFilterKey>();
    for (const key of productFilterPriority) {
      const width = productFilterWidths[key] + 10;
      if (width > remaining) break;
      visible.add(key);
      remaining -= width;
    }
    return productFilterOrder.filter((key) => visible.has(key));
  });
  const overflowKeys = computed(() =>
    productFilterOrder.filter((key) => !inlineFilterKeys.value.includes(key)),
  );
  const advancedFilterKeys = computed(() =>
    overflowKeys.value.length ? overflowKeys.value : productFilterOrder,
  );
  const activeOverflowCount = computed(
    () =>
      overflowKeys.value.filter((key) =>
        key === "tags"
          ? filters.tagIds.length > 0
          : key === "sort"
            ? filters.sort !== "name" || filters.direction !== "asc"
            : Boolean(filters[key]),
      ).length,
  );
  function restoreFilterFocus() {
    document.getElementById("products-advanced-filters-button")?.focus();
  }
  onMounted(() => {
    measure();
    observer = new ResizeObserver(measure);
    if (filterRow.value) observer.observe(filterRow.value);
    if (filterActions.value) observer.observe(filterActions.value);
    media.addEventListener("change", changeLayout);
  });
  onBeforeUnmount(() => {
    observer?.disconnect();
    media.removeEventListener("change", changeLayout);
  });
  return {
    filterRow,
    filterActions,
    inlineFilterKeys,
    advancedFilterKeys,
    activeOverflowCount,
    mobileAdvancedFilters,
    restoreFilterFocus,
  };
}
