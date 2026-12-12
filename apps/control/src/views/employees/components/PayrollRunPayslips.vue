<template>
  <div
    v-if="canSelectPayments"
    class="border-b border-outline-gray-1 px-4 py-3 lg:hidden"
  >
    <Checkbox
      :model-value="allPaymentsSelected"
      :indeterminate="somePaymentsSelected && !allPaymentsSelected"
      :disabled="busy || !payableVisibleIds.length"
      :label="t('payroll.selectVisiblePayments')"
      @update:model-value="togglePayments(payableVisibleIds, Boolean($event))"
    />
  </div>
  <div class="overflow-x-auto">
    <table class="block w-full text-sm lg:table lg:min-w-[64rem]">
      <thead
        class="hidden border-b border-outline-gray-1 bg-surface-gray-1 lg:table-header-group"
      >
        <tr>
          <th scope="col" class="px-4 py-3 text-start font-medium">
            <div class="flex items-center gap-3">
              <Checkbox
                v-if="canSelectPayments"
                :model-value="allPaymentsSelected"
                :indeterminate="somePaymentsSelected && !allPaymentsSelected"
                :disabled="busy || !payableVisibleIds.length"
                :aria-label="t('payroll.selectVisiblePayments')"
                @update:model-value="
                  togglePayments(payableVisibleIds, Boolean($event))
                "
              />
              {{ t("employee.name") }}
            </div>
          </th>
          <th scope="col" class="px-2 py-3 text-start font-medium">
            {{ t("payroll.attendance") }}
          </th>
          <th
            v-for="component in components"
            :key="component.code"
            scope="col"
            class="px-2 py-3 text-end font-medium"
            :class="{ 'text-red-700': component.direction === 'deduction' }"
          >
            {{ componentLabel(component) }}
          </th>
          <th scope="col" class="px-2 py-3 text-end font-medium">
            {{ t("payroll.net") }}
          </th>
          <th scope="col" class="text-start font-medium">
            <span class="sr-only">{{ t("attendance.details") }}</span>
          </th>
        </tr>
      </thead>
      <tbody class="block divide-y divide-outline-gray-1 lg:table-row-group">
        <template v-for="payslip in payslips" :key="payslip.id">
          <tr
            class="grid grid-cols-2 items-center gap-x-3 gap-y-2 px-4 py-3 lg:table-row"
          >
            <th
              scope="row"
              class="col-span-2 min-w-0 text-start font-normal lg:min-w-44 lg:px-4 lg:py-3"
            >
              <div class="flex items-start gap-3">
                <Checkbox
                  v-if="canSelectPayments"
                  class="mt-2.5 shrink-0"
                  :model-value="selectedPayments.has(payslip.id)"
                  :disabled="
                    busy || payslip.netMinor <= 0
                  "
                  :aria-label="
                    t('payroll.selectPaymentFor', {
                      name: payslip.employeeName,
                    })
                  "
                  @update:model-value="
                    togglePayments([payslip.id], Boolean($event))
                  "
                />
                <div class="min-w-0">
                  <Button
                    variant="ghost"
                    class="!h-auto max-w-full !px-1 py-1 text-start"
                    :aria-label="
                      t('payroll.viewEmployee', { name: payslip.employeeName })
                    "
                    @click="emit('employee', payslip)"
                  >
                    <span
                      class="flex min-w-0 items-center gap-2 whitespace-normal"
                    >
                      <EmployeeAvatar :employee="avatars[payslip.id]" />
                      <span class="min-w-0">
                        <span class="block break-words font-medium">{{
                          payslip.employeeName
                        }}</span>
                        <span
                          class="mt-0.5 block break-words text-xs text-ink-gray-6"
                        >
                          {{ payslip.employeeCode }} · {{ payslip.branchName }}
                        </span>
                      </span>
                    </span>
                  </Button>
                  <div class="mt-1 flex flex-wrap gap-1">
                    <Badge
                      v-if="payslip.refundReviews"
                      theme="amber"
                      :label="t('payroll.refundPending')"
                    />
                    <Badge
                      v-if="payslip.paidOn"
                      theme="green"
                      :label="t('payroll.paid')"
                    />
                    <Badge
                      v-else-if="finalized && payslip.netMinor"
                      theme="gray"
                      :label="t('payroll.unpaid')"
                    />
                  </div>
                </div>
              </div>
            </th>
            <td class="col-span-2 min-w-0 lg:px-2 lg:py-3">
              <Button
                variant="ghost"
                size="sm"
                class="!h-auto !px-1 py-1 text-start"
                :aria-label="
                  t('payroll.viewAttendance', { name: payslip.employeeName })
                "
                :disabled="busy"
                @click="emit('attendance', payslip)"
              >
                <span
                  v-if="attendance"
                  class="flex flex-wrap gap-1.5 tabular-nums"
                >
                  <Badge
                    theme="green"
                    :label="`${t('attendance.present')} ${attendance[payslip.id]?.present ?? 0}`"
                  />
                  <Badge
                    theme="red"
                    :label="`${t('attendance.absent')} ${attendance[payslip.id]?.absent ?? 0}`"
                  />
                </span>
                <span v-else class="text-sm text-blue-700 underline">{{
                  t("payroll.attendance")
                }}</span>
              </Button>
            </td>
            <td
              v-for="component in components"
              :key="component.code"
              class="min-w-0 lg:px-2 lg:py-3 lg:text-end"
              :class="{ 'text-red-700': component.direction === 'deduction' }"
            >
              <span class="block text-xs lg:hidden">{{
                componentLabel(component)
              }}</span>
              <span
                v-if="
                  component.code === 'BASIC_SALARY' &&
                  !payslip.needsBase &&
                  payslip.componentAmounts.BASIC_SALARY === undefined
                "
                class="block py-1 text-ink-gray-6"
                >—</span
              >
              <TextInput
                v-else-if="editable"
                :model-value="grid.amountValue(payslip, component.code)"
                type="text"
                inputmode="decimal"
                variant="outline"
                size="sm"
                class="w-full tabular-nums lg:ms-auto lg:w-24 [&_input]:text-end"
                :aria-label="
                  isPayrollGridAmountReadOnly(component.code)
                    ? `${componentLabel(component)} · ${payslip.employeeName}`
                    : editLabel(payslip, component)
                "
                :readonly="isPayrollGridAmountReadOnly(component.code)"
                :aria-invalid="grid.invalidAmount(payslip, component.code)"
                :class="{
                  '[&_input]:!bg-surface-gray-2': isPayrollGridAmountReadOnly(
                    component.code,
                  ),
                  '[&_input]:!border-red-500': grid.invalidAmount(
                    payslip,
                    component.code,
                  ),
                  '[&_input]:!text-red-700':
                    component.direction === 'deduction',
                }"
                :placeholder="
                  payslip.missingBase && component.code === 'BASIC_SALARY'
                    ? '—'
                    : undefined
                "
                :disabled="busy"
                @update:model-value="
                  grid.setAmount(payslip, component.code, String($event ?? ''))
                "
                @keydown.esc.prevent="grid.resetAmount(payslip, component.code)"
              />
              <span v-else class="block py-1 tabular-nums">{{
                componentAmount(payslip, component.code)
              }}</span>
              <Button
                v-if="isPayrollCommission(component.code)"
                variant="ghost"
                size="sm"
                class="mt-0.5 !px-1 !text-xs !text-blue-700 underline underline-offset-2"
                :label="t('payroll.viewDetails')"
                :aria-label="
                  t('payroll.viewCommissionForEmployee', {
                    component: componentLabel(component),
                    name: payslip.employeeName,
                  })
                "
                :disabled="busy"
                @click="emit('commission', payslip.id, component.code)"
              />
            </td>
            <td
              class="min-w-0 font-semibold tabular-nums lg:px-2 lg:py-3 lg:text-end"
            >
              <span
                class="block text-xs font-normal text-ink-gray-6 lg:hidden"
                >{{ t("payroll.net") }}</span
              >
              {{ formatPosAmount(payslip.netMinor, payslip.currency) }}
            </td>
            <td class="text-end lg:px-4 lg:py-3">
              <Button
                variant="ghost"
                icon-right="lucide-chevron-right"
                :label="t('attendance.details')"
                :aria-label="
                  t('payroll.viewPayslip', { name: payslip.employeeName })
                "
                :disabled="busy || editing"
                @click="emit('open', payslip.id)"
              />
            </td>
          </tr>
        </template>
      </tbody>
      <tfoot
        v-if="totals.length"
        class="block border-t border-outline-gray-2 bg-surface-gray-1 lg:table-footer-group"
      >
        <tr class="grid grid-cols-2 gap-3 px-4 py-3 lg:table-row">
          <th
            scope="row"
            class="col-span-2 text-start font-semibold lg:px-4 lg:py-3"
          >
            {{ t("payroll.totalRow") }}
          </th>
          <td class="col-span-2 lg:px-2 lg:py-3">
            <span
              v-if="attendanceTotal"
              class="flex flex-wrap gap-1.5 tabular-nums"
            >
              <Badge
                theme="green"
                :label="`${t('attendance.present')} ${attendanceTotal.present}`"
              />
              <Badge
                theme="red"
                :label="`${t('attendance.absent')} ${attendanceTotal.absent}`"
              />
            </span>
          </td>
          <td
            v-for="component in components"
            :key="component.code"
            class="lg:p-2 lg:text-end"
            :class="{ 'text-red-700': component.direction === 'deduction' }"
          >
            <span class="block text-xs lg:hidden">{{
              componentLabel(component)
            }}</span>
            <div
              v-for="total in totals"
              :key="total.currency"
              class="font-semibold tabular-nums"
            >
              {{
                formatPosAmount(
                  total.componentAmounts.get(component.code) ?? 0,
                  total.currency,
                )
              }}
            </div>
          </td>
          <td class="lg:p-2 lg:text-end">
            <span class="block text-xs lg:hidden">{{ t("payroll.net") }}</span>
            <div
              v-for="total in totals"
              :key="total.currency"
              class="font-semibold tabular-nums"
            >
              {{ formatPosAmount(total.netMinor, total.currency) }}
            </div>
          </td>
          <td class="hidden lg:table-cell"></td>
        </tr>
      </tfoot>
    </table>
  </div>
</template>

<script setup lang="ts">
import { Badge, Button, Checkbox, TextInput } from "frappe-ui";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import {
  isPayrollCommission,
  isPayrollGridAmountReadOnly,
  type PayrollComponent,
  type PayrollPayslip,
} from "../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../utils/currency";
import type { PayrollAttendanceCounts } from "../../../../../../shared/employeeAttendance";
import {
  payrollTotalsByCurrency,
  usePayrollComponentLabel,
} from "../composables/useEmployeePayroll";
import type { usePayrollGridEdits } from "../composables/usePayrollGridEdits";
import EmployeeAvatar from "./EmployeeAvatar.vue";

const props = defineProps<{
  components: PayrollComponent[];
  payslips: PayrollPayslip[];
  attendance?: PayrollAttendanceCounts;
  editable: boolean;
  finalized: boolean;
  canSelectPayments: boolean;
  selectedPaymentIds: string[];
  busy: boolean;
  editing: boolean;
  grid: Pick<
    ReturnType<typeof usePayrollGridEdits>,
    "amountValue" | "setAmount" | "invalidAmount" | "resetAmount"
  >;
}>();
const emit = defineEmits<{
  open: [payslipId: string];
  commission: [payslipId: string, code: string];
  employee: [payslip: PayrollPayslip];
  attendance: [payslip: PayrollPayslip];
  "update:selectedPaymentIds": [ids: string[]];
}>();
const { t } = useI18n();
const selectedPayments = computed(() => new Set(props.selectedPaymentIds));
const payableVisibleIds = computed(() =>
  props.payslips
    .filter(({ netMinor }) => netMinor > 0)
    .map(({ id }) => id),
);
const allPaymentsSelected = computed(
  () =>
    payableVisibleIds.value.length > 0 &&
    payableVisibleIds.value.every((id) => selectedPayments.value.has(id)),
);
const somePaymentsSelected = computed(() =>
  payableVisibleIds.value.some((id) => selectedPayments.value.has(id)),
);
const componentLabel = usePayrollComponentLabel();
const totals = computed(() => payrollTotalsByCurrency(props.payslips));
const attendanceTotal = computed(() => {
  if (!props.attendance) return;
  const total = { present: 0, absent: 0 };
  for (const payslip of props.payslips) {
    const counts = props.attendance[payslip.id];
    total.present += counts?.present ?? 0;
    total.absent += counts?.absent ?? 0;
  }
  return total;
});
const avatars = computed(() =>
  Object.fromEntries(
    props.payslips.map(({ id, employeeId, employeeName, hasPhoto }) => [
      id,
      { id: employeeId, employeeName, hasPhoto },
    ]),
  ),
);

function togglePayments(ids: string[], checked: boolean) {
  const selected = new Set(props.selectedPaymentIds);
  for (const id of ids) {
    if (checked) selected.add(id);
    else selected.delete(id);
  }
  emit("update:selectedPaymentIds", [...selected]);
}

function componentAmount(payslip: PayrollPayslip, code: string) {
  return code === "BASIC_SALARY" && payslip.missingBase
    ? "—"
    : formatPosAmount(payslip.componentAmounts[code] ?? 0, payslip.currency);
}

function editLabel(payslip: PayrollPayslip, component: PayrollComponent) {
  return t("payroll.editComponent", {
    component: componentLabel(component),
    name: payslip.employeeName,
  });
}
</script>
