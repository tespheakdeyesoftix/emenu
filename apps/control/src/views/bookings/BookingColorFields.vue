<script setup lang="ts">
import { Badge, Button, Select } from "frappe-ui";
import {
  bookingColorChoices,
  resolveBookingColors,
  type BookingColors,
  type BookingColor,
} from "../../../../../shared/bookingAppearance";
import { hostStatuses } from "../../../../../shared/bookingHost";
import { useBookingText } from "./bookingLabels";
import { useTableStateLabel } from "./useBookingTablePlan";
const colors = defineModel<BookingColors>({ required: true });
defineProps<{ disabled: boolean }>();
const { t, status } = useBookingText(),
  tableLabel = useTableStateLabel();
const tableStates = ["available", "booked", "occupied"] as const;
const names: Record<BookingColor, [string, string]> = {
  blue: ["Blue", "ខៀវ"],
  green: ["Green", "បៃតង"],
  violet: ["Violet", "ស្វាយ"],
  amber: ["Amber", "លឿងទុំ"],
  red: ["Red", "ក្រហម"],
  gray: ["Gray", "ប្រផេះ"],
};
const options = () =>
  bookingColorChoices.map((value) => ({ value, label: t(...names[value]) }));
</script>
<template>
  <section class="settings-card">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h2>{{ t("Status colors", "ពណ៌ស្ថានភាព") }}</h2>
      <Button
        type="button"
        variant="ghost"
        :disabled="disabled"
        icon-left="lucide-rotate-ccw"
        :label="t('Reset colors', 'ស្ដារពណ៌ដើម')"
        @click="colors = resolveBookingColors()"
      />
    </div>
    <div class="grid gap-x-8 gap-y-5 md:grid-cols-2">
      <div>
        <h3>{{ t("Booking status", "ស្ថានភាពការកក់") }}</h3>
        <div v-for="s in hostStatuses" :key="s" class="color-row">
          <Badge :theme="colors.booking[s]" :label="status(s)" />
          <Select
            v-model="colors.booking[s]"
            :aria-label="status(s)"
            :options="options()"
            :disabled="disabled"
          />
        </div>
      </div>
      <div>
        <h3>{{ t("Table status", "ស្ថានភាពតុ") }}</h3>
        <div v-for="s in tableStates" :key="s" class="color-row">
          <Badge :theme="colors.table[s]" :label="tableLabel(s)" />
          <Select
            v-model="colors.table[s]"
            :aria-label="tableLabel(s)"
            :options="options()"
            :disabled="disabled"
          />
        </div>
      </div>
    </div>
  </section>
</template>
<style scoped>
.color-row {
  @apply flex items-center justify-between gap-3 border-b border-outline-gray-1 py-2;
}
</style>
