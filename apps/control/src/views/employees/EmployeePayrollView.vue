<template>
  <PageHeader :title="t('nav.employeePayroll')">
    <template v-if="current">
      <Badge
        :theme="payrollStatusTheme(current.run)"
        :label="t(payrollStatusLabels[current.run.status])"
      />
      <ResponsiveActionButton
        variant="outline"
        size="lg"
        icon="lucide-printer"
        :label="t('payroll.print')"
        :title="t('payroll.print')"
        :disabled="runActionsBusy"
        @click="printOpen = true"
      />
      <Dropdown
        v-if="recalculationActions.length"
        :options="recalculationActions"
        :disabled="runActionsBusy"
        align="end"
      >
        <template #trigger>
          <ResponsiveActionButton
            variant="outline"
            size="lg"
            icon="lucide-refresh-cw"
            icon-right="lucide-chevron-down"
            :label="t('payroll.recalculate')"
            :title="t('payroll.recalculate')"
            :disabled="runActionsBusy"
            class="max-lg:[&_.lucide-chevron-down]:hidden"
          />
        </template>
      </Dropdown>
      <template v-if="runActions.length">
        <div class="hidden flex-wrap items-center gap-2 xl:flex">
          <Button
            v-for="action in runActions"
            :key="action.label"
            :variant="action.primary ? 'solid' : 'outline'"
            size="lg"
            :icon="action.iconOnly ? action.icon : undefined"
            :icon-left="action.iconOnly ? undefined : action.icon"
            :label="action.iconOnly ? undefined : action.label"
            :aria-label="action.iconOnly ? action.label : undefined"
            :title="action.iconOnly ? action.label : undefined"
            :disabled="action.disabled"
            @click="action.onClick()"
          />
        </div>
      </template>
      <div v-if="mobileActions.length" class="xl:hidden">
        <Dropdown
          :options="mobileActions"
          :disabled="runActionsBusy"
          align="end"
        >
          <template #trigger>
            <Button
              variant="outline"
              size="lg"
              icon="lucide-ellipsis"
              :aria-label="t('common.moreActions')"
              :title="t('common.moreActions')"
              :disabled="runActionsBusy"
            />
          </template>
        </Dropdown>
      </div>
      <div v-if="managementActions.length" class="hidden xl:block">
        <Dropdown
          :options="managementActions"
          :disabled="runActionsBusy"
          align="end"
        >
          <template #trigger>
            <Button
              variant="outline"
              size="lg"
              icon="lucide-ellipsis"
              :aria-label="t('common.moreActions')"
              :title="t('common.moreActions')"
              :disabled="runActionsBusy"
            />
          </template>
        </Dropdown>
      </div>
    </template>
    <template v-else-if="!payrollId">
      <ResponsiveActionButton
        icon="lucide-refresh-cw"
        :label="t('pages.orders.refresh')"
        variant="subtle"
        size="lg"
        :loading="loading"
        @click="loadLocation()"
      />
      <PageCreateActions
        v-if="!store.isReadOnly"
        :actions="[
          {
            label: t('payroll.newRun'),
            onClick: startRun,
            disabled: loading,
            dialog: true,
          },
        ]"
      />
    </template>
  </PageHeader>

  <Alert
    v-if="
      payrollId &&
      error &&
      !newOpen &&
      !confirmOpen &&
      !deleteOpen &&
      !reviewAction &&
      !recalculation
    "
    theme="red"
    :title="error"
    class="mb-4"
  />
  <LoadingText
    v-if="payrollId && loading"
    :text="t('common.loading')"
    class="mb-3"
  />
  <template v-if="current">
    <section
      class="mb-4 rounded-2xl border border-teal-100 bg-teal-50/60 p-4 sm:p-5"
    >
      <Button
        variant="ghost"
        icon-left="lucide-arrow-left"
        :label="t('payroll.runs')"
        :disabled="runActionsBusy"
        @click="navigatePayroll()"
      />
      <h2 class="mb-0 mt-2 text-lg font-semibold">
        {{ payrollPeriod(current.run) }}
      </h2>
      <p class="mb-0 mt-1 text-sm text-ink-gray-6">
        {{
          [current.run.branchName, payrollRunReference(current.run.id)]
            .filter(Boolean)
            .join(" · ")
        }}
      </p>
    </section>
    <Alert
      v-if="current.run.reviewNote"
      :theme="current.run.status === 'pending' ? 'blue' : 'amber'"
      :title="
        t(
          current.run.status === 'pending'
            ? 'payroll.submissionNote'
            : 'payroll.changesRequested',
        )
      "
      :description="current.run.reviewNote"
      class="mb-4"
    />

    <PayrollRunSummary
      v-if="totals.length"
      :components="current.components"
      :totals="totals"
    />

    <section class="card overflow-hidden">
      <div
        class="flex flex-wrap items-center justify-between gap-2 border-b border-outline-gray-1 p-4"
      >
        <h2
          ref="payslipsHeading"
          tabindex="-1"
          class="m-0 text-base font-semibold"
        >
          {{ t("payroll.payslips") }}
        </h2>
        <div class="flex flex-wrap items-center gap-2">
          <TextInput
            v-if="current.payslips.length > 8"
            v-model="search"
            type="search"
            :placeholder="t('attendance.findEmployee')"
            :aria-label="t('attendance.findEmployee')"
          />
          <template v-if="editing">
            <Button
              variant="ghost"
              :label="t('common.cancel')"
              :disabled="saving"
              @click="discardComponents"
            />
            <Button
              variant="solid"
              :label="t('common.save')"
              :loading="saving"
              :disabled="loading || !gridChanges?.length"
              @click="saveComponents"
            />
          </template>
        </div>
      </div>
      <Alert
        v-if="exportError"
        theme="red"
        :title="exportError"
        class="m-4"
        role="alert"
      />
      <Alert
        v-if="inlineError"
        theme="red"
        :title="inlineError"
        class="m-4"
        role="alert"
      />
      <p v-if="!visiblePayslips.length" class="m-0 p-4 text-sm text-ink-gray-6">
        {{ t("payroll.noPayslips") }}
      </p>
      <PayrollRunPayslips
        v-else
        v-model:selected-payment-ids="selectedPaymentIds"
        :can-select-payments="canSelectPayments"
        :editing="editing"
        :payslips="visiblePayslips"
        :attendance="attendance.data.value"
        :components="
          current.components.filter((component) => component.visible)
        "
        :editable="
          Boolean(current.run.allowedActions?.includes('edit')) &&
          !store.isReadOnly
        "
        :finalized="Boolean(current.run.finalizedAt)"
        :busy="loading || saving || slipLoading"
        :grid="grid"
        @open="openSlip"
        @commission="openCommission"
        @attendance="attendanceSlip = $event"
        @employee="employeeSlip = $event"
      />
    </section>
    <PayrollPaymentActions
      v-if="selectedPayments.length || selectedRecordedPayments.length"
      :unpaid-count="selectedPayments.length"
      :paid-count="selectedRecordedPayments.length"
      :loading="loading"
      :saving="saving"
      @record="openBulkPayment"
      @cancel-payment="openBulkCancellation"
      @clear="clearSelectedPayments"
    />
  </template>

  <PayrollRunsList
    v-else-if="!payrollId"
    :list="list"
    :loading="loading"
    :error="newOpen ? '' : error"
    :page="page"
    :page-size="pageSize"
    :filters="runFilters"
    @load="loadLocation"
    @update:filters="updateRunFilters"
  />
  <div v-else-if="!loading && !current" class="flex flex-wrap gap-2">
    <Button
      v-if="payrollId"
      icon-left="lucide-arrow-left"
      :label="t('payroll.runs')"
      @click="navigatePayroll()"
    />
    <Button :label="t('common.tryAgain')" @click="loadLocation()" />
  </div>

  <ModalPanel
    :open="newOpen"
    :title="t('payroll.newRun')"
    :close-on-backdrop="!saving"
    @close="!saving && (newOpen = false)"
  >
    <form id="new-payroll-run" class="space-y-3" @submit.prevent="generate">
      <Select
        v-if="branches.length > 1"
        v-model="chosenBranchId"
        :options="branchOptions"
        :label="t('payroll.branch')"
        :disabled="saving"
      />
      <div class="grid grid-cols-2 gap-3">
        <Select
          v-model="month"
          :options="months"
          :label="t('payroll.month')"
          :disabled="saving"
        />
        <TextInput
          v-model="year"
          type="number"
          min="2000"
          max="2099"
          step="1"
          required
          :label="t('payroll.year')"
          :disabled="saving"
        />
      </div>
      <Alert v-if="error" theme="red" :title="error" />
      <Alert
        v-else-if="!branches.length"
        theme="red"
        :title="t('payroll.noActiveBranches')"
      />
    </form>
    <template #footer>
      <div class="grid w-full grid-cols-2 gap-2 sm:flex sm:justify-end">
        <Button
          :label="t('common.cancel')"
          :disabled="saving"
          @click="newOpen = false"
        />
        <Button
          type="submit"
          form="new-payroll-run"
          variant="solid"
          :loading="saving"
          :disabled="!newRunBranchId"
          :label="t('payroll.generate')"
        />
      </div>
    </template>
  </ModalPanel>

  <ModalPanel
    :open="Boolean(recalculation)"
    :title="t(recalculationLabel)"
    :close-on-backdrop="!saving"
    @close="!saving && (recalculation = null)"
  >
    <p class="m-0 text-sm text-ink-gray-7">
      {{ t(`${recalculationLabel}Help`) }}
    </p>
    <Alert v-if="error" theme="red" :title="error" class="mt-3" role="alert" />
    <template #footer>
      <Button
        :label="t('common.cancel')"
        :disabled="saving"
        @click="recalculation = null"
      />
      <Button
        variant="solid"
        :label="t(recalculationLabel)"
        :loading="saving"
        @click="applyRecalculation"
      />
    </template>
  </ModalPanel>

  <ModalPanel
    :open="Boolean(reviewAction)"
    :title="reviewTitle"
    :close-on-backdrop="!saving"
    @close="!saving && (reviewAction = null)"
  >
    <p v-if="reviewAction" class="m-0 text-sm text-ink-gray-7">
      {{ t(reviewInfo[reviewAction].help) }}
    </p>
    <Textarea
      v-model="reviewNote"
      :label="t(noteRequired ? 'payroll.requiredNote' : 'payroll.optionalNote')"
      :maxlength="1000"
      :disabled="saving"
      class="mt-3"
    />
    <Alert v-if="error" theme="red" :title="error" class="mt-3" role="alert" />
    <template #footer>
      <Button
        :label="t('common.cancel')"
        :disabled="saving"
        @click="reviewAction = null"
      />
      <Button
        variant="solid"
        :label="reviewTitle"
        :loading="saving"
        :disabled="noteRequired && !reviewNote.trim()"
        @click="saveReview"
      />
    </template>
  </ModalPanel>

  <ConfirmDialog
    :open="confirmOpen"
    :title="t('payroll.finalize')"
    :message="t('payroll.finalizeHelp')"
    confirm-icon="lucide-lock"
    :confirm-label="t('payroll.finalize')"
    :loading-label="t('common.loading')"
    :busy="saving"
    :error="error"
    @close="confirmOpen = false"
    @confirm="finalize"
  />

  <PayrollApprovalShareDialog
    v-if="approvalShareOpen && current?.run.submittedAt"
    :run="current.run"
    @close="approvalShareOpen = false"
  />

  <ConfirmDialog
    :open="deleteOpen"
    :title="t(finalizedRunId ? 'payroll.forceDeleteRun' : 'payroll.deleteRun')"
    :message="
      t(finalizedRunId ? 'payroll.forceDeleteRunHelp' : 'payroll.deleteRunHelp')
    "
    confirm-icon="lucide-trash-2"
    :confirm-label="
      t(finalizedRunId ? 'payroll.deletePermanently' : 'common.delete')
    "
    :confirm-disabled="
      Boolean(finalizedRunId && deleteConfirmation !== finalizedRunId)
    "
    :dismiss-label="t('payroll.keepRun')"
    :loading-label="t('common.loading')"
    :busy="saving"
    :error="error"
    @close="deleteOpen = false"
    @confirm="deleteRun"
  >
    <div v-if="finalizedRunId" class="mt-4 space-y-2">
      <code
        class="block select-all break-all rounded-lg bg-surface-gray-2 px-3 py-2 text-sm"
      >
        {{ finalizedRunId }}
      </code>
      <TextInput
        v-model="deleteConfirmation"
        :label="t('payroll.confirmRunId')"
        :disabled="saving"
        autocomplete="off"
        :spellcheck="false"
        variant="outline"
        size="lg"
      />
    </div>
  </ConfirmDialog>

  <PayrollHistoryDialog
    v-if="current && historyOpen"
    :run="current.run"
    :components="current.components"
    @close="historyOpen = false"
  />
  <PayrollPrintDialog
    v-if="current && printOpen"
    :run="current.run"
    @close="printOpen = false"
  />

  <PayrollCommissionDialog
    v-if="commission && current"
    :code="commission.code"
    :run-id="current.run.id"
    :payslip-id="commission.payslipId"
    @close="commission = undefined"
  />
  <PayrollPayslipDialog
    v-if="slipOpen"
    :components="current?.components ?? []"
    :detail="slip"
    :loading="slipLoading"
    :saving="saving"
    :read-only="store.isReadOnly"
    :error="slipError"
    :today="today()"
    :save="saveSlip"
    :cancel-payment="cancelSlipPayment"
    @close="slipOpen = false"
  />
  <PayrollRecordPaymentDialog
    v-if="bulkPaymentOpen"
    :today="today()"
    :saving="saving"
    :error="bulkPaymentError"
    :payslips="selectedPayments"
    :save="recordSelectedPayments"
    @close="bulkPaymentOpen = false"
  />
  <PayrollAttendanceDialog
    v-if="current && attendanceSlip"
    :run="current.run"
    :payslip="attendanceSlip"
    @close="attendanceSlip = undefined"
    @adjusted="attendance.load"
  />
  <PayrollCancelPaymentDialog
    v-if="bulkCancellationOpen && current"
    :revision="current.run.revision"
    :payslips="selectedRecordedPayments"
    :saving="saving"
    :error="paymentCancellationError"
    :save="cancelSelectedPayments"
    @close="bulkCancellationOpen = false"
  />
  <PayrollEmployeeDialog
    v-if="employeeSlip"
    :id="employeeSlip.employeeId"
    :syncing-salary="saving"
    @close="employeeSlip = undefined"
    @salary-saved="recalculatePayslipSalary(employeeSlip.id)"
  />
</template>

<script setup lang="ts">
import {
  Alert,
  Badge,
  Button,
  Dropdown,
  LoadingText,
  Select,
  Textarea,
  TextInput,
} from "frappe-ui";
import {
  computed,
  nextTick,
  onMounted,
  onScopeDispose,
  ref,
  useTemplateRef,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import { onBeforeRouteLeave, onBeforeRouteUpdate } from "vue-router";
import {
  isPayrollCommission,
  type PayrollCommissionCode,
  type PayrollDecision,
  type PayrollPaymentInput,
  type PayrollPaymentCancellationInput,
  type PayrollPayslip,
} from "../../../../../shared/employeePayroll";
import ConfirmDialog from "../../components/ConfirmDialog.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import PageHeader from "../../components/PageHeader.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import PayrollApprovalShareDialog from "./components/PayrollApprovalShareDialog.vue";
import PayrollAttendanceDialog from "./components/PayrollAttendanceDialog.vue";
import PayrollCommissionDialog from "./components/PayrollCommissionDialog.vue";
import PayrollEmployeeDialog from "./components/PayrollEmployeeDialog.vue";
import PayrollHistoryDialog from "./components/PayrollHistoryDialog.vue";
import PayrollPrintDialog from "./components/PayrollPrintDialog.vue";
import PayrollPaymentActions from "./components/PayrollPaymentActions.vue";
import PayrollPayslipDialog from "./components/PayrollPayslipDialog.vue";
import PayrollRecordPaymentDialog from "./components/PayrollRecordPaymentDialog.vue";
import PayrollCancelPaymentDialog from "./components/PayrollCancelPaymentDialog.vue";
import { usePayrollPaymentSelection } from "./composables/usePayrollPaymentSelection";
import { usePayrollExport } from "./composables/usePayrollExport";
import PayrollRunPayslips from "./components/PayrollRunPayslips.vue";
import PayrollRunsList from "./components/PayrollRunsList.vue";
import PayrollRunSummary from "./components/PayrollRunSummary.vue";
import {
  payrollPeriod,
  payrollStatusLabels,
  useEmployeePayroll,
} from "./composables/useEmployeePayroll";
import { payrollRunReference, payrollStatusTheme } from "./payrollPresentation";

const { t, locale } = useI18n();
const {
  store,
  list,
  current,
  totals,
  attendance,
  payrollId,
  slip,
  slipOpen,
  error,
  slipError,
  bulkPaymentError,
  paymentCancellationError,
  inlineError,
  loading,
  saving,
  slipLoading,
  page,
  pageSize,
  runFilters,
  updateRunFilters,
  today,
  loadLocation,
  navigatePayroll,
  saveRun,
  openSlip,
  saveSlip,
  saveRunPayments,
  cancelRunPayments,
  cancelSlipPayment,
  recalculatePayslipSalary,
  grid,
  discardComponents,
  saveComponents,
} = useEmployeePayroll();
const newOpen = ref(false);
const confirmOpen = ref(false);
const deleteOpen = ref(false);
const deleteConfirmation = ref("");
const finalizedRunId = computed(() =>
  current.value?.run.finalizedAt ? current.value.run.id : "",
);
const historyOpen = ref(false);
const printOpen = ref(false);
const bulkPaymentOpen = ref(false);
const bulkCancellationOpen = ref(false);
const payslipsHeading = useTemplateRef<HTMLHeadingElement>("payslipsHeading");
const {
  selectedPaymentIds,
  canSelectPayments,
  selectedPayments,
  selectedRecordedPayments,
  clearPaymentSelection,
} = usePayrollPaymentSelection(current, () => store.isReadOnly);
const commission = ref<{ payslipId: string; code: PayrollCommissionCode }>();
const reviewInfo = {
  submit: {
    label: "payroll.submitForApproval",
    help: "payroll.submitHelp",
    icon: "lucide-send",
  },
  withdraw: {
    label: "payroll.withdraw",
    help: "payroll.withdrawHelp",
    icon: "lucide-undo-2",
  },
  "request-changes": {
    label: "payroll.requestChanges",
    help: "payroll.requestChangesHelp",
    icon: "lucide-message-square",
  },
  approve: {
    label: "payroll.approve",
    help: "payroll.approveHelp",
    icon: "lucide-check",
  },
  "revoke-approval": {
    label: "payroll.revokeApproval",
    help: "payroll.revokeApprovalHelp",
    icon: "lucide-undo-2",
  },
  cancel: {
    label: "payroll.cancelRun",
    help: "payroll.cancelRunHelp",
    icon: "lucide-ban",
  },
} satisfies Record<
  Exclude<PayrollDecision, "finalize">,
  { label: string; help: string; icon: string }
>;
const reviewAction = ref<keyof typeof reviewInfo | null>(null);
const reviewNote = ref("");
const noteRequired = computed(
  () => reviewAction.value !== "submit" && reviewAction.value !== "approve",
);
const reviewTitle = computed(() =>
  reviewAction.value ? actionLabel(reviewAction.value) : "",
);
const approvalShareOpen = ref(false);
const recalculationLabels = {
  "recalculate-basic-salary": "payroll.recalculateBasicSalary",
  "recalculate-salary-deductions": "payroll.recalculateSalaryDeductions",
} as const;
const recalculation = ref<keyof typeof recalculationLabels | null>(null);
const recalculationLabel = computed(
  () => recalculationLabels[recalculation.value ?? "recalculate-basic-salary"],
);
const employeeSlip = ref<PayrollPayslip>();
const attendanceSlip = ref<PayrollPayslip>();
const { dirty: editing, changes: gridChanges } = grid;
const { exporting, exportError, exportExcel } = usePayrollExport({
  payroll: () => current.value,
  attendance: () => attendance.data.value,
  blocked: () =>
    saving.value || loading.value || editing.value || attendance.loading.value,
});
const runActionsBusy = computed(
  () => saving.value || loading.value || editing.value || exporting.value,
);
const editablePayroll = computed(() => {
  const payroll = current.value;
  if (payroll?.run.allowedActions?.includes("edit") && !store.isReadOnly)
    return payroll;
});
const recalculationActions = computed(() => {
  const payroll = editablePayroll.value;
  if (!payroll) return [];
  const disabled = runActionsBusy.value || !payroll.payslips.length;
  return [
    {
      label: t("payroll.recalculateBasicSalary"),
      icon: "lucide-refresh-cw",
      onClick: () => openRecalculation("recalculate-basic-salary"),
      disabled,
    },
    {
      label: t("payroll.refresh"),
      icon: "lucide-refresh-cw",
      onClick: () => saveRun("refresh"),
      disabled: runActionsBusy.value,
    },
    {
      label: t("payroll.recalculateSalaryDeductions"),
      icon: "lucide-refresh-cw",
      onClick: () => openRecalculation("recalculate-salary-deductions"),
      disabled,
    },
  ];
});
const runActions = computed(() => {
  const payroll = current.value;
  if (!payroll || store.isReadOnly) return [];
  const disabled = runActionsBusy.value || !payroll.payslips.length;
  const actions = payroll.run.allowedActions ?? [];
  const primary = (["submit", "approve", "finalize"] as const).find((action) =>
    actions.includes(action),
  );
  const share = {
    label: t("payroll.shareApproval"),
    icon: "lucide-share-2",
    onClick: () => {
      approvalShareOpen.value = true;
    },
    disabled: runActionsBusy.value,
    primary: false,
    iconOnly: true,
  };
  return [
    ...(payroll.run.status === "pending" ? [share] : []),
    ...(primary
      ? [
          {
            label:
              primary === "finalize"
                ? t("payroll.finalize")
                : actionLabel(primary),
            icon:
              primary === "finalize" ? "lucide-lock" : reviewInfo[primary].icon,
            onClick: () =>
              primary === "finalize" ? openFinalization() : openReview(primary),
            disabled,
            primary: true,
            iconOnly: false,
          },
        ]
      : []),
  ];
});
const managementActions = computed(() => {
  const run = current.value?.run;
  if (!run) return [];
  const actions = store.isReadOnly ? [] : (run.allowedActions ?? []);
  return [
    {
      label: t("payroll.exportExcel"),
      icon: "lucide-file-spreadsheet",
      disabled:
        runActionsBusy.value ||
        attendance.loading.value ||
        !current.value?.payslips.length,
      onClick: exportExcel,
    },
    ...(["withdraw", "request-changes", "revoke-approval", "cancel"] as const)
      .filter((action) => actions.includes(action))
      .map((action) => ({
        label: actionLabel(action),
        icon: reviewInfo[action].icon,
        onClick: () => openReview(action),
      })),
    {
      label: t("payroll.history"),
      icon: "lucide-history",
      onClick: () => {
        historyOpen.value = true;
      },
    },
    ...(actions.includes("delete") || actions.includes("force-delete")
      ? [
          {
            label: t(
              actions.includes("force-delete")
                ? "payroll.forceDeleteRun"
                : "common.delete",
            ),
            icon: "lucide-trash-2",
            onClick: () => {
              error.value = "";
              deleteConfirmation.value = "";
              deleteOpen.value = true;
            },
          },
        ]
      : []),
  ];
});
const mobileActions = computed(() => [
  ...runActions.value,
  ...managementActions.value,
]);
const search = ref("");
const [yearValue, monthValue] = today().split("-");
const year = ref(yearValue);
const month = ref(monthValue);
const chosenBranchId = ref("");
const branches = computed(() => list.value?.branches ?? []);
const branchOptions = computed(() => [
  { label: t("employee.chooseBranch"), value: "" },
  ...branches.value.map(({ id, name }) => ({ label: name, value: id })),
]);
const newRunBranchId = computed(() =>
  branches.value.length === 1 ? branches.value[0].id : chosenBranchId.value,
);
const months = computed(() => {
  const format = new Intl.DateTimeFormat(locale.value, {
    timeZone: "UTC",
    month: "long",
  });
  return Array.from({ length: 12 }, (_, index) => ({
    label: format.format(Date.UTC(2020, index, 1)),
    value: String(index + 1).padStart(2, "0"),
  }));
});
const visiblePayslips = computed(() => {
  const query = search.value.trim().toLowerCase();
  return (current.value?.payslips ?? []).filter(
    ({ employeeName, employeeCode }) =>
      `${employeeName} ${employeeCode}`.toLowerCase().includes(query),
  );
});
async function clearSelectedPayments() {
  selectedPaymentIds.value = [];
  await nextTick();
  payslipsHeading.value?.focus({ preventScroll: true });
}

function openBulkPayment() {
  bulkPaymentError.value = "";
  bulkPaymentOpen.value = true;
}

async function recordSelectedPayments(input: PayrollPaymentInput) {
  const ids = selectedPayments.value.map(({ id }) => id);
  const success = await saveRunPayments(ids, input);
  if (success) clearPaymentSelection(ids);
  return success;
}

function openBulkCancellation() {
  paymentCancellationError.value = "";
  bulkCancellationOpen.value = true;
}

async function cancelSelectedPayments(input: PayrollPaymentCancellationInput) {
  const ids = selectedRecordedPayments.value.map(({ id }) => id);
  const success = await cancelRunPayments(ids, input);
  if (success) clearPaymentSelection(ids);
  return success;
}

function startRun() {
  error.value = "";
  chosenBranchId.value = "";
  newOpen.value = true;
}
function actionLabel(action: keyof typeof reviewInfo) {
  return t(
    action === "submit" && current.value?.run.status === "changesRequested"
      ? "payroll.resubmit"
      : reviewInfo[action].label,
  );
}
async function deleteRun() {
  const id = finalizedRunId.value;
  if (id && deleteConfirmation.value !== id) return;
  if (
    await saveRun("delete", {
      confirmationId: id ? deleteConfirmation.value : undefined,
    })
  )
    deleteOpen.value = false;
}
function openReview(action: keyof typeof reviewInfo) {
  error.value = "";
  reviewNote.value = "";
  reviewAction.value = action;
}
async function saveReview() {
  const action = reviewAction.value;
  if (!action || (noteRequired.value && !reviewNote.value.trim())) return;
  if (await saveRun(action, { note: reviewNote.value.trim() })) {
    reviewAction.value = null;
    if (action === "submit") approvalShareOpen.value = true;
  }
}
function openRecalculation(action: keyof typeof recalculationLabels) {
  error.value = "";
  recalculation.value = action;
}
async function applyRecalculation() {
  if (recalculation.value && (await saveRun(recalculation.value)))
    recalculation.value = null;
}
function openFinalization() {
  error.value = "";
  confirmOpen.value = true;
}
async function generate() {
  const branchId = newRunBranchId.value;
  if (
    branchId &&
    (await saveRun("create", {
      period: { month: `${year.value}-${month.value}`, branchId },
    }))
  ) {
    newOpen.value = false;
  }
}
async function finalize() {
  if (await saveRun("finalize")) confirmOpen.value = false;
}

function openCommission(payslipId: string, code: string) {
  if (isPayrollCommission(code)) commission.value = { payslipId, code };
}

watch(payrollId, () => {
  search.value = "";
  reviewAction.value = null;
  historyOpen.value = printOpen.value = false;
  employeeSlip.value = undefined;
  attendanceSlip.value = undefined;
  commission.value = undefined;
  selectedPaymentIds.value = [];
  bulkPaymentOpen.value = false;
  bulkCancellationOpen.value = false;
  exportError.value = "";
  approvalShareOpen.value = false;
  recalculation.value = null;
  newOpen.value = confirmOpen.value = deleteOpen.value = false;
  deleteConfirmation.value = "";
});
function allowNavigation() {
  return (
    !saving.value &&
    (!editing.value || window.confirm(t("payroll.discardChanges")))
  );
}
onBeforeRouteLeave(allowNavigation);
onBeforeRouteUpdate(
  (to, from) =>
    to.params.payrollId === from.params.payrollId || allowNavigation(),
);
function warnBeforeUnload(event: BeforeUnloadEvent) {
  if (editing.value) event.preventDefault();
}
onMounted(() => window.addEventListener("beforeunload", warnBeforeUnload));
onScopeDispose(() =>
  window.removeEventListener("beforeunload", warnBeforeUnload),
);
</script>
