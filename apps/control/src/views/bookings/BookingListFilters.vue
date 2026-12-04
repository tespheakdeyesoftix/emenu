<script setup lang="ts">
import { formatBusinessDate } from "../../utils/salesTable";
import { computed, ref } from "vue";
import {
  Badge,
  BottomSheet,
  Button,
  DateRangePicker,
  Select,
  TextInput,
  type DateRangeValue,
} from "frappe-ui";
import {
  CalendarDays,
  RotateCcw,
  Search,
  SlidersHorizontal,
} from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../components/ModalPanel.vue";
import DateFilter from "../../components/DateFilter.vue";
import { hostStatuses } from "../../../../../shared/bookingHost";
import { useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";
const { w } = defineProps<{ w: Workspace }>();
const { t } = useI18n();
const { t: label, status } = useBookingText();
const filters = w.filters;
const selectFields = computed(() =>
  [
    {
      key: "branchId" as const,
      label: label("Branch", "សាខា"),
      options: [
        { value: "", label: label("All branches", "គ្រប់សាខា") },
        ...w.branches.value.map((b) => ({ value: b.id, label: b.name })),
      ],
    },
    {
      key: "status" as const,
      label: label("Status", "ស្ថានភាព"),
      options: [
        { value: "", label: label("All statuses", "គ្រប់ស្ថានភាព") },
        ...hostStatuses.map((s) => ({ value: s, label: status(s) })),
      ],
    },
    {
      key: "assigned" as const,
      label: label("Tables", "តុ"),
      options: [
        { value: "", label: label("All tables", "គ្រប់តុ") },
        { value: "yes", label: label("Assigned", "មានតុ") },
        { value: "no", label: label("Unassigned", "មិនទាន់មានតុ") },
      ],
    },
    {
      key: "source" as const,
      label: label("Source", "ប្រភព"),
      options: [
        { value: "", label: label("All sources", "គ្រប់ប្រភព") },
        { value: "guest", label: label("Guest", "ភ្ញៀវ") },
        { value: "staff", label: label("Staff", "បុគ្គលិក") },
      ],
    },
  ].filter((field) => field.key !== "branchId" || w.branches.value.length > 1),
);
const dateRange = computed<DateRangeValue>({
  get: (): DateRangeValue =>
    filters.from && filters.to ? [filters.from, filters.to] : [],
  set: (v: DateRangeValue) => {
    filters.from = v[0] ?? "";
    filters.to = v[1] ?? "";
  },
});
const dateLabel = computed(() =>
  filters.from && !filters.to
    ? label("From", "ចាប់ពី") + " " + formatBusinessDate(filters.from)
    : filters.to && !filters.from
      ? label("To", "ដល់") + " " + formatBusinessDate(filters.to)
      : label("Arrival date", "ថ្ងៃមកដល់"),
);
const hasFilters = computed(() => Object.values(filters).some(Boolean));
const count = computed(
  () =>
    selectFields.value.filter((field) => filters[field.key]).length +
    Number(Boolean(filters.from || filters.to)) +
    Number(Boolean(filters.metric)),
);
function clear() {
  Object.assign(filters, {
    search: "",
    branchId: "",
    status: "",
    assigned: "",
    source: "",
    from: "",
    to: "",
    metric: "",
  });
}
const open = ref(false);
const draft = ref({ ...filters });
const mobile = w.mobile;
function show() {
  draft.value = { ...filters };
  open.value = true;
}
function apply() {
  const { branchId, status, from, to, assigned, source } = draft.value;
  Object.assign(filters, { branchId, status, from, to, assigned, source });
  open.value = false;
}
</script>
<template>
  <section
    class="booking-filter-card card p-4 sm:p-5"
    :aria-label="label('Booking filters', 'តម្រងការកក់')"
  >
    <div class="flex min-w-0 flex-nowrap items-center gap-2.5">
      <div class="min-w-0 max-w-[14rem] flex-1">
        <TextInput
          v-model="filters.search"
          type="search"
          size="lg"
          variant="outline"
          class="w-full min-w-0"
          :aria-label="t('common.search')"
          :placeholder="label('Name, phone or reference', 'ឈ្មោះ ទូរសព្ទ ឬលេខកក់')"
          ><template #prefix><Search :size="16" /></template
        ></TextInput>
      </div>
      <div v-if="!mobile" class="booking-date w-48 shrink-0">
        <DateRangePicker
          v-model="dateRange"
          :open-on-focus="false"
          size="lg"
          variant="outline"
          format="DD/MM/YYYY"
          align="start"
          class="w-full"
          :aria-label="label('Arrival date range', 'ចន្លោះថ្ងៃមកដល់')"
          :placeholder="dateLabel"
          ><template #prefix><CalendarDays :size="16" /></template
          ><template #actions="{ fromDate, clear: clearDate }"
            ><Button
              variant="ghost"
              :label="t('common.clear')"
              :disabled="!fromDate"
              @click="clearDate" /></template
        ></DateRangePicker>
      </div>
      <div
        v-for="field in selectFields"
        :key="field.key"
        :class="'booking-' + field.key"
        class="w-36 shrink-0"
      >
        <Select
          v-model="filters[field.key]"
          size="lg"
          variant="outline"
          :aria-label="field.label"
          :options="field.options"
          class="w-full"
        />
      </div>
      <div class="ml-auto flex shrink-0 items-center gap-2.5">
        <Button
          size="lg"
          variant="subtle"
          aria-haspopup="dialog"
          :aria-expanded="open"
          :aria-label="t('sales.advancedFilters')"
          :title="t('sales.advancedFilters')"
          @click="show"
          ><template #prefix><SlidersHorizontal :size="16" /></template
          ><span :class="{ 'booking-filter-action': !mobile }">{{
            mobile ? label("Filters", "តម្រង") : t("sales.advancedFilters")
          }}</span
          ><Badge v-if="count" theme="blue" :label="String(count)"
        /></Button>
        <Button
          size="lg"
          variant="ghost"
          :disabled="!hasFilters"
          :aria-label="t('pages.orders.clearFilters')"
          :title="t('pages.orders.clearFilters')"
          @click="clear"
          ><template #prefix><RotateCcw :size="15" /></template
          ><span class="booking-filter-action">{{
            t("pages.orders.clearFilters")
          }}</span></Button
        >
      </div>
    </div>
  </section>
  <component
    :is="mobile ? BottomSheet : ModalPanel"
    :open="open"
    :title="t('sales.advancedFilters')"
    @update:open="open = $event"
    @close="open = false"
  >
    <form
      data-no-sheet-drag
      :class="mobile ? 'px-5 pb-5' : ''"
      @submit.prevent="apply"
    >
      <div class="grid gap-4 sm:grid-cols-2">
        <DateFilter
          v-model="draft.from"
          :label="label('From', 'ចាប់ពី')"
        /><DateFilter v-model="draft.to" :label="label('To', 'ដល់')" />
        <Select
          v-for="field in selectFields"
          :key="field.key"
          v-model="draft[field.key]"
          size="lg"
          variant="outline"
          :label="field.label"
          :options="field.options"
        />
      </div>
      <div
        :class="
          mobile
            ? 'sticky bottom-0 mt-4 grid grid-cols-2 gap-2 border-t border-outline-gray-1 bg-surface-base py-3'
            : 'mt-5 flex justify-end gap-2'
        "
      >
        <Button type="button" variant="subtle" @click="open = false">{{
          t("common.cancel")
        }}</Button><Button
          type="submit"
          variant="solid"
          :disabled="!!draft.from && !!draft.to && draft.to < draft.from"
          >{{ t("pages.reports.apply") }}</Button
        >
      </div>
    </form></component
  >
</template>
<style scoped>
.booking-filter-card {
  container-type: inline-size;
}
@container (max-width:1290px) {
  .booking-source {
    display: none;
  }
}
@container (max-width:1140px) {
  .booking-assigned {
    display: none;
  }
}
@container (max-width:990px) {
  .booking-status {
    display: none;
  }
}
@container (max-width:830px) {
  .booking-branchId {
    display: none;
  }
}
@container (max-width:640px) {
  .booking-filter-action {
    display: none;
  }
}
@container (max-width:470px) {
  .booking-date {
    display: none;
  }
}
</style>
