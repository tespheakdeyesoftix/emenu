<template>
  <ModalPanel
    :open="true"
    :title="title"
    :size="mode === 'detail' ? 'wide' : 'medium'"
    :mobile-fullscreen="mode === 'detail'"
    :close-on-backdrop="!saving && !confirmation"
    @close="close"
  >
    <LoadingText v-if="detailsLoading" :text="t('common.loading')" />
    <Alert
      v-if="dialogError && !confirmation"
      theme="red"
      :title="dialogError"
      class="mb-3"
      role="alert"
    />

    <form
      v-if="mode === 'edit'"
      id="salary-advance-edit"
      class="grid items-start gap-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]"
      @submit.prevent="save"
    >
      <Select
        v-if="formBranches.length > 1"
        v-model="form.branchId"
        :label="t('employee.branch')"
        :options="[
          { label: t('employee.chooseBranch'), value: '' },
          ...formBranches,
        ]"
        variant="outline"
        size="md"
        :disabled="saving || hasRepayments"
      />
      <Combobox
        :class="{ 'sm:col-span-2': formBranches.length <= 1 }"
        :model-value="form.employeeId || null"
        :options="employeeOptions"
        :label="t('employee.name')"
        :placeholder="t('employee.search')"
        :disabled="saving || hasRepayments"
        trigger="input"
        variant="outline"
        size="md"
        open-on-focus
        :debounce="150"
        @update:model-value="chooseEmployee"
      />
      <TextInput
        v-model="form.amount"
        type="text"
        inputmode="decimal"
        :label="t('payroll.amount', { currency: form.currency })"
        variant="outline"
        size="md"
        :disabled="saving || hasRepayments"
        required
      />
      <Select
        v-model="form.paymentTypeId"
        :label="t('advance.paymentType')"
        :options="[
          { label: t('advance.choosePaymentType'), value: '' },
          ...advancePaymentTypes,
        ]"
        variant="outline"
        size="md"
        :disabled="
          saving ||
          !advancePaymentTypes.length ||
          (hasRepayments && Boolean(active?.advance.paymentTypeId))
        "
      />
      <p
        v-if="!advancePaymentTypes.length"
        class="m-0 text-sm text-ink-gray-6 sm:col-span-2"
      >
        {{ t("advance.noPaymentType", { currency: form.currency }) }}
      </p>
      <DateFilter
        v-model="form.advancedOn"
        :label="t('advance.date')"
        size="md"
        :disabled="saving || hasRepayments"
      />
      <Textarea
        v-model="form.reason"
        :label="t('payroll.reason')"
        :rows="2"
        variant="outline"
        size="md"
        maxlength="500"
        :disabled="saving"
      />
    </form>

    <form
      v-else-if="mode === 'repay' && active"
      id="salary-advance-repay"
      class="space-y-3"
      @submit.prevent="repay"
    >
      <div class="rounded-lg bg-surface-gray-1 p-3 text-sm">
        {{ t("advance.available") }}
        <strong class="ms-1 tabular-nums">{{
          formatPosAmount(balance, active.advance.currency)
        }}</strong>
      </div>
      <div
        class="grid items-start gap-3 sm:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]"
      >
        <Select
          v-model="repayment.method"
          :label="t('advance.method')"
          :options="methods"
          variant="outline"
          size="md"
          :disabled="saving"
        />
        <TextInput
          v-model="repayment.amount"
          type="text"
          inputmode="decimal"
          :label="t('payroll.amount', { currency: active.advance.currency })"
          variant="outline"
          size="md"
          :disabled="saving"
          required
        />
      </div>
      <template v-if="repayment.method === 'payroll'">
        <Select
          v-if="payrollOptions.length"
          v-model="repayment.payslipId"
          :label="t('nav.employeePayroll')"
          :options="[
            { label: t('advance.selectPayroll'), value: '' },
            ...payrollOptions,
          ]"
          variant="outline"
          size="md"
          :disabled="saving"
        />
        <p v-else class="m-0 text-sm text-ink-gray-6">
          {{ t("advance.noPayroll") }}
        </p>
      </template>
      <template v-else>
        <div
          class="grid items-start gap-3 sm:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]"
        >
          <Select
            v-model="repayment.paymentTypeId"
            :label="t('advance.paymentType')"
            :options="[
              { label: t('advance.choosePaymentType'), value: '' },
              ...repaymentPaymentTypes,
            ]"
            variant="outline"
            size="md"
            :disabled="saving || !repaymentPaymentTypes.length"
          />
          <DateFilter
            v-model="repayment.paidOn"
            :label="t('payroll.paymentDate')"
            size="md"
            :disabled="saving"
          />
        </div>
        <p
          v-if="!repaymentPaymentTypes.length"
          class="m-0 text-sm text-ink-gray-6"
        >
          {{
            t("advance.noPaymentType", { currency: active.advance.currency })
          }}
        </p>
      </template>
      <TextInput
        v-model="repayment.reference"
        :label="t('payroll.paymentReference')"
        maxlength="200"
        variant="outline"
        size="md"
        :disabled="saving"
      />
    </form>

    <div v-else-if="active" class="space-y-4">
      <p class="m-0 text-sm text-ink-gray-6">
        {{ active.advance.employeeCode }} · {{ active.advance.branchName }} ·
        {{ attendanceDate(active.advance.advancedOn) }}
        <template v-if="active.advance.paymentTypeName">
          · {{ active.advance.paymentTypeName }}</template
        >
      </p>
      <dl class="m-0 grid grid-cols-2 gap-2 sm:grid-cols-4">
        <div
          v-for="item in info"
          :key="item.label"
          class="rounded-xl bg-surface-gray-1 p-3"
        >
          <dt class="text-xs text-ink-gray-6">{{ t(item.label) }}</dt>
          <dd class="m-0 mt-1 font-semibold tabular-nums">
            {{ formatPosAmount(item.amount, active.advance.currency) }}
          </dd>
        </div>
      </dl>
      <p
        v-if="active.advance.reason"
        class="m-0 whitespace-pre-wrap break-words text-sm"
      >
        {{ active.advance.reason }}
      </p>
      <section class="rounded-xl border border-outline-gray-1 p-3">
        <h3 class="m-0 text-base font-semibold">
          {{ t("advance.repayments") }}
        </h3>
        <p
          v-if="!active.repayments.length"
          class="mb-0 mt-2 text-sm text-ink-gray-6"
        >
          {{ t("advance.noRepayments") }}
        </p>
        <ul
          v-else
          class="m-0 mt-2 list-none divide-y divide-outline-gray-1 p-0"
        >
          <li
            v-for="row in active.repayments"
            :key="row.id"
            class="flex flex-wrap items-center justify-between gap-2 py-2"
          >
            <div>
              <RouterLink
                v-if="row.runId"
                class="text-sm text-blue-700 underline"
                :to="{
                  name: 'employeePayroll',
                  params: { payrollId: row.runId },
                }"
              >
                {{
                  [
                    t("advance.payroll"),
                    row.periodStart ? attendanceDate(row.periodStart) : "",
                    payrollRunReference(row.runId),
                  ]
                    .filter(Boolean)
                    .join(" · ")
                }}
              </RouterLink>
              <p v-else class="m-0 text-sm font-medium">
                {{ row.paymentTypeName || t(`payroll.methods.${row.method}`) }}
                ·
                {{ row.paidOn ? attendanceDate(row.paidOn) : "" }}
              </p>
              <p
                v-if="row.reference"
                class="m-0 break-words text-xs text-ink-gray-6"
              >
                {{ row.reference }}
              </p>
            </div>
            <div class="flex items-center gap-2">
              <span class="font-semibold tabular-nums">{{
                formatPosAmount(row.amountMinor, active.advance.currency)
              }}</span>
              <Badge
                :theme="
                  row.status === 'paid'
                    ? 'green'
                    : row.status === 'scheduled'
                      ? 'amber'
                      : 'gray'
                "
                :label="t(`advance.${row.status}`)"
              />
              <Button
                v-if="row.status === 'scheduled' && !store.isReadOnly"
                variant="ghost"
                icon="lucide-trash-2"
                :aria-label="t('advance.removeDeduction')"
                :title="t('advance.removeDeduction')"
                :disabled="saving"
                @click="confirm(row.id)"
              />
            </div>
          </li>
        </ul>
      </section>
    </div>

    <template #footer>
      <div class="flex flex-wrap justify-end gap-2">
        <Button
          type="button"
          :label="t(mode === 'detail' ? 'common.close' : 'common.cancel')"
          :disabled="saving"
          @click="leaveForm"
        />
        <template v-if="!store.isReadOnly">
          <Button
            v-if="mode === 'edit'"
            type="submit"
            form="salary-advance-edit"
            :label="t('common.save')"
            :disabled="!canSave"
            :loading="saving"
            variant="solid"
          />
          <Button
            v-else-if="mode === 'repay'"
            type="submit"
            form="salary-advance-repay"
            :label="
              t(
                repayment.method === 'payroll'
                  ? 'advance.schedule'
                  : 'advance.repay',
              )
            "
            :disabled="!canRepay"
            :loading="saving"
            variant="solid"
          />
          <template v-else-if="active">
            <Button
              v-if="!hasRepayments"
              theme="red"
              variant="ghost"
              :label="t('common.delete')"
              :disabled="saving"
              @click="confirm()"
            />
            <Button
              icon-left="lucide-pencil"
              :label="t('advance.edit')"
              :disabled="saving"
              @click="edit"
            />
            <Button
              v-if="balance > 0"
              variant="solid"
              :label="t('advance.repay')"
              :disabled="saving"
              @click="startRepay"
            />
          </template>
        </template>
      </div>
    </template>
  </ModalPanel>

  <ConfirmDialog
    :open="Boolean(confirmation)"
    :title="
      t(
        confirmation?.repaymentId
          ? 'advance.removeDeduction'
          : 'advance.delete',
      )
    "
    :message="
      t(
        confirmation?.repaymentId
          ? 'advance.removeDeductionHelp'
          : 'advance.deleteHelp',
      )
    "
    :busy="saving"
    :error="dialogError"
    @close="
      confirmation = undefined;
      dialogError = '';
    "
    @confirm="remove"
  />
</template>

<script setup lang="ts">
import {
  Alert,
  Badge,
  Button,
  LoadingText,
  Select,
  TextInput,
  Textarea,
} from "frappe-ui";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { RouterLink } from "vue-router";
import ConfirmDialog from "../../../components/ConfirmDialog.vue";
import DateFilter from "../../../components/DateFilter.vue";
import Combobox from "../../../components/DebouncedCombobox.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import { formatPosAmount } from "../../../utils/currency";
import { attendanceDate } from "../composables/useAttendance";
import type { useSalaryAdvances } from "../composables/useSalaryAdvances";
import { payrollRunReference } from "../payrollPresentation";

const { workflow } = defineProps<{
  workflow: ReturnType<typeof useSalaryAdvances>;
}>();
const { t } = useI18n();
const {
  store,
  active,
  mode,
  form,
  repayment,
  employeeOptions,
  formBranches,
  advancePaymentTypes,
  repaymentPaymentTypes,
  payrollOptions,
  balance,
  confirmation,
  canSave,
  canRepay,
  hasRepayments,
  saving,
  detailsLoading,
  dialogError,
  chooseEmployee,
  save,
  close,
  edit,
  startRepay,
  repay,
  confirm,
  remove,
} = workflow;
const title = computed(() =>
  mode.value === "edit"
    ? t(active.value ? "advance.edit" : "advance.new")
    : mode.value === "repay"
      ? t("advance.repay")
      : (active.value?.advance.employeeName ?? t("nav.employeeSalaryAdvances")),
);
const methods = computed(() =>
  ["direct", "payroll"].map((value) => ({
    value,
    label: t(
      value === "payroll" ? "advance.payroll" : "advance.directRepayment",
    ),
  })),
);
const info = computed(() => {
  const advance = active.value?.advance;
  return advance
    ? [
        { label: "advance.amount", amount: advance.amountMinor },
        { label: "advance.paid", amount: advance.paidMinor },
        { label: "advance.scheduled", amount: advance.scheduledMinor },
        {
          label: "advance.balance",
          amount: advance.amountMinor - advance.paidMinor,
        },
      ]
    : [];
});
function leaveForm() {
  if (active.value && mode.value !== "detail") {
    mode.value = "detail";
    dialogError.value = "";
  } else close();
}
</script>
