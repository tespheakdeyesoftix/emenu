<script setup lang="ts">
import { computed } from "vue";
import { Alert, Button, Select } from "frappe-ui";
import { Armchair, CalendarClock } from "lucide-vue-next";
import ModalPanel from "../../components/ModalPanel.vue";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../utils/salesTable";
import { useBookingText } from "./bookingLabels";
import type { BookingMove } from "./useBookingTimeline";

const props = defineProps<{
  move: BookingMove;
  tables: Map<string, string>;
  saving: boolean;
  error?: string;
  hideTables?: boolean;
  timezone: string;
  options: { value: string; label: string }[];
}>();
defineEmits<{ cancel: []; confirm: []; selectBoundary: [value: string] }>();
const { t } = useBookingText();
function formatEnd(at?: string | null) {
  return at
    ? formatSaleTimestamp(at, props.timezone)
    : t("No estimate", "មិនទាន់កំណត់");
}
const rows = computed(() =>
  [props.move.booking, props.move.proposed].map((row, index) => ({
    label: index ? t("To", "ទៅ") : t("From", "ពី"),
    when: formatBusinessDate(row.arrivalDate) + " · " + row.arrivalTime,
    until: formatEnd(
      index
        ? (props.move.proposed.estimateAt ?? props.move.booking.estimateAt)
        : props.move.booking.estimateAt,
    ),
    tables:
      [row.tableId, ...row.extraTables]
        .filter((id): id is string => !!id)
        .map((id) => props.tables.get(id) || id)
        .join(", ") || t("Unassigned", "មិនទាន់មានតុ"),
  })),
);
</script>
<template>
  <ModalPanel
    open
    :title="
      move.resize
        ? t('Change booking times?', 'កែម៉ោងកក់?')
        : t('Move booking?', 'ផ្លាស់ទីការកក់?')
    "
    :close-on-backdrop="!saving"
    @close="$emit('cancel')"
  >
    <p class="mb-3 font-semibold">
      {{ move.booking.guestName || move.booking.guestPhone }}
    </p>
    <Select
      v-if="move.resize"
      class="mb-3"
      size="lg"
      :disabled="saving"
      :options="options"
      :model-value="
        move.resize.boundary === null ? 'current' : String(move.resize.boundary)
      "
      :label="
        move.resize.edge === 'start'
          ? t('Arrival time', 'ម៉ោងមកដល់')
          : t('Estimated departure time', 'ម៉ោងចេញប៉ាន់ស្មាន')
      "
      @update:model-value="$emit('selectBoundary', String($event))"
    />
    <div class="grid gap-2 sm:grid-cols-2">
      <div
        v-for="(row, i) in rows"
        :key="row.label"
        class="grid gap-2 rounded-lg border p-3"
        :class="
          i
            ? 'border-outline-blue-2 bg-surface-blue-1'
            : 'border-outline-gray-2'
        "
      >
        <strong class="text-sm">{{ row.label }}</strong>
        <span class="flex items-center gap-2"
          ><CalendarClock :size="15" />{{ row.when }}</span
        >
        <span class="text-sm text-ink-gray-7"
          >{{ t("Est. departure", "ម៉ោងចេញប៉ាន់ស្មាន") }} · {{ row.until }}</span
        >
        <span v-if="!hideTables" class="flex items-center gap-2"
          ><Armchair :size="15" />{{ row.tables }}</span
        >
      </div>
    </div>
    <Alert v-if="error" class="mt-3" theme="red" :title="error" />
    <template #footer>
      <Button
        size="md"
        :disabled="saving"
        :label="t('Cancel', 'បោះបង់')"
        @click="$emit('cancel')"
      />
      <Button
        size="md"
        theme="blue"
        variant="solid"
        :loading="saving"
        :disabled="move.resize?.boundary === null"
        :label="
          move.resize
            ? t('Confirm change', 'បញ្ជាក់ការកែប្រែ')
            : t('Confirm move', 'បញ្ជាក់ការផ្លាស់ទី')
        "
        @click="$emit('confirm')"
      />
    </template>
  </ModalPanel>
</template>
