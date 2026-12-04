<script setup lang="ts">
import { Armchair, Clock3 } from "lucide-vue-next";
import { useBookingText } from "./bookingLabels";
import type { BookingTimeRange } from "./bookingTimelineRange";

defineProps<{
  range: BookingTimeRange;
  point: { x: number; y: number };
  table?: string;
  error?: string;
}>();
const { t } = useBookingText();
</script>

<template>
  <Teleport to="body">
    <div
      class="range-preview-position"
      :class="{ above: point.y > (error ? 108 : 88) }"
      :style="{
        '--offset': Math.max(0, point.x - 36) + 'px',
        top:
          (point.y > (error ? 108 : 88) ? point.y - 18 : point.y + 20) + 'px',
      }"
    >
      <div
        class="range-preview"
        role="status"
        aria-live="polite"
        aria-atomic="true"
      >
        <span v-if="table" class="preview-table"
          ><Armchair :size="13" aria-hidden="true" /><strong>{{
            table
          }}</strong></span
        >
        <span class="preview-times">
          <Clock3 :size="14" aria-hidden="true" />
          <span
            ><span class="sr-only">{{ t("Arrival time", "ម៉ោងមកដល់") }} </span
            >{{ range.arrival }}</span
          >
          <span aria-hidden="true" class="range-arrow">→</span>
          <span
            ><span class="sr-only"
              >{{ t("Estimated departure time", "ម៉ោងចេញប៉ាន់ស្មាន") }} </span
            >{{ range.departure || t("No estimate", "មិនទាន់កំណត់")
            }}<small v-if="range.departureDate">
              · {{ range.departureDate }}</small
            ></span
          >
        </span>
        <small v-if="error" class="preview-error">{{ error }}</small>
      </div>
    </div>
  </Teleport>
</template>

<style scoped>
.range-preview-position {
  position: fixed;
  inset-inline: 8px;
  z-index: 100;
  display: flex;
  pointer-events: none;
}
.range-preview-position.above {
  transform: translateY(-100%);
}
.range-preview-position::before {
  content: "";
  flex: 0 1 var(--offset);
}
.range-preview {
  display: inline-grid;
  min-width: 0;
  flex: 0 0 auto;
  align-items: center;
  gap: 6px;
  max-width: 100%;
  padding: 7px 11px;
  border-radius: 8px;
  background: #1d2937;
  color: white;
  box-shadow: 0 3px 12px #0f172a33;
  font-weight: 600;
  font-size: 14px;
  font-variant-numeric: tabular-nums;
  line-height: 1.35;
}
.preview-times,
.preview-table {
  display: flex;
  align-items: center;
  gap: 6px;
}
.preview-table {
  max-width: min(16rem, 75vw);
  color: #e1eaf4;
  font-size: 12px;
}
.preview-table strong {
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
}
.preview-table svg {
  flex: none;
}
.preview-error {
  color: #ffcecb;
  white-space: normal;
  max-width: min(16rem, 75vw);
}
.range-arrow,
.range-preview svg {
  color: #cbd5e1;
}
.range-preview small {
  font-size: 12px;
}
</style>
