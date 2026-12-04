<script setup lang="ts">
import { computed } from "vue";
import { Alert, Button, Dropdown, LoadingText, Select } from "frappe-ui";
import { RefreshCw } from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import DateFilter from "../../components/DateFilter.vue";
import SaleReportKpis from "../reports/sale_reports/components/SaleReportKpis.vue";
import BookingFilterSheet from "./BookingFilterSheet.vue";
import BookingReportTable from "./BookingReportTable.vue";
import { useBookingReports } from "./useBookingReports";
import type { Workspace } from "./useBookings";
const { w } = defineProps<{ w: Workspace }>();
const r = useBookingReports(w),
  { t } = r;
const branchOptions = computed(() => [
  { value: "", label: t("All branches", "គ្រប់សាខា") },
  ...w.branches.value.map((b) => ({ value: b.id, label: b.name })),
]);
const actions = computed(() => [
  {
    label: t("Export to Excel", "នាំចេញជា Excel"),
    icon: "lucide-file-spreadsheet",
    disabled: w.busy.value || !!w.error.value || r.exporting.value,
    onClick: () => r.download("xlsx"),
  },
  {
    label: t("Export to CSV", "នាំចេញជា CSV"),
    icon: "lucide-download",
    disabled: w.busy.value || !!w.error.value || r.exporting.value,
    onClick: () => r.download("csv"),
  },
]);
</script>
<template>
  <PageHeader :title="r.reportTitle.value">
    <Button
      variant="outline"
      size="lg"
      icon="lucide-printer"
      :aria-label="t('Print report', 'បោះពុម្ពរបាយការណ៍')"
      :title="t('Print report', 'បោះពុម្ពរបាយការណ៍')"
      :loading="r.printing.value"
      :disabled="w.busy.value || !!w.error.value"
      @click="r.print"
    />
    <Button
      variant="outline"
      size="lg"
      :aria-label="t('Refresh', 'ផ្ទុកឡើងវិញ')"
      :loading="w.busy.value"
      @click="w.version.value++"
    >
      <template #prefix><RefreshCw :size="15" /></template
      ><span class="hidden sm:inline">{{ t("Refresh", "ផ្ទុកឡើងវិញ") }}</span>
    </Button>
    <Dropdown :options="actions" align="end"
      ><template #trigger>
        <Button
          variant="outline"
          size="lg"
          icon="lucide-ellipsis"
          :loading="r.exporting.value"
          :aria-label="t('More actions', 'សកម្មភាពបន្ថែម')"
        /> </template
    ></Dropdown>
  </PageHeader>
  <div class="min-w-0 space-y-5 pb-8">
    <div
      v-if="w.mobile.value"
      class="flex items-center justify-between gap-3 rounded-2xl border border-slate-200 bg-white p-3"
    >
      <span class="text-xs text-slate-500">{{ r.dateScope.value }}</span>
      <BookingFilterSheet
        mobile
        :title="t('Report filters', 'តម្រងរបាយការណ៍')"
        :invalid="!!r.validation.value || w.busy.value"
        @show="r.resetDraft"
        @apply="r.apply"
      >
        <DateFilter v-model="r.draft.from" :label="t('From', 'ចាប់ពី')" />
        <DateFilter v-model="r.draft.to" :label="t('To', 'ដល់')" />
        <Select
          v-if="w.branches.value.length > 1"
          v-model="r.draft.branchId"
          size="lg"
          variant="outline"
          :label="t('Branch', 'សាខា')"
          :options="branchOptions"
        />
        <p v-if="r.validation.value" role="alert" class="text-sm text-red-700">
          {{ r.validation.value }}
        </p>
      </BookingFilterSheet>
    </div>
    <form
      v-else
      class="rounded-2xl border border-slate-200 bg-white shadow-sm"
      @submit.prevent="r.apply"
    >
      <div
        class="grid gap-4 p-5 sm:grid-cols-2"
        :class="{ 'lg:grid-cols-3': w.branches.value.length > 1 }"
      >
        <DateFilter v-model="r.draft.from" :label="t('From', 'ចាប់ពី')" />
        <DateFilter v-model="r.draft.to" :label="t('To', 'ដល់')" />
        <Select
          v-if="w.branches.value.length > 1"
          v-model="r.draft.branchId"
          size="lg"
          variant="outline"
          :label="t('Branch', 'សាខា')"
          :options="branchOptions"
        />
      </div>
      <p
        v-if="r.validation.value"
        role="alert"
        class="px-5 pb-3 text-sm text-red-700"
      >
        {{ r.validation.value }}
      </p>
      <div
        class="flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 px-5 py-3"
      >
        <div class="flex flex-wrap gap-1">
          <Button
            variant="ghost"
            :disabled="w.busy.value"
            @click="r.preset('today')"
            >{{ t("Today", "ថ្ងៃនេះ") }}</Button
          >
          <Button
            variant="ghost"
            :disabled="w.busy.value"
            @click="r.preset('week')"
            >{{ t("Last 7 days", "៧ ថ្ងៃចុងក្រោយ") }}</Button
          >
          <Button
            variant="ghost"
            :disabled="w.busy.value"
            @click="r.preset('month')"
            >{{ t("This month", "ខែនេះ") }}</Button
          >
        </div>
        <div class="flex gap-2">
          <Button variant="outline" :disabled="w.busy.value" @click="r.reset">{{
            t("Reset", "កំណត់ឡើងវិញ")
          }}</Button>
          <Button
            type="submit"
            variant="solid"
            theme="green"
            :disabled="!!r.validation.value || w.busy.value"
            >{{ t("Apply filters", "អនុវត្តតម្រង") }}</Button
          >
        </div>
      </div>
    </form>
    <Alert v-if="w.error.value" theme="red" :title="w.error.value" />
    <Alert
      v-if="r.outputError.value"
      theme="red"
      :title="r.outputError.value"
    />
    <Alert
      v-if="w.reportRows.value.some((row) => row.tableConflict)"
      theme="amber"
      :title="
        t(
          'Overlapping table assignments need review. Open the affected bookings in the list or timeline.',
          'សូមពិនិត្យការកក់តុដែលត្រួតគ្នា។',
        )
      "
    />
    <LoadingText
      v-if="w.busy.value"
      :text="t('Loading report…', 'កំពុងផ្ទុករបាយការណ៍…')"
    />
    <div
      v-if="!w.mobile.value || r.updatedAt.value"
      class="flex flex-wrap items-center justify-between gap-2 text-xs text-slate-500"
    >
      <span v-if="!w.mobile.value">{{ r.dateScope.value }}</span><span
        v-if="r.updatedAt.value"
        >{{ t("Updated", "បានធ្វើបច្ចុប្បន្នភាព") }} {{ r.updatedAt.value }}</span
      >
    </div>
    <SaleReportKpis :metrics="r.metrics.value" compact />
    <BookingReportTable
      :r="r"
      :busy="w.busy.value"
      @expand="r.expanded.value = true"
    />
  </div>
  <ModalPanel
    :open="r.expanded.value"
    :title="r.title.value"
    size="wide"
    fullscreen
    @close="r.expanded.value = false"
  >
    <BookingReportTable :r="r" :busy="w.busy.value" expanded />
  </ModalPanel>
</template>
