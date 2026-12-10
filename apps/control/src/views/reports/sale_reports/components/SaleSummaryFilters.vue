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
      :class="
        !modal
          ? basicSelectFields.includes('branch_id')
            ? 'xl:grid-cols-[1fr_1fr_1.1fr_1.1fr_1.2fr]'
            : 'xl:grid-cols-4'
          : undefined
      "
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
        v-for="key in basicSelectFields"
        :key="key"
        v-model="draft[key]"
        :label="t('saleSummary.' + key)"
        :options="choices[key]"
        size="lg"
        variant="outline"
        class="min-w-0"
      />
      <Combobox
        :model-value="draft.customer_id || null"
        :label="t('saleSummary.customer_id')"
        :options="choices.customer_id"
        trigger="button"
        size="lg"
        variant="outline"
        :placeholder="t('saleSummary.all')"
        @update:model-value="draft.customer_id = String($event ?? '')"
      />
    </div>
    <div
      v-if="modal"
      id="summary-advanced"
      class="grid gap-4 border-t border-dashed border-slate-200 bg-slate-50/60 p-5 sm:grid-cols-2"
    >
      <Combobox
        v-for="key in ['working_day_id', 'shift_id'] as const"
        :key="key"
        :model-value="draft[key] || null"
        :label="t('saleSummary.' + key)"
        :options="choices[key]"
        trigger="button"
        size="lg"
        variant="outline"
        :placeholder="t('saleSummary.all')"
        @update:model-value="draft[key] = String($event ?? '')"
      />
      <Select
        v-for="key in advancedSelectFields"
        :key="key"
        v-model="draft[key]"
        :label="t('saleSummary.' + key)"
        :description="
          key === 'revenue_group'
            ? t('saleSummary.revenueGroupHint')
            : undefined
        "
        :options="choices[key]"
        size="lg"
        variant="outline"
        class="min-w-0"
      />
    </div>
    <p v-if="validation" role="alert" class="px-5 text-sm text-red-700">
      {{ validation }}
    </p>
    <div
      :class="{
        'sticky bottom-0 z-10 bg-white pb-[max(0.75rem,env(safe-area-inset-bottom))]':
          sheet,
      }"
      class="flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 px-5 py-3"
    >
      <div class="flex flex-wrap items-center gap-1">
        <Button
          v-for="key in ['today', 'week', 'month'] as const"
          :key="key"
          variant="ghost"
          size="sm"
          @click="$emit('preset', key)"
          >{{ t("saleSummary." + key) }}</Button
        >
        <span
          v-if="!modal"
          class="mx-2 hidden h-4 border-l border-slate-200 sm:block"
        />
        <Button
          variant="ghost"
          size="sm"
          v-if="!modal"
          id="summary-advanced-trigger"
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
          ><template #prefix><Play :size="13" /></template
          >{{ t("saleSummary.run") }}</Button
        >
      </div>
    </div>
  </form>
</template>
<script setup lang="ts">
import Combobox from "../../../../components/DebouncedCombobox.vue";
import { useI18n } from "vue-i18n";
import { Badge, Button, DatePicker, Select } from "frappe-ui";
import { Play, SlidersHorizontal } from "lucide-vue-next";
import type { SaleSummaryFilters } from "../../../../../../../shared/saleSummaryReport";
defineProps<{
  draft: SaleSummaryFilters;
  choices: Record<string, { value: string; label: string }[]>;
  advancedCount: number;
  advancedSelectFields: readonly (keyof SaleSummaryFilters)[];
  basicSelectFields: readonly ("branch_id" | "profile_id")[];
  loading: boolean;
  validation: string;
  sheet?: boolean;
  modal?: boolean;
}>();
defineEmits<{
  advanced: [];
  apply: [];
  reset: [];
  close: [];
  preset: [value: "today" | "week" | "month"];
}>();
const { t } = useI18n();
</script>
