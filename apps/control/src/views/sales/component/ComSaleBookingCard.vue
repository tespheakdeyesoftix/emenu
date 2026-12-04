<script setup lang="ts">
import { Badge, Button } from "frappe-ui";
import { CalendarClock, Users } from "lucide-vue-next";
import type { SaleBookingState } from "../composables/useSaleBooking";
defineProps<{ b: SaleBookingState }>();
</script>
<template>
  <section
    v-if="b.summary.value"
    class="rounded-xl border border-outline-gray-2 bg-surface-base p-4"
    :aria-label="b.t('Booking', 'ការកក់')"
  >
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div class="flex min-w-0 items-start gap-3">
        <span
          class="grid size-10 shrink-0 place-items-center rounded-xl bg-surface-gray-2"
          ><CalendarClock :size="20" aria-hidden="true"
        /></span>
        <div class="min-w-0">
          <div class="flex flex-wrap items-center gap-2">
            <h3 class="m-0 text-base-semibold">
              {{ b.t("Booking", "ការកក់") }}
            </h3>
            <Badge
              :theme="b.summaryTheme.value"
              :label="b.summaryStatus.value"
            />
          </div>
          <p class="mb-0 mt-1 break-words font-mono text-sm text-ink-gray-5">
            {{ b.summary.value.id }}
          </p>
          <div
            class="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm text-ink-gray-6"
          >
            <span>{{ b.summaryDate.value }}</span><span
              class="inline-flex items-center gap-1"
              ><Users :size="14" aria-hidden="true" />{{ b.summary.value.pax }}
              {{ b.t("guests", "ភ្ញៀវ") }}</span
            >
          </div>
        </div>
      </div>
      <Button
        v-if="b.canView.value"
        variant="outline"
        icon-right="lucide-arrow-up-right"
        aria-haspopup="dialog"
        :aria-expanded="b.open.value"
        @click="b.show"
        >{{ b.t("View booking", "មើលការកក់") }}</Button
      >
    </div>
  </section>
</template>
