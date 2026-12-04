<script setup lang="ts">
import { nextTick, reactive } from "vue";
import { Select, DatePicker } from "frappe-ui";
import BookingFilterSheet from "./BookingFilterSheet.vue";
import { useBookingText } from "./bookingLabels";
import { useTableStateLabel } from "./useBookingTablePlan";
import type { TableState } from "./bookingTableSchedule";
import type { Workspace } from "./useBookings";
const props = defineProps<{
  w: Workspace;
  areas: { id: string; name: string }[];
  allAreas: string;
  view: string;
}>();
const group = defineModel<string>("group", { required: true });
const filter = defineModel<TableState | "">("filter", { required: true });
const draft = reactive({
  branch: "",
  date: "",
  area: "",
  state: "" as TableState | "",
});
const { t } = useBookingText();
const stateLabel = useTableStateLabel();
const states: TableState[] = ["available", "booked", "occupied"];
function reset() {
  Object.assign(draft, {
    branch: props.w.branch.value,
    date: props.w.planDate.value,
    area: group.value,
    state: filter.value,
  });
}
async function apply() {
  const w = props.w;
  if (draft.branch !== w.branch.value) {
    w.filters.branchId = draft.branch;
    await nextTick();
  }
  w.planDate.value = draft.date;
  group.value = draft.area;
  filter.value =
    draft.date !== w.today.value && draft.state === "occupied"
      ? ""
      : draft.state;
}
</script>
<template>
  <BookingFilterSheet
    mobile
    :title="t('Table plan filters', 'តម្រងប្លង់តុ')"
    :count="Number(!!filter) + Number(group !== allAreas && view === 'grid')"
    :invalid="!draft.date || draft.date < w.today.value"
    @show="reset"
    @apply="apply"
  >
    <DatePicker
      v-model="draft.date"
      :open-on-focus="false"
      size="lg"
      format="DD/MM/YYYY"
      :clearable="false"
      :min="w.today.value"
      :label="t('Plan date', 'កាលបរិច្ឆេទប្លង់')"
    />
    <Select
      v-if="w.branches.value.length > 1"
      :model-value="draft.branch"
      size="lg"
      :label="t('Branch', 'សាខា')"
      :options="w.branches.value.map((b) => ({ value: b.id, label: b.name }))"
      @update:model-value="
        draft.branch = String($event);
        draft.area = allAreas;
      "
    />
    <Select
      v-if="areas.length"
      v-model="draft.area"
      size="lg"
      :disabled="draft.branch !== w.branch.value"
      :label="t('Dining area', 'តំបន់តុ')"
      :options="[
        ...(view === 'grid'
          ? [{ value: allAreas, label: t('All areas', 'គ្រប់តំបន់') }]
          : []),
        ...areas.map((a) => ({ value: a.id, label: a.name })),
      ]"
    />
    <Select
      v-model="draft.state"
      size="lg"
      :label="t('Availability', 'ស្ថានភាពតុ')"
      :options="[
        { value: '', label: t('All tables', 'តុទាំងអស់') },
        ...states
          .filter((s) => s !== 'occupied' || draft.date === w.today.value)
          .map((s) => ({ value: s, label: stateLabel(s) })),
      ]"
    />
  </BookingFilterSheet>
</template>
