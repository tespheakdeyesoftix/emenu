<script setup lang="ts">
import { useBookingColors, tableColorStyle } from "./useBookingColors";
import { computed, nextTick, useId } from "vue";
import { Badge, BottomSheet, Button, Popover } from "frappe-ui";
import {
  CalendarClock,
  ChevronRight,
  Clock3,
  TriangleAlert,
  Users,
} from "lucide-vue-next";
import type {
  TablePlanLayout,
  TablePlanPlacement,
} from "../../../../../shared/adminTablePlan";
import ComTablePlanStatusIcon from "../sales/component/ComTablePlanStatusIcon.vue";
import { placementStyle } from "../sales/tablePlan";
import { formatBusinessDate } from "../../utils/salesTable";
import { useBookingText } from "./bookingLabels";
import { useTableStateLabel, type PlanTable } from "./useBookingTablePlan";
import type { TablePopover } from "./useBookingTablePopover";
import BookingTableInfo from "./BookingTableInfo.vue";
const { tableThemes } = useBookingColors();
const props = defineProps<{
  table: PlanTable;
  area: string;
  placement?: TablePlanPlacement;
  layout?: TablePlanLayout;
  interaction: TablePopover;
  creationIssue: string;
  day: string;
  live: boolean;
}>();
const emit = defineEmits<{ open: [id: string]; openBill: [id: string]; create: [id: string] }>();
const { t } = useBookingText();
const stateLabel = useTableStateLabel();
const triggerId = useId(),
  panelId = useId();
const open = computed(() => props.interaction.active.value === props.table.id);
const upcomingLabel = computed(
  () =>
    (props.live
      ? t("All upcoming bookings", "ការកក់បន្ទាប់ទាំងអស់")
      : t("Upcoming bookings", "ការកក់បន្ទាប់") +
        " · " +
        formatBusinessDate(props.day)) +
    " · " +
    props.table.upcoming.length,
);
const booking = computed(
  () => props.table.current[0] || props.table.upcoming[0],
);
function restore() {
  props.interaction.close();
  nextTick(() =>
    document.getElementById(triggerId)?.focus({ preventScroll: true }),
  );
}
function openBooking(id: string) {
  props.interaction.close();
  emit("open", id);
}
function openBill(id: string) {
  props.interaction.close();
  emit("openBill", id);
}
function create() {
  if (props.creationIssue) return;
  props.interaction.close();
  emit("create", props.table.id);
}
</script>
<template>
  <Popover
    arrow
    trigger="manual"
    :open="open && !interaction.mobile.value"
    :auto-focus="false"
    :offset="6"
    :collision-padding="10"
    @update:open="
      (value) => {
        if (!interaction.mobile.value && !value && open) interaction.close();
      }
    "
  >
    <template #trigger>
      <Button
        :id="triggerId"
        type="button"
        variant="outline"
        class="table-plan-tone booking-table-trigger"
        :class="[
          placement ? 'booking-plan-node' : 'booking-plan-card',
          {
            compact:
              placement && (placement.width < 100 || placement.height < 80),
          },
        ]"
        :data-tone="table.state"
        :data-table="table.id"
        :aria-expanded="open"
        aria-haspopup="dialog"
        :aria-controls="open ? panelId : undefined"
        :aria-label="
          [
            table.label,
            stateLabel(table.state),
            table.upcoming.length ? upcomingLabel : '',
          ]
            .filter(Boolean)
            .join(' · ')
        "
        :style="[
          tableColorStyle(tableThemes[table.state]),
          placement && layout ? placementStyle(placement, layout) : undefined,
        ]"
        @pointerenter="interaction.enter(table.id, $event)"
        @pointerleave="interaction.leave($event)"
        @keydown.enter.prevent="
          !$event.repeat && interaction.toggle(table.id, $event, panelId)
        "
        @keydown.space.prevent="
          !$event.repeat && interaction.toggle(table.id, $event, panelId)
        "
        @keydown.esc.stop="interaction.close()"
        @click="interaction.toggle(table.id, $event, panelId)"
      >
        <span v-if="placement" class="booking-node-content">
          <ComTablePlanStatusIcon
            class="node-icon"
            :status="table.state"
            :size="18"
          />
          <span class="node-summary">
            <strong class="min-w-0 truncate">{{ table.label }}</strong>
            <span
              v-if="table.upcoming.length"
              class="node-count"
              :title="upcomingLabel"
            >
              <CalendarClock :size="12" aria-hidden="true" />{{
                table.upcoming.length
              }}
              <span class="node-count-caption">
                {{ t("upcoming", "ការកក់បន្ទាប់") }}</span
              ></span
            >
          </span>
          <TriangleAlert
            v-if="table.overdue || table.overlap"
            :size="12"
            class="node-warning"
            aria-hidden="true"
          />
        </span>
        <span v-else class="grid w-full min-w-0 content-start gap-2.5">
          <span class="flex items-center justify-between gap-2">
            <span class="booking-card-icon"
              ><ComTablePlanStatusIcon :status="table.state" :size="17"
            /></span>
            <Badge
              size="sm"
              :theme="tableThemes[table.state]"
              :label="stateLabel(table.state)"
            />
          </span>
          <span class="flex items-center justify-between gap-1">
            <strong class="truncate text-lg-semibold text-ink-gray-9">{{
              table.label
            }}</strong>
            <ChevronRight
              :size="14"
              class="shrink-0 text-ink-gray-5"
              aria-hidden="true"
            />
          </span>
          <span
            v-if="table.upcoming.length"
            class="grid-upcoming"
            :title="upcomingLabel"
          >
            <CalendarClock :size="13" aria-hidden="true" />{{
              table.upcoming.length
            }}
            {{ t("upcoming", "ការកក់បន្ទាប់") }}
          </span>
          <span v-if="booking || table.occupied" class="booking-card-meta">
            <template v-if="booking">
              <span class="flex min-w-0 items-center gap-1">
                <Clock3 :size="12" class="shrink-0" aria-hidden="true" />
                <span
                  class="truncate"
                  :title="
                    formatBusinessDate(booking.arrivalDate) +
                    ' · ' +
                    booking.arrivalTime
                  "
                >
                  {{ !table.current.length ? t("Next", "បន្ទាប់") + " · " : ""
                  }}{{ booking.arrivalTime
                  }}{{
                    booking.arrivalDate !== day
                      ? " · " + formatBusinessDate(booking.arrivalDate)
                      : ""
                  }}
                </span>
                <span class="ml-auto inline-flex shrink-0 items-center gap-1"
                  ><Users :size="12" aria-hidden="true" />{{
                    booking.pax
                  }}</span
                >
              </span>
              <span class="truncate text-ink-gray-8">{{
                booking.guestName || booking.guestPhone
              }}</span>
            </template>
            <span v-else>{{ t("Open bill", "វិក្កយបត្រកំពុងបើក") }}</span>
          </span>
          <span
            v-if="table.overdue || table.overlap"
            class="flex items-center gap-1 text-xs text-ink-amber-6"
          >
            <TriangleAlert :size="13" aria-hidden="true" />{{
              table.overdue
                ? t("Overdue checkout", "ហួសម៉ោងចេញ")
                : t("Booking overlap", "ការកក់ត្រួតគ្នា")
            }}
          </span>
        </span>
      </Button>
    </template>
    <div
      :id="panelId"
      tabindex="-1"
      :aria-label="table.label"
      class="outline-none"
      @pointerenter="interaction.enter(table.id, $event)"
      @pointerleave="interaction.leave($event)"
      @focusin="interaction.pinned.value = true"
      @keydown.esc.stop.prevent="restore"
    >
      <BookingTableInfo
        :table="table"
        :area="area"
        :day="day"
        :live="live"
        :creation-issue="creationIssue"
        @close="restore"
        @open="openBooking"
        @open-bill="openBill"
        @create="create"
      />
    </div>
  </Popover>
  <BottomSheet
    v-if="open && interaction.mobile.value"
    :open="true"
    :title="table.label"
    @update:open="
      (value) => {
        if (!value) restore();
      }
    "
  >
    <BookingTableInfo
      sheet
      :id="panelId"
      :table="table"
      :area="area"
      :day="day"
      :live="live"
      :creation-issue="creationIssue"
      @close="restore"
      @open="openBooking"
        @open-bill="openBill"
      @create="create"
    />
  </BottomSheet>
</template>
<style scoped>
.booking-table-trigger {
  min-width: 0;
  border: 1px solid var(--plan-border) !important;
  box-shadow: 0 2px 4px #0f172a06;
}
.booking-table-trigger:hover,
.booking-table-trigger:focus-visible,
.booking-table-trigger[aria-expanded="true"] {
  border-color: var(--plan-accent) !important;
  box-shadow:
    0 0 0 2px var(--plan-border),
    0 3px 12px #0f172a0f;
  z-index: 1;
}
.booking-plan-card {
  width: 100%;
  height: auto !important;
  min-height: 96px;
  align-items: flex-start !important;
  padding: 0.8rem 0.9rem !important;
  border-radius: 13px !important;
  text-align: left;
  background: linear-gradient(
    145deg,
    var(--plan-wash),
    var(--surface-base) 78%
  ) !important;
}
.booking-table-trigger :deep(> span) {
  width: 100%;
  min-width: 0;
}
.booking-card-icon {
  display: grid;
  place-items: center;
  width: 30px;
  height: 30px;
  border-radius: 9px;
  background: var(--plan-icon);
  color: var(--plan-ink);
}
.booking-card-meta {
  display: grid;
  width: 100%;
  gap: 3px;
  border-top: 1px solid var(--plan-border);
  padding-top: 0.5rem;
  font-size: 12px;
  line-height: 1.4;
  color: var(--ink-gray-6);
}
.booking-plan-node {
  container-type: size;
  position: absolute !important;
  min-height: 0 !important;
  padding: 3px !important;
  color: var(--plan-ink) !important;
  background: var(--plan-wash) !important;
  box-shadow: 0 3px 0 var(--plan-border);
  overflow: hidden;
}
.booking-plan-node:not([data-tone="available"]) {
  color: white !important;
  background: var(--plan-ink) !important;
  border-color: var(--plan-accent) !important;
}
.booking-node-content {
  display: flex;
  width: 100%;
  min-width: 0;
  height: 100%;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 3px;
}
.booking-plan-node.compact .node-icon {
  display: none;
}
.node-summary {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 4px;
  width: 100%;
  min-width: 0;
}
.node-count,
.grid-upcoming {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-variant-numeric: tabular-nums;
}
.node-count {
  flex-shrink: 0;
  padding: 1px 4px;
  border-radius: 5px;
  font-size: 11px;
  font-weight: 600;
  background: var(--plan-icon);
  color: var(--plan-ink);
  line-height: 1.3;
}
.grid-upcoming {
  width: fit-content;
  font-size: 12px;
  color: var(--ink-violet-6);
}
.node-count-caption {
  display: none;
}
@container (min-width: 96px) and (min-height: 64px) {
  .node-summary {
    flex-direction: column;
    gap: 3px;
  }
  .node-summary strong {
    max-width: 100%;
    font-size: 15px;
    line-height: 1.2;
  }
  .node-count {
    padding: 2px 6px;
  }
  .node-count-caption {
    display: inline;
  }
}
@container (max-width: 70px) {
  .node-summary {
    flex-direction: column;
    gap: 1px;
  }
  .node-summary strong {
    max-width: 100%;
    font-size: 11px;
    line-height: 12px;
  }
  .node-count {
    padding: 0 3px;
    gap: 2px;
    font-size: 9px;
    line-height: 10px;
  }
  .node-count svg {
    width: 9px;
    height: 9px;
  }
  .node-icon {
    display: none;
  }
}
@container (max-height: 40px) {
  .node-icon {
    display: none;
  }
}
.node-warning {
  position: absolute;
  right: 10%;
  top: 8%;
}
</style>
