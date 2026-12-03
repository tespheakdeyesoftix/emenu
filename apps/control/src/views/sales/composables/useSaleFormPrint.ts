import { computed, onScopeDispose, ref, shallowRef, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { useSalePrint } from "./useSalePrint";
import type { SaleDetail } from "../saleDetail";
import type { SaleFormRecord } from "../saleForm";

export function useSaleFormPrint(source: {
  save: () => Promise<boolean>;
  canSave: Readonly<Ref<boolean>>;
  record: Readonly<Ref<SaleFormRecord | null>>;
  requestDetail: (id: string, signal: AbortSignal) => Promise<SaleDetail>;
  printLoading?: Ref<boolean>;
}) {
  const { t } = useI18n();
  const detail = shallowRef<SaleDetail | null>(null);
  const printLoading = source.printLoading ?? ref(false),
    printError = ref("");
  const printer = useSalePrint(detail);
  let request: AbortController | undefined;
  let preparing = false;
  const formPrintOptions = computed(() =>
    printer.printOptions.value.map((option) => ({
      ...option,
      onClick: async () => {
        if (preparing || printLoading.value || !source.canSave.value) return;
        preparing = true;
        printError.value = "";
        try {
          if (!(await source.save()) || !source.record.value) return;
          printLoading.value = true;
          const controller = new AbortController();
          request = controller;
          detail.value = await source.requestDetail(
            source.record.value.id,
            controller.signal,
          );
          if (!controller.signal.aborted) option.onClick();
        } catch (cause) {
          if (!request?.signal.aborted)
            printError.value =
              cause instanceof Error
                ? cause.message
                : t("saleDetail.loadFailed");
        } finally {
          preparing = false;
          printLoading.value = false;
        }
      },
    })),
  );
  onScopeDispose(() => request?.abort());
  return {
    formPrintOptions,
    printLoading,
    printError,
    previewSnapshot: printer.previewSnapshot,
    closePreview: printer.closePreview,
  };
}
