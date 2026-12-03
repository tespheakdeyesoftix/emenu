import { computed, type Ref } from "vue";
import { formatBusinessDate } from "../../../utils/salesTable";
import type {
  SaleFormContext,
  SaleFormDraft,
  SaleFormOptions,
} from "../saleForm";

export function useSaleFormChoices(
  draft: Ref<SaleFormDraft>,
  options: Ref<SaleFormOptions>,
  context: Ref<SaleFormContext | null>,
  t: (key: string) => string,
) {
  const optional = (rows: { value: string; label: string }[]) => [
    { value: "", label: t("saleForm.notAssigned") },
    ...rows,
  ];
  const branchChoices = computed(() =>
    options.value.branches.map((branch) => ({
      value: branch.id,
      label: branch.name,
    })),
  );
  const profileChoices = computed(() =>
    optional(
      options.value.profiles
        .filter((profile) => profile.branch_id === draft.value.branchId)
        .map((profile) => ({ value: profile.id, label: profile.name })),
    ),
  );
  const customerChoices = computed(() =>
    options.value.customers.map((customer) => ({
      value: customer.id,
      label: customer.name,
      description: customer.phone_number || undefined,
    })),
  );
  const tableChoices = computed(() => [
    { value: "", label: t("saleForm.noTable") },
    ...(context.value?.tables ?? []).map((table) => ({
      value: table.id,
      label: [table.group_name, table.label || table.code]
        .filter(Boolean)
        .join(" · "),
    })),
  ]);
  const saleTypeChoices = computed(() =>
    (context.value?.sale_types ?? []).map((type) => ({
      value: type.code,
      label: type.name,
    })),
  );
  const companyChoices = computed(() =>
    optional(
      (context.value?.delivery_companies ?? []).map((company) => ({
        value: company.id,
        label: company.name,
      })),
    ),
  );
  const workingDayChoices = computed(() =>
    optional(
      (context.value?.working_days ?? []).map((day) => ({
        value: day.id,
        label: [day.document_number, formatBusinessDate(day.business_date)]
          .filter(Boolean)
          .join(" · "),
      })),
    ),
  );
  const shiftChoices = computed(() =>
    optional(
      (context.value?.cashier_shifts ?? [])
        .filter(
          (shift) =>
            (!draft.value.profileId ||
              shift.profile_id === draft.value.profileId) &&
            (!draft.value.workingDayId ||
              shift.working_day_id === draft.value.workingDayId),
        )
        .map((shift) => ({
          value: shift.id,
          label:
            [shift.document_number, shift.profile_name]
              .filter(Boolean)
              .join(" · ") || shift.id,
        })),
    ),
  );
  const activeBranch = computed(() =>
    options.value.branches.find((branch) => branch.id === draft.value.branchId),
  );
  function periodChoices(
    rows: { value: string; label: string }[],
    selectedId: string,
  ) {
    return selectedId && !rows.some((row) => row.value === selectedId)
      ? [...rows, { value: selectedId, label: t("saleForm.savedPeriod") }]
      : rows;
  }
  const activeProfile = computed(() =>
    options.value.profiles.find(
      (profile) => profile.id === draft.value.profileId,
    ),
  );
  return {
    branchChoices,
    profileChoices,
    customerChoices,
    tableChoices,
    saleTypeChoices,
    companyChoices,
    workingDayChoices: computed(() =>
      periodChoices(workingDayChoices.value, draft.value.workingDayId),
    ),
    shiftChoices: computed(() =>
      periodChoices(shiftChoices.value, draft.value.shiftId),
    ),
    activeBranch,
    activeProfile,
  };
}
