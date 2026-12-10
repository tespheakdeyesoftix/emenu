<template>
  <section class="rounded-lg border border-outline-gray-1 bg-surface-gray-1/50">
    <div class="flex min-w-0 items-center gap-3 px-3 py-2">
      <Button
        type="button"
        variant="ghost"
        :aria-expanded="detailsOpen"
        aria-controls="sale-more-details"
        @click="detailsOpen = !detailsOpen"
      >
        <template #prefix><SlidersHorizontal :size="14" /></template>
        {{ t(detailsOpen ? "saleForm.hideDetails" : "saleForm.moreDetails") }}
        <template #suffix
          ><ChevronUp v-if="detailsOpen" :size="14" /><ChevronDown
            v-else
            :size="14"
        /></template>
      </Button>
      <span
        v-if="!detailsOpen"
        class="min-w-0 truncate text-xs text-ink-gray-5"
        :title="detailsSummary"
        >{{ detailsSummary }}</span
      >
      <LoadingText
        v-if="contextLoading"
        :text="t('common.loading')"
        class="ml-auto text-xs"
      />
    </div>
    <div
      v-show="detailsOpen"
      id="sale-more-details"
      class="space-y-5 border-t border-outline-gray-1 p-4"
    >
      <div class="grid items-start gap-4 sm:grid-cols-2 lg:grid-cols-3">
        <h4
          class="m-0 text-sm font-medium text-ink-gray-7 sm:col-span-2 lg:col-span-3"
        >
          {{ t("saleForm.documentDetails") }}
        </h4>
        <Select
          v-model="draft.documentSeriesId"
          :options="documentSeriesChoices"
          :label="t('saleForm.documentSeries')"
          variant="outline"
          size="md"
          :disabled="disabled"
        />
        <TextInput
          v-model="draft.documentNumber"
          :label="t('saleForm.documentNumber')"
          :placeholder="t('saleForm.automaticNumber')"
          :description="t('saleForm.manualNumberHelp')"
          variant="outline"
          size="md"
          :maxlength="120"
          :disabled="disabled"
        />
      </div>
      <div
        class="grid items-start gap-4 border-t border-outline-gray-1 pt-4 sm:grid-cols-2 lg:grid-cols-3"
      >
        <h4
          class="m-0 text-sm font-medium text-ink-gray-7 sm:col-span-2 lg:col-span-3"
        >
          {{ t("saleForm.serviceDetails") }}
        </h4>
        <Select
          v-model="draft.saleType"
          :options="saleTypeChoices"
          :label="t('saleTypes.saleType')"
          variant="outline"
          size="md"
          :disabled="disabled"
        />
        <Combobox
          v-if="context?.tables.length"
          v-model="draft.tableId"
          :options="tableChoices"
          :label="t('pages.orders.table')"
          :placeholder="t('saleForm.noTable')"
          variant="outline"
          size="md"
          :disabled="disabled"
        />
        <TextInput
          v-if="context?.tables.length"
          v-model="draft.guests"
          type="number"
          min="1"
          max="1000"
          step="1"
          :label="t('sales.columns.guests')"
          variant="outline"
          size="md"
          :disabled="disabled"
        />
        <Select
          v-if="draft.saleType === 'delivery'"
          v-model="draft.deliveryCompany"
          :options="companyChoices"
          :label="t('sales.columns.deliveryCompany')"
          variant="outline"
          size="md"
          :disabled="disabled"
        />
      </div>
      <div
        v-if="
          profileChoices.length > 1 ||
          workingDayChoices.length > 1 ||
          shiftChoices.length > 1
        "
        class="grid items-start gap-4 border-t border-outline-gray-1 pt-4 sm:grid-cols-2 lg:grid-cols-3"
      >
        <h4
          class="m-0 text-sm font-medium text-ink-gray-7 sm:col-span-2 lg:col-span-3"
        >
          {{ t("saleForm.registerDetails") }}
        </h4>
        <Select
          v-if="profileChoices.length > 1"
          :model-value="draft.profileId"
          :options="profileChoices"
          :label="t('saleForm.optionalProfile')"
          variant="outline"
          size="md"
          :disabled="disabled"
          @update:model-value="changeProfile(String($event || ''))"
        />
        <Select
          v-if="workingDayChoices.length > 1"
          :model-value="draft.workingDayId"
          :options="workingDayChoices"
          :label="t('saleForm.optionalWorkingDay')"
          variant="outline"
          size="md"
          :disabled="disabled"
          @update:model-value="changeWorkingDay(String($event || ''))"
        />
        <Select
          v-if="shiftChoices.length > 1"
          :model-value="draft.shiftId"
          :options="shiftChoices"
          :label="t('saleForm.optionalShift')"
          variant="outline"
          size="md"
          :disabled="disabled"
          @update:model-value="changeShift(String($event || ''))"
        />
      </div>
    </div>
  </section>
</template>
<script setup lang="ts">
import Combobox from "../../../../components/DebouncedCombobox.vue";
import { Button, LoadingText, Select, TextInput } from "frappe-ui";
import { ChevronDown, ChevronUp, SlidersHorizontal } from "lucide-vue-next";
import { useSaleFormContext } from "../../composables/useSaleForm";
const {
  t,
  draft,
  context,
  documentSeriesChoices,
  disabled,
  contextLoading,
  detailsOpen,
  detailsSummary,
  profileChoices,
  tableChoices,
  saleTypeChoices,
  companyChoices,
  workingDayChoices,
  shiftChoices,
  changeProfile,
  changeWorkingDay,
  changeShift,
} = useSaleFormContext();
</script>
