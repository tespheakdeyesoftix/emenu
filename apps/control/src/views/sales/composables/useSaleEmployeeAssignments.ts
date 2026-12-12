import { computed } from "vue";
import type { SaleFormLine } from "../saleForm";
import { validSaleAssignments } from "../saleEmployeeAssignments";
import { useSaleFormContext } from "./useSaleForm";

export function useSaleEmployeeAssignments(
  props: Readonly<{ line: SaleFormLine }>,
) {
  const { currency } = useSaleFormContext();
  const valid = computed(() =>
    validSaleAssignments(props.line, currency.value),
  );
  const canAdd = computed(() => (props.line.commissions?.length ?? 0) < 100);
  function add() {
    if (!canAdd.value) return;
    props.line.commissions ??= [];
    props.line.commissions.push({
      employeeId: "",
      employeeName: "",
      rateType: "standard_rate",
      amount: 0,
      durationMin: props.line.serviceDurationMin ?? null,
    });
  }
  function remove(index: number) {
    props.line.commissions?.splice(index, 1);
  }
  return { valid, canAdd, add, remove };
}
