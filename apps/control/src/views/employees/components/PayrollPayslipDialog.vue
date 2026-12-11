<template>
  <ModalPanel
    :open="true"
    :title="detail?.payslip.employeeName ?? t('payroll.payslip')"
    size="large"
    mobile-fullscreen
    :close-on-backdrop="
      !saving &&
      !reasonsDirty &&
      mode !== 'manual' &&
      mode !== 'advance' &&
      !commissionCode
    "
    @close="requestClose"
  >
    <Alert
      v-if="error && !mode && !commissionCode"
      theme="red"
      :title="error"
      class="mb-3"
      role="alert"
    />
    <LoadingText v-if="loading" :text="t('common.loading')" />
    <div v-if="detail" class="space-y-4">
      <div class="flex flex-wrap items-end justify-between gap-2">
        <p class="m-0 text-sm text-ink-gray-6">
          {{ payrollPeriod(detail.run) }} · {{ detail.payslip.branchName }}
        </p>
        <Select
          v-if="editable && branchOptions.length > 1"
          :model-value="detail.payslip.branchId"
          :options="branchOptions"
          :label="t('payroll.branch')"
          :disabled="detailActionsDisabled"
          class="min-w-52"
          @update:model-value="changeBranch"
        />
      </div>
      <dl class="m-0 grid grid-cols-2 gap-2 sm:grid-cols-3">
        <div
          v-for="total in totals"
          :key="total.key"
          class="rounded-xl p-3"
          :class="
            total.key === 'netMinor'
              ? 'bg-teal-50 text-teal-900'
              : total.key === 'deductionMinor'
                ? 'bg-red-50 text-red-700'
                : 'bg-surface-gray-1'
          "
        >
          <dt class="text-xs font-medium">{{ t(total.label) }}</dt>
          <dd
            class="mb-0 ml-0 mt-1 break-words text-lg font-semibold tabular-nums"
          >
            {{
              formatPosAmount(
                detail.payslip[total.key],
                detail.payslip.currency,
              )
            }}
          </dd>
        </div>
      </dl>

      <div
        v-if="detail.payment"
        class="rounded-lg bg-emerald-50 p-3 text-sm text-emerald-900"
      >
        {{ t("payroll.paid") }} · {{ attendanceDate(detail.payment.paidOn) }} ·
        {{ t(`payroll.methods.${detail.payment.method}`) }}
        <span v-if="detail.payment.reference" class="break-all">
          · {{ detail.payment.reference }}</span
        >
      </div>
      <div
        v-else-if="detail.run.finalizedAt && !detail.payslip.netMinor"
        class="rounded-lg bg-surface-gray-1 p-3 text-sm"
      >
        {{ t("payroll.noPaymentDue") }}
      </div>

      <section
        v-if="detail.refunds.length"
        class="rounded-xl border border-amber-200 p-3 sm:p-4"
      >
        <h3 class="m-0 text-base font-semibold">
          {{ t("payroll.refundPending") }}
        </h3>
        <ul class="m-0 mt-2 list-none divide-y divide-outline-gray-1 p-0">
          <li
            v-for="refund in detail.refunds"
            :key="refund.id"
            class="flex flex-wrap items-center justify-between gap-2 py-2"
          >
            <div class="min-w-0 grow">
              <p class="m-0 text-sm font-medium">
                {{
                  formatPosAmount(refund.amountMinor, detail.payslip.currency)
                }}
                · {{ refund.earningBranchName }}
              </p>
              <p class="m-0 break-all text-xs text-ink-gray-6">
                {{
                  t("payroll.saleReference", {
                    id: saleUuidSuffix(refund.saleId),
                  })
                }}
              </p>
            </div>
            <Button
              v-if="editable"
              variant="outline"
              :label="t('payroll.review')"
              :disabled="detailActionsDisabled"
              @click="startRefund(refund.id)"
            />
          </li>
        </ul>
      </section>

      <PayrollCommissionDialog
        v-if="commissionCode"
        :code="commissionCode"
        :detail="detail"
        :saving="saving"
        :error="error"
        @close="closeCommission"
      />

      <section class="rounded-xl border border-outline-gray-1 p-3 sm:p-4">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h3 class="m-0 text-base font-semibold">
            {{ t("payroll.components") }}
          </h3>
          <div v-if="editable" class="flex flex-wrap gap-2">
            <Button
              v-if="detail.payslip.needsBase"
              variant="outline"
              icon-left="lucide-refresh-cw"
              :label="t('payroll.recalculateBasicSalary')"
              :title="t('payroll.recalculatePayslipSalaryHelp')"
              :disabled="detailActionsDisabled"
              @click="save({ action: 'recalculate-basic-salary' })"
            />
            <Button
              v-if="componentOptions.length"
              variant="outline"
              icon-left="lucide-plus"
              :label="t('payroll.addLine')"
              :disabled="detailActionsDisabled"
              @click="startManual"
            />
            <Button
              v-if="detail.outstandingAdvances.length"
              variant="outline"
              icon-left="lucide-wallet"
              :label="t('advance.repaySalaryAdvance')"
              :disabled="detailActionsDisabled"
              @click="mode = 'advance'"
            />
          </div>
        </div>
        <p
          v-if="!detail.lines.length"
          class="mb-0 mt-3 text-sm text-ink-gray-6"
        >
          {{ t("payroll.noLines") }}
        </p>
        <ul
          v-else
          class="m-0 mt-2 list-none divide-y divide-outline-gray-1 p-0"
        >
          <template v-for="line in detail.lines" :key="line.id">
            <li
              v-if="line.source === 'commission_total'"
              class="flex flex-wrap items-center gap-x-3 gap-y-1 py-2"
            >
              <p class="m-0 min-w-0 flex-1 font-medium">
                {{ lineLabel(line) }}
              </p>
              <p class="m-0 shrink-0 text-sm font-semibold tabular-nums">
                {{ formatCommissionTotal(line, detail.payslip.currency) }}
              </p>
              <Button
                v-if="
                  commissionCodesWithSales.has(line.code) ||
                  detail.changedCommissionCodes.includes(line.code)
                "
                variant="ghost"
                size="sm"
                icon-right="lucide-chevron-right"
                :aria-label="
                  t('payroll.viewCommissionSales', { name: lineLabel(line) })
                "
                :disabled="saving || Boolean(mode)"
                @click="commissionCode = line.code"
                >{{ t("payroll.viewSales") }}</Button
              >
            </li>
            <PayrollPayslipLine
              v-else
              :line="line"
              :label="lineLabel(line)"
              :currency="detail.payslip.currency"
              :reason="reasonDrafts.get(line.id) ?? line.reason ?? ''"
              :editable="editable && line.code !== salaryAdvanceComponentCode"
              :reason-disabled="saving || Boolean(mode)"
              :remove-disabled="detailActionsDisabled"
              @reason="setLineReason(line, $event)"
              @remove="save({ action: 'remove', lineId: line.id })"
            />
          </template>
        </ul>
      </section>

      <form
        v-if="mode && mode !== 'manual' && mode !== 'advance'"
        id="payslip-edit"
        class="space-y-3 rounded-xl border border-teal-200 bg-teal-50/40 p-4"
        @submit.prevent="submit"
      >
        <h3 class="m-0 text-base font-semibold">
          {{ t(`payroll.form.${mode}`) }}
        </h3>
        <Alert v-if="error" theme="red" :title="error" role="alert" />
        <Select
          v-if="mode === 'refund'"
          v-model="refundDecision"
          :options="refundOptions"
          :label="t('payroll.decision')"
          :disabled="saving"
        />
        <TextInput
          v-if="mode !== 'payment'"
          v-model="reason"
          :label="t('payroll.reason')"
          maxlength="500"
          required
          :disabled="saving"
        />
        <template v-else>
          <p class="m-0 text-sm text-ink-gray-7">
            {{ t("payroll.paymentHelp") }}
          </p>
          <div class="grid gap-2 sm:grid-cols-2">
            <DateFilter
              v-model="paidOn"
              :label="t('payroll.paymentDate')"
              :disabled="saving"
            />
            <Select
              v-model="method"
              :options="methodOptions"
              :label="t('payroll.paymentMethod')"
              :disabled="saving"
            />
          </div>
          <TextInput
            v-model="reference"
            :label="t('payroll.paymentReference')"
            maxlength="200"
            :disabled="saving"
          />
        </template>
        <div class="flex justify-end gap-2">
          <Button
            type="button"
            :label="t('common.cancel')"
            :disabled="saving"
            @click="mode = ''"
          />
          <Button
            type="submit"
            variant="solid"
            :label="
              t(mode === 'payment' ? 'payroll.recordPayment' : 'common.save')
            "
            :disabled="!canSave"
            :loading="saving"
          />
        </div>
      </form>

      <PayrollAdvanceRepaymentDialog
        v-if="mode === 'advance'"
        :detail="detail"
        :saving="saving"
        :error="error"
        :save="save"
        @close="mode = ''"
      />

      <ModalPanel
        :open="mode === 'manual'"
        :title="t('payroll.form.manual')"
        :close-on-backdrop="!saving"
        @close="closeManual"
      >
        <form
          id="payslip-add-component"
          class="space-y-3"
          @submit.prevent="submit"
        >
          <Alert v-if="error" theme="red" :title="error" role="alert" />
          <Select
            v-model="code"
            :options="componentOptions"
            :label="t('payroll.component')"
            :disabled="saving"
          />
          <TextInput
            v-model="amount"
            :label="t('payroll.amount', { currency: detail.payslip.currency })"
            type="number"
            :min="detail.payslip.currency === 'USD' ? '0.01' : '1'"
            :step="detail.payslip.currency === 'USD' ? '0.01' : '1'"
            inputmode="decimal"
            required
            :disabled="saving"
          />
          <TextInput
            v-model="reason"
            :label="t('payroll.reason')"
            maxlength="500"
            required
            :disabled="saving"
          />
        </form>
        <template #footer>
          <Button
            :label="t('common.cancel')"
            :disabled="saving"
            @click="closeManual"
          />
          <Button
            type="submit"
            form="payslip-add-component"
            variant="solid"
            :label="t('common.save')"
            :disabled="!canSave"
            :loading="saving"
          />
        </template>
      </ModalPanel>
    </div>

    <template #footer>
      <Button
        :label="t('common.close')"
        :disabled="saving"
        @click="requestClose"
      />
      <template v-if="reasonsDirty">
        <Button
          :label="t('common.cancel')"
          :disabled="saving"
          @click="reasonDrafts.clear()"
        />
        <Button
          variant="solid"
          :label="t('payroll.saveReasons')"
          :loading="saving"
          @click="saveReasons()"
        />
      </template>
      <Button
        v-if="canPay && !mode"
        variant="solid"
        icon-left="lucide-check"
        :label="t('payroll.recordPayment')"
        :disabled="saving"
        @click="startPayment"
      />
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText, Select, TextInput } from "frappe-ui";
import { computed, nextTick, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  bookingMoneyFactor,
  hasPrecision,
} from "../../../../../../shared/bookingQuote";
import {
  isManualPayrollComponent,
  type PayrollComponent,
  type PayrollCurrency,
  type PayrollDraftAction,
  type PayrollLine,
  type PayrollPayslipDetail,
} from "../../../../../../shared/employeePayroll";
import DateFilter from "../../../components/DateFilter.vue";
import { salaryAdvanceComponentCode } from "../../../../../../shared/employeeSalaryAdvance";
import ModalPanel from "../../../components/ModalPanel.vue";
import { formatPosAmount } from "../../../utils/currency";
import { saleUuidSuffix } from "../../../utils/saleReference";
import { attendanceDate } from "../composables/useAttendance";
import {
  payrollPeriod,
  usePayrollComponentLabel,
} from "../composables/useEmployeePayroll";
import PayrollCommissionDialog from "./PayrollCommissionDialog.vue";
import PayrollAdvanceRepaymentDialog from "./PayrollAdvanceRepaymentDialog.vue";
import PayrollPayslipLine from "./PayrollPayslipLine.vue";

const props = defineProps<{
  detail?: PayrollPayslipDetail;
  components: PayrollComponent[];
  loading: boolean;
  saving: boolean;
  readOnly: boolean;
  error: string;
  today: string;
  save: (
    input:
      | PayrollDraftAction
      | { paidOn: string; method: string; reference: string },
  ) => Promise<boolean>;
}>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const mode = ref<"" | "manual" | "refund" | "payment" | "advance">("");
const code = ref("");
const componentLabel = usePayrollComponentLabel();
const amount = ref("");
const reason = ref("");
const reasonDrafts = ref(new Map<string, string>());
const reasonsDirty = computed(() => reasonDrafts.value.size > 0);
const commissionCode = ref("");
const commissionCodesWithSales = computed(
  () => new Set(props.detail?.commissionDetails.map(({ code }) => code)),
);
const detailActionsDisabled = computed(
  () => props.saving || Boolean(mode.value) || reasonsDirty.value,
);
const refundId = ref("");
const refundDecision = ref("keep");
const paidOn = ref(props.today);
const method = ref("bank_transfer");
const reference = ref("");
const editable = computed(() =>
  Boolean(
    props.detail?.run.allowedActions?.includes("edit") && !props.readOnly,
  ),
);
const canPay = computed(() =>
  Boolean(
    props.detail?.run.allowedActions?.includes("record-payment") &&
    !props.detail.payment &&
    props.detail.payslip.netMinor > 0 &&
    !props.readOnly,
  ),
);
const branchOptions = computed(() =>
  (props.detail?.branches ?? []).map(({ id, name, isActive }) => ({
    value: id,
    label: isActive ? name : t("employee.inactiveBranch", { name }),
  })),
);
const componentOptions = computed(() =>
  props.components
    .filter(
      (component) =>
        component.visible && isManualPayrollComponent(component.code),
    )
    .map((component) => ({
      value: component.code,
      label: componentLabel(component),
    })),
);
const refundOptions = computed(() =>
  ["keep", "deduct"].map((value) => ({
    value,
    label: t(`payroll.refund.${value}`),
  })),
);
const methodOptions = computed(() =>
  ["bank_transfer", "cash", "other"].map((value) => ({
    value,
    label: t(`payroll.methods.${value}`),
  })),
);
const totals = [
  { key: "grossMinor", label: "payroll.gross" },
  { key: "deductionMinor", label: "payroll.deductions" },
  { key: "netMinor", label: "payroll.net" },
] as const;
const factor = computed(() =>
  bookingMoneyFactor(props.detail?.payslip.currency ?? "USD"),
);
const amountMinor = computed(() =>
  Math.round(Number(amount.value) * factor.value),
);
const canSave = computed(() => {
  if (mode.value === "payment")
    return Boolean(canPay.value && paidOn.value && method.value);
  if (!editable.value || !reason.value.trim()) return false;
  if (mode.value === "refund") return Boolean(refundId.value);
  if (
    mode.value === "manual" &&
    !componentOptions.value.some(({ value }) => value === code.value)
  )
    return false;
  return Boolean(
    amount.value.trim() &&
    hasPrecision(Number(amount.value), factor.value) &&
    amountMinor.value >= 1,
  );
});
function lineLabel(line: PayrollLine) {
  if (line.source === "refund_review" && !line.amountMinor)
    return t("payroll.refund.keep");
  return componentLabel(line);
}
function formatCommissionTotal(line: PayrollLine, currency: PayrollCurrency) {
  return formatPosAmount(
    line.isReduction ? -line.amountMinor : line.amountMinor,
    currency,
  );
}
async function showForm(next: typeof mode.value) {
  mode.value = next;
  reason.value = "";
  await nextTick();
  document.getElementById("payslip-edit")?.scrollIntoView({ block: "nearest" });
}
function setLineReason(line: PayrollLine, value: string) {
  if (value.trim() === (line.reason ?? "")) reasonDrafts.value.delete(line.id);
  else reasonDrafts.value.set(line.id, value);
}
async function saveReasons() {
  if (!editable.value || props.saving || !reasonsDirty.value) return;
  const reasons = Array.from(reasonDrafts.value, ([lineId, reason]) => ({
    lineId,
    reason,
  }));
  if (reasons.length && (await props.save({ action: "reasons", reasons }))) {
    for (const { lineId } of reasons) reasonDrafts.value.delete(lineId);
  }
}
function requestClose() {
  if (
    !props.saving &&
    mode.value !== "manual" &&
    mode.value !== "advance" &&
    !commissionCode.value &&
    (!reasonsDirty.value || window.confirm(t("payroll.discardChanges")))
  )
    emit("close");
}
function closeCommission() {
  if (!props.saving) commissionCode.value = "";
}
function startManual() {
  code.value =
    componentOptions.value.find(({ value }) => value === "BONUS")?.value ??
    componentOptions.value[0]?.value ??
    "";
  amount.value = "";
  reason.value = "";
  mode.value = "manual";
}
function closeManual() {
  if (!props.saving) mode.value = "";
}
function startRefund(id: string) {
  refundId.value = id;
  refundDecision.value = "keep";
  void showForm("refund");
}
function startPayment() {
  paidOn.value = props.today;
  reference.value = "";
  method.value = "bank_transfer";
  void showForm("payment");
}
function changeBranch(value: string | number | null | undefined) {
  if (typeof value === "string" && value !== props.detail?.payslip.branchId)
    void props.save({ action: "branch", branchId: value });
}
async function submit() {
  if (!canSave.value || props.saving) return;
  const note = reason.value.trim();
  let saved = false;
  switch (mode.value) {
    case "manual":
      saved = await props.save({
        action: "add",
        code: code.value,
        amountMinor: amountMinor.value,
        reason: note,
      });
      break;
    case "refund":
      saved = await props.save({
        action: "refund",
        reviewId: refundId.value,
        deduct: refundDecision.value === "deduct",
        reason: note,
      });
      break;
    case "payment":
      saved = await props.save({
        paidOn: paidOn.value,
        method: method.value,
        reference: reference.value.trim(),
      });
      break;
  }
  if (saved) mode.value = "";
}
</script>
