import { computed, onScopeDispose, ref, watch, type Ref } from "vue";
import type {
  SaleFormContext,
  SaleFormDraft,
  SaleFormOptions,
} from "../saleForm";

export function useSaleFormLayout(source: {
  draft: Ref<SaleFormDraft>;
  options: Ref<SaleFormOptions>;
  context: Ref<SaleFormContext | null>;
}) {
  const detailsOpen = ref(false);
  const media =
    typeof window === "undefined"
      ? undefined
      : window.matchMedia("(max-width: 767px)");
  const mobile = ref(media?.matches ?? false);
  const updateMobile = () => {
    mobile.value = media?.matches ?? false;
  };
  media?.addEventListener("change", updateMobile);
  onScopeDispose(() => media?.removeEventListener("change", updateMobile));
  const detailsSummary = computed(() => {
    const draft = source.draft.value;
    const table = source.context.value?.tables.find(
      (table) => table.id === draft.tableId,
    );
    const profile = source.options.value.profiles.find(
      (profile) => profile.id === draft.profileId,
    );
    return [
      source.context.value?.sale_types.find(
        (type) => type.code === draft.saleType,
      )?.name,
      table?.label || table?.code,
      profile?.name,
    ]
      .filter(Boolean)
      .join(" · ");
  });
  watch(
    () => source.draft.value.branchId,
    () => {
      detailsOpen.value = false;
    },
  );
  // Required delivery information should never be hidden when it needs attention.
  watch(
    () =>
      source.draft.value.saleType === "delivery" &&
      !source.draft.value.deliveryCompany,
    (missing) => {
      if (missing) detailsOpen.value = true;
    },
    { immediate: true },
  );
  return { detailsOpen, detailsSummary, mobile };
}
