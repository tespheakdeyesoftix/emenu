<script setup lang="ts">
import { computed } from "vue";
import { Badge, BottomSheet, Button } from "frappe-ui";
import { ChevronRight } from "lucide-vue-next";
import type { HostBooking } from "../../../../../shared/bookingHost";
import ModalPanel from "../../components/ModalPanel.vue";
import { formatBusinessDate } from "../../utils/salesTable";
import { useBookingText } from "./bookingLabels";
import { useBookingColors } from "./useBookingColors";

const props = defineProps<{
  date: string;
  mobile: boolean;
  bookings: HostBooking[];
}>();
defineEmits<{ close: []; open: [id: string] }>();
const { t, status } = useBookingText();
const { bookingStatusThemes } = useBookingColors();
const title = computed(
  () => t("Bookings", "ការកក់") + " · " + formatBusinessDate(props.date),
);
</script>

<template>
  <component
    :is="mobile ? BottomSheet : ModalPanel"
    open
    :title="title"
    @close="$emit('close')"
    @update:open="
      (value: boolean) => {
        if (!value) $emit('close');
      }
    "
  >
    <ul
      class="grid max-h-[65dvh] gap-2 overflow-y-auto"
      :class="mobile ? 'px-4 pb-6' : 'p-1'"
    >
      <li v-for="booking in bookings" :key="booking.id">
        <Button
          variant="outline"
          class="booking-day-row !h-auto w-full !px-3 !py-2.5"
          @click="$emit('open', booking.id)"
          :aria-label="
            booking.arrivalTime +
            ' · ' +
            (booking.guestName || booking.guestPhone)
          "
        >
          <span
            class="grid min-w-0 grid-cols-[auto_minmax(0,1fr)_auto] items-center gap-2 text-left sm:gap-3"
          >
            <time
              class="rounded bg-surface-gray-2 px-2 py-1 text-xs font-semibold tabular-nums"
              >{{ booking.arrivalTime }}</time
            >
            <span class="grid min-w-0 gap-0.5">
              <strong class="truncate">{{
                booking.guestName || booking.guestPhone
              }}</strong>
              <span class="truncate text-xs text-ink-gray-6"
                >{{ booking.branchName }} · {{ booking.pax }}
                {{ t("guests", "នាក់") }}</span
              >
            </span>
            <span class="flex items-center gap-1.5">
              <Badge
                :label="status(booking.status)"
                :theme="bookingStatusThemes[booking.status]"
              />
              <ChevronRight :size="14" aria-hidden="true" />
            </span>
          </span>
        </Button>
      </li>
    </ul>
  </component>
</template>

<style scoped>
.booking-day-row :deep(> span) {
  min-width: 0;
  width: 100%;
}
</style>
