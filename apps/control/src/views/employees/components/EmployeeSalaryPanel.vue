<template>
  <section class="space-y-3 rounded-xl border border-outline-gray-1 p-4">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <div>
        <div class="text-sm text-ink-gray-6">
          {{ t("employee.salary.current") }}
        </div>
        <div v-if="salary" class="mt-1 font-semibold">
          {{
            salary.amountMinor === null
              ? t("employee.salary.notSet")
              : formatAmount(salary.amountMinor, salary.currency)
          }}
        </div>
      </div>
      <Button
        v-if="salary && !error && !store.isReadOnly"
        type="button"
        variant="subtle"
        icon-left="lucide-pencil"
        :label="actionLabel"
        :disabled="disabled || loading"
        @click="beginChange"
      />
    </div>
    <LoadingText v-if="loading" :text="t('common.loading')" />
    <Alert
      v-else-if="error"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <div
      v-else-if="salary"
      class="space-y-2 border-t border-outline-gray-1 pt-3"
    >
      <h3 class="m-0 text-sm font-semibold">
        {{ t("employee.salary.history") }}
      </h3>
      <ul
        v-if="salary.changes.length"
        class="m-0 max-h-56 list-none divide-y divide-outline-gray-1 overflow-y-auto p-0"
      >
        <li
          v-for="(change, index) in salary.changes"
          :key="index"
          class="space-y-1 py-2 text-sm"
        >
          <p class="m-0 font-medium">
            {{ formatAmount(change.previousAmountMinor, change.currency) }} →
            {{ formatAmount(change.amountMinor, change.currency) }}
          </p>
          <p class="m-0 text-ink-gray-6">
            {{ attendanceTime(change.changedAt, store.business.timezone) }} ·
            {{ change.changedByName }}
          </p>
          <p v-if="change.note" class="m-0 whitespace-pre-wrap break-words">
            {{ change.note }}
          </p>
        </li>
      </ul>
      <p v-else class="m-0 text-sm text-ink-gray-6">
        {{ t("employee.salary.noChanges") }}
      </p>
    </div>
  </section>

  <ModalPanel
    :open="changing"
    :title="actionLabel"
    :close-on-backdrop="!saving"
    @close="closeChange"
  >
    <form
      id="employee-salary-form"
      class="space-y-3"
      @submit.prevent="saveChange"
    >
      <TextInput
        :model-value="amount"
        :label="t('employee.basicSalary', { currency: salary?.currency })"
        type="number"
        min="0"
        :step="salary?.currency === 'USD' ? '0.01' : '1'"
        inputmode="decimal"
        required
        :disabled="saving"
        @update:model-value="amount = String($event ?? '')"
      />
      <Textarea
        v-model.trim="note"
        :label="t('employee.note')"
        maxlength="500"
        :disabled="saving"
      />
      <Alert v-if="saveError" theme="red" :title="saveError" role="alert" />
    </form>
    <template #footer>
      <Button
        :label="t('common.cancel')"
        :disabled="saving"
        @click="closeChange"
      />
      <Button
        type="submit"
        form="employee-salary-form"
        variant="solid"
        :label="t('common.save')"
        :loading="saving"
        :disabled="!amount.trim()"
      />
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import {
  Alert,
  Button,
  LoadingText,
  Textarea,
  TextInput,
  toast,
} from "frappe-ui";
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import type { EmployeeSalary } from "../../../../../../shared/employeeSalary";
import { bookingMoneyFactor } from "../../../../../../shared/bookingQuote";
import ModalPanel from "../../../components/ModalPanel.vue";
import { formatPosAmount } from "../../../utils/currency";
import { employeeEndpoint } from "../composables/employeeClient";
import {
  attendanceTime,
  useAttendanceQuery,
  useAttendanceSave,
} from "../composables/useAttendance";

const props = defineProps<{ employeeId: string; disabled: boolean }>();
const emit = defineEmits<{ saved: [] }>();
const { t } = useI18n();
const endpoint = () =>
  `${employeeEndpoint}/${encodeURIComponent(props.employeeId)}/basic-salary`;
const {
  data: salary,
  loading,
  error,
  load,
} = useAttendanceQuery<EmployeeSalary>(endpoint);
const actionLabel = computed(() =>
  t(
    salary.value?.amountMinor === null
      ? "employee.salary.set"
      : "employee.salary.change",
  ),
);
const { store, save, saving, saveError } = useAttendanceSave();
const changing = ref(false);
const amount = ref("");
const note = ref("");
const formatAmount = (
  minor: number | null,
  currency: EmployeeSalary["currency"],
) => (minor === null ? "—" : formatPosAmount(minor, currency));

function beginChange() {
  const current = salary.value;
  if (!current) return;
  amount.value =
    current.amountMinor == null
      ? ""
      : String(current.amountMinor / bookingMoneyFactor(current.currency));
  note.value = "";
  saveError.value = "";
  changing.value = true;
}

function closeChange() {
  if (saving.value) return;
  changing.value = false;
  if (saveError.value) void load();
}

async function saveChange() {
  const current = salary.value;
  if (!current || !amount.value.trim()) return;
  const updated = await save<EmployeeSalary>(endpoint(), "PATCH", {
    basicSalary: Number(amount.value),
    currency: current.currency,
    revision: current.revision,
    note: note.value,
  });
  if (!updated) return;
  salary.value = updated;
  changing.value = false;
  toast.success(t("employee.salary.saved"));
  emit("saved");
}
</script>
