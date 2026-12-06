import { computed, onMounted, onScopeDispose, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { toast } from "frappe-ui";
import { useAdminStore } from "../../../stores/admin";
import type {
  BranchInformationDraft,
  BranchRecord,
  BranchSummary,
} from "../branch";
import type { BranchTaxSettingsRecord } from "../../../../../../shared/branchTaxSettings";
import { branchTaxModes } from "../../../../../../shared/branchTaxSettings";

export function useBranchEditor(
  branchId: string,
  close: () => void,
  saved: (branch: BranchSummary) => void,
  initialTab: "info" | "tax" = "info",
) {
  const { t } = useI18n();
  const store = useAdminStore();
  const record = ref<BranchRecord | null>(null);
  const settings = ref<BranchTaxSettingsRecord | null>(null);
  const information = ref<BranchInformationDraft | null>(null);
  const loading = ref(false),
    saving = ref(false);
  const error = ref(""),
    saveError = ref(""),
    tab = ref(initialTab as string);
  const discardOpen = ref(false);
  let request: AbortController | undefined;
  const tabs = computed(() => [
    { id: "info", label: t("branches.info") },
    { id: "tax", label: t("branches.taxRules") },
    { id: "classification", label: t("branches.businessType") },
    { id: "ordering", label: t("branches.ordering") },
    ...(record.value?.pos_features && store.canAccessPage("posProfiles")
      ? [{ id: "pos-features", label: t("branches.posFeatures") }]
      : []),
    ...(store.canAccessPage("employeeShiftSettings")
      ? [{ id: "shifts", label: t("nav.employeeShiftSettings") }]
      : []),
    ...(record.value?.branch.isActive &&
    store.canAccessPage("employeeSpaCommissionRates")
      ? [{ id: "commissions", label: t("nav.employeeSpaCommissionRates") }]
      : []),
  ]);
  watch(tabs, (items) => {
    if (!items.some(({ id }) => id === tab.value)) tab.value = "info";
  });
  const taxDirty = computed(() =>
    Boolean(
      record.value &&
      settings.value &&
      JSON.stringify(record.value.tax_settings) !==
        JSON.stringify(settings.value),
    ),
  );
  const informationDirty = computed(() =>
    Boolean(
      record.value &&
      information.value &&
      ["name", "phone", "address"].some(
        (key) =>
          information.value![key as keyof BranchInformationDraft] !==
          record.value!.branch[key as keyof BranchInformationDraft],
      ),
    ),
  );
  const dirty = computed(() => taxDirty.value || informationDirty.value);
  const taxModeRequired = computed(
    () =>
      settings.value?.tax_rules.some(
        (rule) => !branchTaxModes.some((mode) => mode === rule.tax_mode),
      ) ?? false,
  );
  watch(
    [information, settings],
    () => {
      saveError.value = "";
    },
    { deep: true },
  );
  function applyRecord(result: BranchRecord) {
    record.value = result;
    settings.value = structuredClone(result.tax_settings);
    information.value = {
      name: result.branch.name,
      phone: result.branch.phone,
      address: result.branch.address,
    };
  }
  async function load() {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result: BranchRecord = await store.request(
        "/api/admin/branches/" + encodeURIComponent(branchId),
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      applyRecord(result);
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("branches.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  async function save() {
    if (!settings.value || !dirty.value || saving.value || store.isReadOnly)
      return;
    if (!information.value?.name.trim()) {
      tab.value = "info";
      saveError.value = t("branches.nameRequired");
      return;
    }
    if (taxDirty.value && taxModeRequired.value) {
      tab.value = "tax";
      saveError.value = t("branches.taxModeRequired");
      return;
    }
    saving.value = true;
    saveError.value = "";
    try {
      const result = await store.request(
        "/api/admin/branches/" + encodeURIComponent(branchId),
        {
          method: "PATCH",
          body: JSON.stringify({
            revision: settings.value.revision,
            ...(taxDirty.value
              ? {
                  tax_rules: settings.value.tax_rules,
                  default_tax_rule_id: settings.value.default_tax_rule_id,
                }
              : {}),
            ...(informationDirty.value
              ? {
                  information: information.value,
                  information_revision: record.value!.information_revision,
                }
              : {}),
          }),
        },
      );
      applyRecord(result);
      saved(result.branch);
      if (result.branch.isDefault) {
        store.business.phone = result.branch.phone;
        store.business.address = result.branch.address;
        if (store.business.contactNumbers.length)
          store.business.contactNumbers[0].number = result.branch.phone;
        else if (result.branch.phone)
          store.business.contactNumbers.push({
            label: "Main",
            number: result.branch.phone,
          });
        if (store.business.locations.length)
          store.business.locations[0].address = result.branch.address;
        else if (result.branch.address)
          store.business.locations.push({
            label: "Main branch",
            address: result.branch.address,
            mapUrl: result.branch.mapUrl || "",
            showInMenu: true,
          });
      }
      toast.success(t("branches.saved"));
    } catch (cause) {
      saveError.value =
        cause instanceof Error ? cause.message : t("branches.saveFailed");
    } finally {
      saving.value = false;
    }
  }
  function requestClose() {
    if (saving.value) return;
    if (dirty.value) discardOpen.value = true;
    else close();
  }
  onMounted(load);
  onScopeDispose(() => request?.abort());
  return {
    taxModeRequired,
    t,
    store,
    record,
    settings,
    information,
    loading,
    saving,
    error,
    saveError,
    tab,
    tabs,
    dirty,
    discardOpen,
    load,
    save,
    requestClose,
  };
}
