import type { Ref } from "vue";
import type { DateRangeValue } from "frappe-ui";
import type { SalesFilterKey, SalesFilterValues } from "../salesFilters";

export function useSalesFilterFields(model: Ref<SalesFilterValues>) {
  function textValue(field: SalesFilterKey) {
    return field === "dateRange" ? "" : model.value[field];
  }
  function updateDateRange(value: DateRangeValue) {
    model.value = { ...model.value, dateRange: value };
  }
  function updateText(
    field: Exclude<SalesFilterKey, "dateRange">,
    value: string,
  ) {
    model.value = {
      ...model.value,
      [field]: value,
      ...(field === "branchId" && value !== model.value.branchId
        ? { profileId: "" }
        : {}),
    };
  }
  return { textValue, updateDateRange, updateText };
}
