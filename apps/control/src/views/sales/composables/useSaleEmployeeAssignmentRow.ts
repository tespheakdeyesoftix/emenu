import { computed, onMounted, onScopeDispose, ref } from "vue";
import type { SaleAssignmentEmployee, SaleFormCommission } from "../saleForm";
import { useSaleFormContext } from "./useSaleForm";

export function useSaleEmployeeAssignmentRow(
  props: Readonly<{ assignment: SaleFormCommission }>,
) {
  const { api, scope, t } = useSaleFormContext();
  const employees = ref<SaleAssignmentEmployee[]>([]);
  const loading = ref(false);
  const error = ref("");
  let request: AbortController | undefined;
  const options = computed(() => {
    const choices = employees.value.map((employee) => ({
      value: employee.id,
      label: employee.name,
      description: employee.code,
    }));
    const selected = props.assignment;
    if (
      selected.employeeId &&
      !choices.some((option) => option.value === selected.employeeId)
    )
      choices.unshift({
        value: selected.employeeId,
        label: selected.employeeName || selected.employeeId,
        description: "",
      });
    return choices;
  });
  async function search(query = "") {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result = await api.assignmentEmployees(
        scope.value,
        query,
        controller.signal,
      );
      if (!controller.signal.aborted) employees.value = result.employees;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error
            ? cause.message
            : t("saleForm.employeeLoadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  function select(value: string | number | null) {
    const id = String(value ?? "");
    props.assignment.employeeId = id;
    props.assignment.employeeName =
      employees.value.find((employee) => employee.id === id)?.name ??
      (id ? props.assignment.employeeName : "");
  }
  onMounted(() => void search());
  onScopeDispose(() => request?.abort());
  return { options, loading, error, search, select };
}
