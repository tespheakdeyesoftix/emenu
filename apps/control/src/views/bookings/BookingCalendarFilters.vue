<script setup lang="ts">
import { computed, reactive } from "vue";
import { DatePicker, Select } from "frappe-ui";
import {
  hostStatuses,
  type HostStatus,
} from "../../../../../shared/bookingHost";
import { useBookingText } from "./bookingLabels";
import BookingFilterSheet from "./BookingFilterSheet.vue";
import type { Workspace } from "./useBookings";

const props = defineProps<{
  w: Workspace;
  mode: string;
  modes: { label: string; value: string }[];
  calendarDay: string;
  serviceDate: string;
}>();
const statusFilter = defineModel<HostStatus | "">("status", { required: true });
const area = defineModel<string>("area", { required: true });
const emit = defineEmits<{ period: [mode: string, date: string] }>();
const { t, status } = useBookingText();
const timeline = computed(() => props.w.tab.value === "timeline");
const draft = reactive({
  branch: "",
  date: "",
  mode: "Month",
  status: "" as HostStatus | "",
  area: "",
});
const statuses = computed(() =>
  timeline.value
    ? hostStatuses.filter((s) =>
        ["requested", "confirmed", "checked_in"].includes(s),
      )
    : hostStatuses,
);
const count = computed(
  () =>
    Number(!!statusFilter.value) +
    Number(!!area.value && timeline.value) +
    Number(
      !timeline.value &&
        !!props.w.filters.branchId &&
        props.w.branches.value.length > 1,
    ),
);
function reset() {
  Object.assign(draft, {
    branch: timeline.value ? props.w.branch.value : props.w.filters.branchId,
    date: timeline.value ? props.serviceDate : props.calendarDay,
    mode: props.mode,
    status: statusFilter.value,
    area: area.value,
  });
}
function apply() {
  const w = props.w;
  if (w.branches.value.length > 1) w.filters.branchId = draft.branch;
  statusFilter.value = draft.status;
  if (timeline.value) area.value = draft.area;
  emit("period", draft.mode, draft.date);
}
</script>
<template>
  <BookingFilterSheet
    :mobile="w.mobile.value"
    :title="t('Calendar filters', 'តម្រងប្រតិទិន')"
    :count="count"
    @show="reset"
    @apply="apply"
  >
    <DatePicker
      v-model="draft.date"
      :open-on-focus="false"
      size="lg"
      format="DD/MM/YYYY"
      variant="outline"
      :clearable="false"
      :label="t('Date', 'កាលបរិច្ឆេទ')"
    />
    <Select
      v-if="!timeline"
      v-model="draft.mode"
      size="lg"
      :label="t('Calendar view', 'ទិដ្ឋភាពប្រតិទិន')"
      :options="modes"
    />
    <Select
      v-if="w.branches.value.length > 1"
      :model-value="draft.branch"
      size="lg"
      :label="t('Branch', 'សាខា')"
      :options="[
        ...(timeline
          ? []
          : [{ value: '', label: t('All branches', 'គ្រប់សាខា') }]),
        ...w.branches.value.map((b) => ({ value: b.id, label: b.name })),
      ]"
      @update:model-value="
        draft.branch = String($event);
        draft.area = '';
      "
    />
    <Select
      v-if="timeline && w.resources.value.groups.length"
      v-model="draft.area"
      size="lg"
      :disabled="draft.branch !== w.branch.value"
      :label="t('Dining area', 'តំបន់តុ')"
      :options="[
        { value: '', label: t('All areas', 'គ្រប់តំបន់') },
        ...w.resources.value.groups.map((g) => ({
          value: g.id,
          label: g.name,
        })),
      ]"
    />
    <Select
      v-model="draft.status"
      size="lg"
      :label="t('Booking status', 'ស្ថានភាពការកក់')"
      :options="[
        { value: '', label: t('All statuses', 'គ្រប់ស្ថានភាព') },
        ...statuses.map((s) => ({ value: s, label: status(s) })),
      ]"
    />
  </BookingFilterSheet>
</template>
