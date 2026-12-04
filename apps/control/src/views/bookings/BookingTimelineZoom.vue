<script setup lang="ts">
import { Button } from "frappe-ui";
import { useBookingText } from "./bookingLabels";
import type { useBookingTimeline } from "./useBookingTimeline";

const { timeline, blocked } = defineProps<{
  timeline: Pick<
    ReturnType<typeof useBookingTimeline>,
    "zoomInterval" | "zoomInStep" | "zoomOutStep" | "queueZoom"
  >;
  blocked: boolean;
}>();
const { t } = useBookingText();
const { zoomInterval, zoomInStep, zoomOutStep } = timeline;
function choose(step: typeof zoomInStep.value) {
  if (step && !blocked) timeline.queueZoom(step);
}
</script>

<template>
  <div
    role="group"
    :aria-label="t('Timeline zoom', 'ពង្រីក ឬបង្រួមកាលវិភាគ')"
    class="flex shrink-0 items-center gap-1 rounded-4 border border-outline-gray-2 p-0.5"
  >
    <Button
      type="button"
      size="md"
      variant="ghost"
      icon="lucide-minus"
      :aria-label="t('Zoom out', 'បង្រួម')"
      :tooltip="t('Zoom out', 'បង្រួម')"
      :disabled="!zoomOutStep || blocked"
      @click="choose(zoomOutStep)"
    />
    <span
      aria-live="polite"
      class="min-w-14 whitespace-nowrap text-center text-xs tabular-nums text-ink-gray-7"
      >{{ zoomInterval }} {{ t("min", "នាទី") }}</span
    >
    <Button
      type="button"
      size="md"
      variant="ghost"
      icon="lucide-plus"
      :aria-label="t('Zoom in', 'ពង្រីក')"
      :tooltip="t('Zoom in', 'ពង្រីក')"
      :disabled="!zoomInStep || blocked"
      @click="choose(zoomInStep)"
    />
  </div>
</template>
