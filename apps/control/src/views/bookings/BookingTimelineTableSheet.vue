<script setup lang="ts">
import { computed } from "vue";
import { BottomSheet } from "frappe-ui";
import { bookingTableSchedule } from "./bookingTableSchedule";
import BookingTableInfo from "./BookingTableInfo.vue";
import type { Workspace } from "./useBookings";
import type { HostBooking } from "../../../../../shared/bookingHost";

const props = defineProps<{
  w: Workspace;
  tableId: string;
  day: string;
  bookings: HostBooking[];
}>();
const emit = defineEmits<{ close: [] }>();
const table = computed(() => {
  const { w, day } = props;
  const row = w.resources.value.tables.find(
    (table) => table.id === props.tableId,
  );
  return (
    row &&
    bookingTableSchedule(
      row,
      props.bookings,
      new Date(w.anchor.value).toISOString(),
      w.timezone.value,
      day === w.today.value ? undefined : day,
    )
  );
});
const area = computed(
  () =>
    props.w.resources.value.groups.find(
      (group) => group.id === table.value?.groupId,
    )?.name || "",
);
function create() {
  if (props.w.tableCreationIssue.value) return;
  emit("close");
  props.w.edit({
    branchId: props.w.branch.value,
    tableId: props.tableId,
    arrivalDate: props.day,
  });
}
function openBill(id: string) {
  emit("close");
  props.w.openBill(id);
}
function open(id: string) {
  emit("close");
  void props.w.open(id);
}
</script>
<template>
  <BottomSheet
    v-if="table"
    :open="true"
    :title="table.label"
    @update:open="
      (v) => {
        if (!v) $emit('close');
      }
    "
  >
    <BookingTableInfo
      sheet
      :table="table"
      :area="area"
      :day="day"
      :live="day === w.today.value"
      :creation-issue="w.tableCreationIssue.value"
      @create="create"
      @open="open"
      @open-bill="openBill"
      @close="$emit('close')"
    />
  </BottomSheet>
</template>
