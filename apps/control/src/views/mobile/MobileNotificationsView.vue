<template>
  <MobileWorkspaceHeader :title="t('mobileWorkspace.notifications')">
    <template #suffix>
      <Button
        v-if="branchId"
        variant="ghost"
        size="lg"
        icon="lucide-refresh-cw"
        :aria-label="t('pages.orders.refresh')"
        :title="t('pages.orders.refresh')"
        :disabled="loading"
        @click="retry"
      />
    </template>
  </MobileWorkspaceHeader>
  <div class="mx-auto max-w-xl space-y-4 pb-2">
    <Alert
      v-if="failed"
      theme="red"
      :title="t('mobileWorkspace.homeFailed')"
      :primary-action="{ label: t('common.tryAgain'), onClick: retry }"
    />
    <p v-if="!branchId" class="m-0 text-sm text-ink-gray-6">
      {{ t("mobileWorkspace.noBranch") }}
    </p>
    <LoadingText
      v-else-if="loading && !summary?.activity"
      :text="t('common.loading')"
      role="status"
    />
    <template v-else-if="summary">
      <p v-if="!groups.length" class="m-0 text-sm text-ink-gray-6">
        {{ t("mobileWorkspace.noActivityAccess") }}
      </p>
      <template v-else>
        <div
          role="group"
          :aria-label="t('mobileWorkspace.activityFilter')"
          class="grid grid-cols-2 gap-2"
        >
          <Button
            v-for="filter in filters"
            :key="filter.id"
            :variant="selection === filter.id ? 'solid' : 'outline'"
            size="lg"
            :aria-pressed="selection === filter.id"
            class="!h-auto !min-h-11 !justify-start !rounded-xl !px-3 !py-1.5 text-start [&>span.truncate]:min-w-0 [&>span.truncate]:flex-1 [&>span.truncate]:whitespace-normal"
            @click="selected = filter.id"
          >
            <span class="break-words text-sm font-medium">{{ filter.label }}</span>
            <template #suffix>
              <span
                class="rounded-full px-2 py-0.5 text-xs font-semibold tabular-nums"
                :class="selection === filter.id ? 'bg-white/20 text-white' : 'bg-surface-gray-2 text-ink-gray-8'"
              >{{ filter.count }}</span>
            </template>
          </Button>
        </div>
        <div
          v-if="selection === 'all' && !total"
          class="rounded-2xl border border-outline-gray-1 px-5 py-8 text-center"
        >
          <CircleCheck :size="26" aria-hidden="true" class="mx-auto mb-2 text-emerald-700" />
          <p class="m-0 text-base-semibold text-ink-gray-9">{{ t("mobileWorkspace.workEmpty") }}</p>
        </div>
        <section
          v-for="group in visibleGroups"
          :key="group.id"
          :aria-labelledby="`notifications-${group.id}`"
          class="overflow-hidden rounded-2xl border border-outline-gray-1"
        >
          <div class="flex min-h-14 items-center gap-2.5 px-3 py-2.5" :class="group.tile">
            <span class="grid size-8 shrink-0 place-items-center rounded-lg" :class="group.iconTile">
              <component :is="group.icon" :size="17" aria-hidden="true" />
            </span>
            <h2 :id="`notifications-${group.id}`" class="m-0 min-w-0 flex-1 text-base-semibold">
              {{ t(`mobileWorkspace.${group.id}`) }}
            </h2>
            <span class="rounded-full px-2 py-0.5 text-xs font-semibold tabular-nums" :class="group.iconTile">{{ group.count }}</span>
          </div>
          <ul v-if="group.items.length" class="m-0 list-none divide-y divide-outline-gray-1 px-2 py-1">
            <li v-for="item in group.items" :key="item.id">
              <Button
                :route="activityRoute(group.id, summary.branchId, summary.businessDate, item.id)"
                variant="ghost"
                class="!h-auto !min-h-14 w-full !justify-between !gap-2 !rounded-xl !px-2 !py-2.5 text-start [&>span.truncate]:min-w-0 [&>span.truncate]:flex-1 [&>span.truncate]:whitespace-normal"
              >
                <span class="block break-words text-base font-semibold text-ink-gray-9">
                  {{ itemTitle(group.id, item) }}
                </span>
                <span class="mt-0.5 block break-words text-xs leading-normal text-ink-gray-6">
                  {{ itemSubtitle(group.id, item) }}
                </span>
                <template #suffix>
                  <div class="min-w-0 max-w-[44%] break-words text-end">
                    <strong
                      v-if="item.amountMinor !== undefined && item.currency"
                      class="block text-sm-semibold tabular-nums text-ink-gray-9"
                    >{{ formatPosAmount(item.amountMinor, item.currency) }}</strong>
                    <strong v-else-if="item.time" class="block text-sm-semibold tabular-nums text-ink-gray-9">{{ item.time }}</strong>
                    <Badge
                      size="sm"
                      :theme="statusTheme(group.id, item.status)"
                      :label="statusText(group.id, item.status)"
                      class="mt-1 !h-auto min-h-5 max-w-full !whitespace-normal break-words py-0.5 !leading-snug"
                    />
                  </div>
                  <ChevronRight :size="15" aria-hidden="true" class="shrink-0 text-ink-gray-5" />
                </template>
              </Button>
            </li>
          </ul>
          <p v-else-if="!group.count" class="m-0 px-4 py-3 text-sm text-ink-gray-6">
            {{ t(`mobileWorkspace.empty.${group.id}`) }}
          </p>
          <div v-if="group.count > group.items.length" class="flex items-center justify-between gap-2 border-t border-outline-gray-1 px-3 py-1.5">
            <span v-if="group.items.length" class="text-xs text-ink-gray-6">
              {{ t("mobileWorkspace.showingActivity", { shown: group.items.length, total: group.count }) }}
            </span>
            <Button
              :route="activityRoute(group.id, summary.branchId, summary.businessDate)"
              variant="ghost"
              size="lg"
              icon-right="lucide-arrow-right"
              :label="t('mobileWorkspace.viewAllActivity')"
            />
          </div>
        </section>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
import { Alert, Badge, Button, LoadingText } from "frappe-ui";
import { ChevronRight, CircleCheck } from "lucide-vue-next";
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import type { HostStatus } from "../../../../../shared/bookingHost";
import {
  workspaceActivityGroups,
  type WorkspaceActivityGroup,
  type WorkspaceActivityItem,
} from "../../../../../shared/workspaceHome";
import MobileWorkspaceHeader from "../../components/MobileWorkspaceHeader.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";
import { formatPosAmount } from "../../utils/currency";
import { saleReferenceLabel } from "../../utils/saleReference";
import { formatBusinessDate, saleStatusTheme } from "../../utils/salesTable";
import { activityAppearance, activityRoute } from "../../utils/workspaceActivity";
import { useBookingText } from "../bookings/bookingLabels";
import { useBookingColors } from "../bookings/useBookingColors";

const { t } = useI18n();
const bookingText = useBookingText();
const { bookingStatusThemes } = useBookingColors();
const { home: { branchId, summary, loading, failed, total, retry } } = useWorkspaceShell();
const selected = ref<WorkspaceActivityGroup | "all">("all");
const groups = computed(() => workspaceActivityGroups.flatMap((id) => {
  const count = summary.value?.counts[id];
  return count === undefined
    ? []
    : [{ id, count, items: summary.value?.activity?.[id] ?? [], ...activityAppearance[id] }];
}));
const selection = computed(() => groups.value.some(({ id }) => id === selected.value) ? selected.value : "all");
const visibleGroups = computed(() => selection.value === "all"
  ? (total.value ? groups.value : [])
  : groups.value.filter(({ id }) => id === selection.value),
);
const filters = computed(() => [
  { id: "all" as const, count: total.value, label: t("mobileWorkspace.filter.all") },
  ...groups.value.map(({ id, count }) => ({ id, count, label: t(`mobileWorkspace.filter.${id}`) })),
]);

function itemTitle(group: WorkspaceActivityGroup, item: WorkspaceActivityItem) {
  if (group === "todaysBookings") return item.detail;
  if (group === "pendingSales")
    return saleReferenceLabel({ id: item.id, document_number: item.reference });
  return item.reference;
}

function itemSubtitle(group: WorkspaceActivityGroup, item: WorkspaceActivityItem) {
  const detail = group === "todaysBookings"
    ? t("mobileWorkspace.guests", { count: item.guests ?? 0 }, item.guests ?? 0)
    : item.detail;
  return [detail, formatBusinessDate(item.date)].filter(Boolean).join(" · ");
}

function statusText(group: WorkspaceActivityGroup, status: string) {
  if (group === "todaysBookings") return bookingText.status(status as HostStatus);
  const key = group === "pendingSales" ? "selling.statuses" : "pages.orders.statuses";
  return t(`${key}.${status}`);
}

function statusTheme(group: WorkspaceActivityGroup, status: string) {
  if (group === "todaysBookings") return bookingStatusThemes.value[status as HostStatus] ?? "gray";
  if (group === "pendingSales") return saleStatusTheme(status);
  return status === "submitted" ? "amber" : "gray";
}
</script>
