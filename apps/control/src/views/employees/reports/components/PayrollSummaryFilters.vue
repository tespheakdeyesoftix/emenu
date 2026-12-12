<template>
  <form
    :class="
      sheet || modal
        ? 'bg-white'
        : 'rounded-2xl border border-slate-200 bg-white shadow-sm'
    "
    data-no-sheet-drag
    @submit.prevent="$emit('apply')"
  >
    <div
      class="grid gap-4 p-5 sm:grid-cols-2"
      :class="!modal && branchOptions.length > 2 && 'xl:grid-cols-3'"
    >
      <DatePicker
        v-model="draft.from"
        :open-on-focus="false"
        :label="t('saleSummary.from')"
        :placeholder="t('common.selectDate')"
        size="lg"
        variant="outline"
        format="DD/MM/YYYY"
        :typeable="!sheet"
        :max="draft.to || undefined"
        required
      />
      <DatePicker
        v-model="draft.to"
        :open-on-focus="false"
        :label="t('saleSummary.to')"
        :placeholder="t('common.selectDate')"
        size="lg"
        variant="outline"
        format="DD/MM/YYYY"
        :typeable="!sheet"
        :min="draft.from || undefined"
        required
      />
      <Select
        v-if="branchOptions.length > 2"
        v-model="draft.branchId"
        :label="t('saleSummary.branch_id')"
        :options="branchOptions"
        size="lg"
        variant="outline"
      />
    </div>
    <div
      v-if="modal"
      class="grid gap-4 border-t border-dashed border-slate-200 bg-slate-50/60 p-5 sm:grid-cols-2"
    >
      <TextInput
        v-model="draft.employee"
        :label="t('payrollSummary.employee')"
        :placeholder="t('payrollSummary.employeeSearch')"
        type="search"
        size="lg"
        variant="outline"
        maxlength="120"
      />
      <Select
        v-model="draft.status"
        :label="t('payrollSummary.status')"
        :options="statusOptions"
        size="lg"
        variant="outline"
      />
    </div>
    <p v-if="validation" role="alert" class="px-5 text-sm text-red-700">
      {{ validation }}
    </p>
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 px-5 py-3"
      :class="{
        'sticky bottom-0 z-10 bg-white pb-[max(0.75rem,env(safe-area-inset-bottom))]':
          sheet,
      }"
    >
      <div class="flex flex-wrap items-center gap-1">
        <Button
          v-for="key in presets"
          :key="key"
          variant="ghost"
          size="sm"
          @click="$emit('preset', key)"
        >
          {{ t("saleSummary." + key) }}
        </Button>
        <span
          v-if="!modal && statusOptions"
          class="mx-2 hidden h-4 border-l border-slate-200 sm:block"
        />
        <Button
          v-if="!modal && statusOptions"
          id="payroll-summary-advanced"
          variant="ghost"
          size="sm"
          aria-haspopup="dialog"
          @click="$emit('advanced')"
        >
          <template #prefix><SlidersHorizontal :size="14" /></template>
          {{ t("saleSummary.advanced") }}
          <Badge
            v-if="advancedCount"
            :label="String(advancedCount)"
            theme="green"
          />
        </Button>
      </div>
      <div class="ml-auto flex items-center gap-2">
        <Button
          v-if="sheet || modal"
          variant="outline"
          @click="$emit('close')"
          >{{ t("common.close") }}</Button
        >
        <Button variant="ghost" @click="$emit('reset')">{{
          t("saleSummary.reset")
        }}</Button>
        <Button
          type="submit"
          variant="solid"
          theme="green"
          size="lg"
          :loading="loading"
        >
          <template #prefix><Play :size="13" /></template>
          {{ t("saleSummary.run") }}
        </Button>
      </div>
    </div>
  </form>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { Badge, Button, DatePicker, Select, TextInput } from "frappe-ui";
import { Play, SlidersHorizontal } from "lucide-vue-next";
import type { PayrollSummaryFilters } from "../../../../../../../shared/payrollSummaryReport";
import type { PayrollSummaryPreset } from "../composables/usePayrollSummaryFilters";

type Option = { value: string; label: string };
const props = defineProps<{
  draft: Pick<PayrollSummaryFilters, "from" | "to" | "branchId"> &
    Partial<Pick<PayrollSummaryFilters, "employee" | "status">>;
  branchOptions: Option[];
  statusOptions?: Option[];
  loading: boolean;
  validation: string;
  sheet?: boolean;
  modal?: boolean;
}>();
defineEmits<{
  apply: [];
  reset: [];
  close: [];
  advanced: [];
  preset: [value: PayrollSummaryPreset];
}>();
const presets = ["today", "week", "month"] as const;
const advancedCount = computed(
  () =>
    Number(Boolean(props.draft.employee)) + Number(Boolean(props.draft.status)),
);
const { t } = useI18n();
</script>
