<template>
  <section aria-labelledby="sale-timeline-title" class="space-y-4">
    <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
      <div class="min-w-0 flex-1">
        <h3 id="sale-timeline-title" class="m-0 text-base-semibold">
          {{ t("saleDetail.timeline.title") }}
        </h3>
        <p class="mb-0 mt-1 text-sm text-ink-gray-5">
          {{ t("saleDetail.timeline.help") }}
        </p>
        <p class="mb-0 mt-1 text-xs text-ink-gray-5">
          {{ t("saleDetail.timezone") }}: {{ timezone }}
        </p>
      </div>
      <Select
        v-model="sort"
        :options="sortOptions"
        :aria-label="t('saleDetail.timeline.sort')"
        size="lg"
        variant="outline"
        class="w-full shrink-0 sm:w-40"
      >
        <template #prefix><ArrowDownUp :size="16" /></template>
      </Select>
    </div>
    <ol class="m-0 list-none p-0" :aria-label="t('saleDetail.timeline.title')">
      <li
        v-for="(event, index) in events"
        :key="event.id"
        class="relative flex gap-3 pb-5 last:pb-0 sm:gap-4"
      >
        <div class="relative flex w-8 shrink-0 justify-center">
          <span
            v-if="index < events.length - 1"
            aria-hidden="true"
            class="absolute bottom-[-1.25rem] left-1/2 top-8 w-px -translate-x-1/2 bg-outline-gray-1"
          />
          <span
            class="relative flex h-8 w-8 items-center justify-center rounded-full"
            :class="eventStyle[event.kind]"
            aria-hidden="true"
          >
            <component :is="eventIcon[event.kind]" :size="16" />
          </span>
        </div>
        <article
          class="min-w-0 flex-1 rounded-xl border border-outline-gray-1 bg-surface-white p-3 sm:p-4"
        >
          <div class="flex flex-wrap items-start justify-between gap-2">
            <div class="min-w-0">
              <h4 class="m-0 break-words text-base-semibold">
                {{ title(event) }}
              </h4>
              <div
                class="mt-1 flex flex-wrap gap-x-2 gap-y-1 text-xs text-ink-gray-5"
              >
                <time v-if="event.at" :datetime="isoTime(event.at)">{{
                  time(event.at)
                }}</time>
                <span v-else>{{ t("saleDetail.timeline.unknownTime") }}</span>
                <span v-if="event.actor" class="break-words"
                  >· {{ event.actor }}</span
                >
              </div>
            </div>
            <span
              v-if="event.amount != null"
              class="shrink-0 text-base-semibold tabular-nums"
              >{{ money(event.amount) }}</span
            >
            <Badge v-if="event.lines.length" :label="itemCount(event)" />
          </div>
          <p
            v-if="event.reason"
            class="mb-0 mt-3 whitespace-pre-wrap break-words text-sm text-ink-gray-7"
          >
            {{ event.reason }}
          </p>
          <ul
            v-if="event.lines.length"
            class="mb-0 mt-3 list-none divide-y divide-outline-gray-1 border-t border-outline-gray-1 p-0"
          >
            <li
              v-for="line in event.lines"
              :key="line.id"
              class="min-w-0 py-3 last:pb-0"
            >
              <div class="flex items-start justify-between gap-3">
                <div class="min-w-0">
                  <p
                    class="m-0 break-words text-sm font-medium"
                    :class="{
                      'line-through text-ink-gray-5':
                        line.status === 'void' || line.status === 'cancelled',
                    }"
                  >
                    {{ line.quantity }} × {{ line.product_name }}
                  </p>
                  <p
                    v-if="line.portion_name || line.product_code"
                    class="mb-0 mt-1 break-words text-xs text-ink-gray-5"
                  >
                    {{
                      [line.portion_name, line.product_code]
                        .filter(Boolean)
                        .join(" · ")
                    }}
                  </p>
                </div>
                <span
                  class="shrink-0 text-sm tabular-nums"
                  :class="{
                    'line-through text-ink-gray-5':
                      line.status === 'void' || line.status === 'cancelled',
                  }"
                  >{{ money(line.total_minor) }}</span
                >
              </div>
              <div class="mt-2 flex flex-wrap items-center gap-2">
                <Badge
                  :theme="lineTheme(line)"
                  :label="t('saleDetail.lineStatuses.' + line.status)"
                />
                <Badge
                  v-if="line.is_free"
                  theme="violet"
                  :label="t('saleDetail.complimentary')"
                />
              </div>
              <p
                v-if="line.modifiers.length"
                class="mb-0 mt-2 break-words text-xs text-ink-gray-6"
              >
                {{ modifiers(line) }}
              </p>
              <p
                v-if="line.note"
                class="mb-0 mt-2 whitespace-pre-wrap break-words text-sm text-ink-gray-6"
              >
                {{ line.note }}
              </p>
              <p
                v-if="line.void_reason"
                class="mb-0 mt-2 whitespace-pre-wrap break-words text-sm text-ink-red-4"
              >
                {{ line.void_reason }}
              </p>
            </li>
          </ul>
          <div
            v-if="event.payments.length"
            class="mt-3 border-t border-outline-gray-1 pt-3"
          >
            <p
              v-if="event.kind === 'reopened'"
              class="mb-2 mt-0 text-xs text-ink-gray-5"
            >
              {{ t("saleDetail.timeline.cancelledPayments") }}
            </p>
            <div
              v-for="payment in event.payments"
              :key="payment.id"
              class="flex justify-between gap-3 py-1 text-sm"
            >
              <span class="min-w-0 break-words"
                >{{ payment.payment_type_name }}
                <span class="text-xs text-ink-gray-5"
                  >·
                  {{
                    t("saleDetail.paymentEntries." + payment.entry_type)
                  }}</span
                ></span
              >
              <span
                class="shrink-0 tabular-nums"
                :class="{
                  'line-through text-ink-gray-5': event.kind === 'reopened',
                }"
                >{{ money(payment.amount_minor, payment.currency) }}</span
              >
            </div>
          </div>
        </article>
      </li>
    </ol>
  </section>
</template>
<script setup lang="ts">
import { Badge, Select } from "frappe-ui";
import {
  ArrowDownUp,
  CirclePlus,
  ClipboardList,
  FilePenLine,
  RotateCcw,
  CircleCheck,
  CircleX,
} from "lucide-vue-next";
import type { SaleDetail } from "../saleDetail";
import { useSaleTimeline } from "../composables/useSaleTimeline";
const props = defineProps<{ detail: SaleDetail; timezone: string }>();
const {
  t,
  sort,
  sortOptions,
  events,
  title,
  time,
  isoTime,
  money,
  lineTheme,
  itemCount,
  modifiers,
} = useSaleTimeline(props);
const eventIcon = {
  created: CirclePlus,
  order: ClipboardList,
  draft: FilePenLine,
  reopened: RotateCcw,
  closed: CircleCheck,
  cancelled: CircleX,
};
const eventStyle = {
  created: "bg-surface-gray-2 text-ink-gray-6",
  order: "bg-surface-blue-1 text-ink-blue-4",
  draft: "bg-surface-gray-2 text-ink-gray-5",
  reopened: "bg-surface-amber-1 text-ink-amber-4",
  closed: "bg-surface-green-1 text-ink-green-4",
  cancelled: "bg-surface-red-1 text-ink-red-4",
};
</script>
