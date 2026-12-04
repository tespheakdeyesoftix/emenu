<script setup lang="ts">
import { useBookingColors, tableColorStyle } from "./useBookingColors";
import { computed, ref, watch } from "vue";
import {
  DatePicker,
  LoadingText,
  Badge,
  Button,
  Select,
  TabButtons,
  Tabs,
  TabList,
  TabTrigger,
  TextInput,
} from "frappe-ui";
import {
  Armchair,
  CalendarCheck,
  CalendarDays,
  ClipboardList,
  Grid2X2,
  Layers3,
  Map as MapIcon,
  Minus,
  Plus,
  Search,
} from "lucide-vue-next";
import { addBookingDays } from "../../../../../shared/booking";
import type { Workspace } from "./useBookings";
import { useBookingText } from "./bookingLabels";
import { useBookingTablePlan, useTableStateLabel } from "./useBookingTablePlan";
import { useBookingTablePopover } from "./useBookingTablePopover";
import ComTablePlanStatusIcon from "../sales/component/ComTablePlanStatusIcon.vue";
import { formatBusinessDate } from "../../utils/salesTable";
import BookingPlanFilters from "./BookingPlanFilters.vue";
import BookingTableCard from "./BookingTableCard.vue";
import "../sales/tablePlan.css";

const { tableThemes } = useBookingColors();
const { w } = defineProps<{ w: Workspace }>();
const { t } = useBookingText(),
  stateLabel = useTableStateLabel();
const {
  view,
  group,
  allAreas,
  areas,
  filter,
  search,
  counts,
  bookingCounts,
  openBookings,
  sections,
  image,
  imageFailed,
} = useBookingTablePlan(w);
const bookingStats = computed(() => [
  {
    key: "arrivals",
    label: t("Arrivals", "ភ្ញៀវមកដល់"),
    icon: CalendarCheck,
    color: "blue",
  },
  {
    key: "unassigned",
    label: t("Unassigned", "មិនទាន់មានតុ"),
    icon: ClipboardList,
    color: "amber",
  },
] as const);
const interaction = useBookingTablePopover(w.mobile);
const loadedBranch = ref<string | null>(null);
watch(
  [w.branch, w.busy, w.resourcesLoading, w.error],
  ([branch, fetching, loadingResources, error], previous) => {
    if (previous[0] !== branch) loadedBranch.value = null;
    if (!fetching && !loadingResources && !error) loadedBranch.value = branch;
  },
  { immediate: true, flush: "post" },
);
const isLive = computed(() => w.planDate.value === w.today.value);
const states = computed(() =>
  isLive.value
    ? (["available", "booked", "occupied"] as const)
    : (["available", "booked"] as const),
);
watch(isLive, (live) => {
  if (!live && filter.value === "occupied") filter.value = "";
});
const zoom = ref(1);
watch([group, view, w.branch], () => {
  zoom.value = 1;
});
watch(
  [group, view, search, filter, w.branch, w.planDate, w.editor, w.selected],
  interaction.close,
);
const visibleIds = computed(
  () => new Set(sections.value.flatMap((g) => g.items.map((t) => t.id))),
);
watch(visibleIds, (ids) => {
  if (interaction.active.value && !ids.has(interaction.active.value))
    interaction.close();
});
function create(tableId: string) {
  if (!w.tableCreationIssue.value && visibleIds.value.has(tableId))
    w.edit({
      branchId: w.branch.value,
      tableId,
      arrivalDate: w.planDate.value,
    });
}
function clearFilters() {
  filter.value = "";
  search.value = "";
}
</script>
<template>
  <LoadingText
    v-if="loadedBranch !== w.branch.value && !w.error.value"
    :text="t('Loading table plan…', 'កំពុងផ្ទុកប្លង់តុ…')"
  />
  <div
    v-if="loadedBranch === w.branch.value"
    class="booking-table-plan grid min-w-0 gap-4"
  >
    <div
      role="group"
      :aria-label="t('Table and booking counts', 'ចំនួនតុ និងការកក់')"
      class="grid grid-cols-2 gap-2 sm:grid-cols-3 sm:gap-3"
      :class="isLive ? 'xl:grid-cols-6' : 'xl:grid-cols-5'"
    >
      <Button
        type="button"
        variant="outline"
        class="plan-stat"
        :aria-pressed="!filter"
        @click="filter = ''"
      >
        <span class="stat-content"
          ><span class="stat-text"
            ><span>{{ t("All tables", "តុទាំងអស់") }}</span
            ><strong>{{ counts.all }}</strong></span
          ><span class="stat-icon"
            ><Grid2X2 :size="18" aria-hidden="true" /></span
        ></span>
      </Button>
      <Button
        v-for="state in states"
        :key="state"
        type="button"
        variant="outline"
        class="plan-stat table-plan-tone"
        :data-tone="state"
        :style="tableColorStyle(tableThemes[state])"
        :aria-pressed="filter === state"
        @click="filter = filter === state ? '' : state"
      >
        <span class="stat-content"
          ><span class="stat-text"
            ><span>{{ stateLabel(state) }}</span
            ><strong>{{ counts[state] }}</strong></span
          ><span class="stat-icon"
            ><ComTablePlanStatusIcon :status="state" :size="18" /></span
        ></span>
      </Button>
      <Button
        v-for="stat in bookingStats"
        :key="stat.key"
        type="button"
        variant="outline"
        class="plan-stat"
        :style="tableColorStyle(stat.color)"
        :disabled="w.busy.value || !!w.error.value || !w.branch.value"
        @click="openBookings(stat.key === 'unassigned')"
      >
        <span class="stat-content">
          <span class="stat-text">
            <span>{{ stat.label }}</span>
            <strong>{{ w.busy.value || w.error.value ? "—" : bookingCounts[stat.key] }}</strong>
          </span>
          <span class="stat-icon"><component :is="stat.icon" :size="18" aria-hidden="true" /></span>
        </span>
      </Button>
    </div>
    <div class="min-w-0 rounded-6 border border-outline-gray-2 bg-surface-base">
      <div
        class="flex flex-col items-stretch gap-3 p-3 sm:flex-row sm:items-center sm:justify-between sm:px-5 sm:py-4"
      >
        <div
          class="flex w-full min-w-0 flex-wrap items-center gap-2 sm:w-auto sm:flex-1"
        >
          <TextInput
            v-model="search"
            type="search"
            variant="outline"
            size="md"
            class="min-w-[9rem] flex-1 sm:max-w-64"
            :aria-label="t('Search tables or guests', 'ស្វែងរកតុ ឬភ្ញៀវ')"
            :placeholder="t('Search tables or guests', 'ស្វែងរកតុ ឬភ្ញៀវ')"
            ><template #prefix><Search :size="15" /></template
          ></TextInput>
          <BookingPlanFilters
            v-if="w.mobile.value"
            :w="w"
            :areas="areas"
            :all-areas="allAreas"
            :view="view"
            v-model:group="group"
            v-model:filter="filter"
          />
          <Select
            v-if="!w.mobile.value && w.branches.value.length > 1"
            :model-value="w.branch.value"
            :options="
              w.branches.value.map((b) => ({ label: b.name, value: b.id }))
            "
            variant="outline"
            :aria-label="t('Branch', 'សាខា')"
            @update:model-value="w.filters.branchId = String($event)"
          />
        </div>
        <div class="plan-view-controls">
          <span
            v-if="w.mobile.value"
            class="mr-auto inline-flex items-center gap-2 text-sm text-ink-gray-7"
            ><CalendarDays :size="15" />{{
              formatBusinessDate(w.planDate.value)
            }}</span
          >
          <div
            v-else
            role="group"
            :aria-label="t('Plan date', 'កាលបរិច្ឆេទប្លង់')"
            class="flex shrink-0 items-center gap-0.5"
          >
            <Button
              variant="ghost"
              type="button"
              icon="lucide-chevron-left"
              :disabled="isLive"
              :aria-label="t('Previous day', 'ថ្ងៃមុន')"
              @click="w.planDate.value = addBookingDays(w.planDate.value, -1)"
            />
            <label class="sr-only" for="booking-plan-date">{{
              t("Plan date", "កាលបរិច្ឆេទប្លង់")
            }}</label>
            <DatePicker
              id="booking-plan-date"
              :open-on-focus="false"
              v-model="w.planDate.value"
              :min="w.today.value"
              :clearable="false"
              format="DD/MM/YYYY"
              size="md"
              variant="outline"
              class="w-44"
            >
              <template #prefix
                ><CalendarDays :size="14" aria-hidden="true"
              /></template>
            </DatePicker>
            <Button
              type="button"
              variant="ghost"
              icon="lucide-chevron-right"
              :aria-label="t('Next day', 'ថ្ងៃបន្ទាប់')"
              @click="w.planDate.value = addBookingDays(w.planDate.value, 1)"
            />
            <Button
              v-if="!isLive"
              type="button"
              variant="ghost"
              :label="t('Today', 'ថ្ងៃនេះ')"
              @click="w.planDate.value = w.today.value"
            />
          </div>
          <TabButtons
            class="shrink-0"
            v-model="view"
            size="md"
            :aria-label="t('Table view', 'ទិដ្ឋភាពតុ')"
            :options="[
              { value: 'grid', label: t('Grid', 'ក្រឡា'), iconLeft: Grid2X2 },
              {
                value: 'floor',
                label: t('Floor plan', 'ប្លង់តុ'),
                iconLeft: MapIcon,
              },
            ]"
          />
        </div>
      </div>
      <div
        v-if="areas.length && !w.mobile.value"
        class="flex min-w-0 items-center gap-2 border-y border-outline-gray-1 px-3 py-2 sm:px-5"
      >
        <Layers3
          :size="16"
          class="shrink-0 text-ink-gray-5"
          aria-hidden="true"
        />
        <Tabs v-model="group" class="min-w-0 flex-1 overflow-x-auto"
          ><TabList
            size="sm"
            variant="ghost"
            :aria-label="t('Dining area', 'តំបន់តុ')"
          >
            <TabTrigger
              v-if="view === 'grid'"
              :value="allAreas"
              :label="t('All areas', 'គ្រប់តំបន់')"
            />
            <TabTrigger
              v-for="g in areas"
              :key="g.id"
              :value="g.id"
              :label="g.name"
            /> </TabList
        ></Tabs>
      </div>
      <div class="grid min-w-0 gap-6 p-3 sm:p-5">
        <div
          v-if="!sections.length && !w.busy.value && !w.resourcesLoading.value"
          class="grid justify-items-center gap-2 py-10 text-center"
          role="status"
        >
          <Armchair :size="25" class="text-ink-gray-5" />
          <p class="m-0 font-medium">
            {{
              search || filter
                ? t("No matching tables", "រកមិនឃើញតុ")
                : t(
                    "No tables in this area or branch.",
                    "មិនមានតុនៅក្នុងតំបន់ ឬសាខានេះទេ។",
                  )
            }}
          </p>
          <Button
            v-if="search || filter"
            variant="subtle"
            :label="t('Clear filters', 'សម្អាតតម្រង')"
            @click="clearFilters"
          />
        </div>
        <section
          v-for="g in sections"
          :key="g.id"
          class="grid min-w-0 gap-3"
          :aria-label="g.name"
        >
          <header class="flex flex-wrap items-center gap-2">
            <span class="area-icon"
              ><Armchair :size="15" aria-hidden="true"
            /></span>
            <h2 class="m-0 text-base-semibold">{{ g.name }}</h2>
            <Badge size="sm" :label="String(g.items.length)" />
            <div
              v-if="view === 'floor' && g.placed.length"
              class="ml-auto flex items-center gap-1"
            >
              <Button
                variant="ghost"
                :disabled="zoom <= 1"
                :aria-label="t('Zoom out', 'បង្រួម')"
                @click="zoom -= 0.25"
                ><template #icon><Minus :size="14" /></template
              ></Button>
              <span class="text-xs tabular-nums text-ink-gray-6"
                >{{ Math.round(zoom * 100) }}%</span
              >
              <Button
                variant="ghost"
                :disabled="zoom >= 2"
                :aria-label="t('Zoom in', 'ពង្រីក')"
                @click="zoom += 0.25"
                ><template #icon><Plus :size="14" /></template
              ></Button>
            </div>
          </header>
          <template v-if="view === 'floor' && g.layout && g.placed.length">
            <p
              v-if="imageFailed"
              role="status"
              class="text-sm text-ink-amber-6"
            >
              {{
                t("Floor image could not be loaded.", "មិនអាចផ្ទុករូបភាពប្លង់តុបានទេ។")
              }}
            </p>
            <div
              class="plan-viewport"
              tabindex="0"
              role="region"
              :aria-label="g.name + ' · ' + t('Floor plan', 'ប្លង់តុ')"
            >
              <div
                class="plan-sheet"
                :data-background="g.layout.canvas.background || 'plain'"
                :style="{
                  '--zoom': zoom,
                  aspectRatio:
                    g.layout.canvas.width + '/' + g.layout.canvas.height,
                  backgroundColor: g.layout.canvas.background,
                }"
              >
                <img
                  v-if="image"
                  :src="image"
                  alt=""
                  class="pointer-events-none absolute inset-0 h-full w-full object-fill"
                />
                <BookingTableCard
                  v-for="{ table, placement } in g.placed"
                  :key="table.id"
                  :table="table"
                  :placement="placement"
                  :layout="g.layout"
                  :area="g.name"
                  :day="w.planDate.value"
                  :live="isLive"
                  :interaction="interaction"
                  :creation-issue="w.tableCreationIssue.value"
                  @open="w.open($event)"
                  @open-bill="w.openBill"
                  @create="create"
                />
              </div>
            </div>
          </template>
          <template v-if="g.cards.length">
            <h3
              v-if="view === 'floor' && g.placed.length"
              class="m-0 text-sm text-ink-gray-6"
            >
              {{ t("Tables outside the floor plan", "តុនៅក្រៅប្លង់") }}
            </h3>
            <div class="plan-grid">
              <BookingTableCard
                v-for="table in g.cards"
                :key="table.id"
                :table="table"
                :area="g.name"
                :day="w.planDate.value"
                :live="isLive"
                :interaction="interaction"
                :creation-issue="w.tableCreationIssue.value"
                @open="w.open($event)"
                  @open-bill="w.openBill"
                @create="create"
              />
            </div>
          </template>
        </section>
      </div>
    </div>
  </div>
</template>
<style scoped>
.plan-stat {
  background: var(--surface-base) !important;
  border: 1px solid var(--outline-gray-2) !important;
  width: 100%;
  height: auto !important;
  padding: 12px 16px !important;
  border-radius: 12px !important;
  text-align: left;
}
.plan-stat[aria-pressed="true"] {
  border-color: var(--plan-accent, var(--ink-gray-7)) !important;
  box-shadow: inset 0 0 0 1px var(--plan-accent, var(--ink-gray-7));
}
.plan-stat:hover {
  background: var(--plan-wash, var(--surface-gray-1)) !important;
}
.plan-stat :deep(> span) {
  width: 100%;
}
.stat-content,
.stat-icon,
.area-icon {
  display: flex;
  align-items: center;
}
.stat-content {
  justify-content: space-between;
  gap: 6px;
}
.stat-text {
  display: grid;
  text-align: left;
  gap: 2px;
  color: var(--ink-gray-6);
  font-size: 12px;
}
.stat-text strong {
  color: var(--ink-gray-9);
  font-size: 24px;
  line-height: 1.15;
  font-variant-numeric: tabular-nums;
}
.stat-icon,
.area-icon {
  justify-content: center;
  flex-shrink: 0;
  width: 32px;
  height: 32px;
  border-radius: 9px;
  color: var(--plan-ink, var(--ink-gray-6));
  background: var(--plan-icon, var(--surface-gray-2));
}
.area-icon {
  width: 25px;
  height: 25px;
  border: 1px solid var(--outline-gray-1);
  background: var(--surface-base);
}
.plan-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(min(100%, 10.75rem), 1fr));
  gap: 10px;
}
.plan-view-controls {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.5rem 0.9rem;
}
.plan-viewport {
  max-height: min(65dvh, 44rem);
  padding: 10px;
  overflow: auto;
  border-radius: 12px;
  border: 1px solid var(--outline-gray-2);
  background: var(--surface-gray-1);
}
.plan-sheet {
  position: relative;
  isolation: isolate;
  width: calc(100% * var(--zoom));
  overflow: hidden;
  border: 1px solid var(--outline-gray-2);
  border-radius: 8px;
  background-color: #f7f9fb;
  background-image: radial-gradient(#d6dee6 1px, transparent 1px);
  background-size: 16px 16px;
}
.plan-sheet[data-background="wood"] {
  background-color: #f5efe6;
  background-image: repeating-linear-gradient(
    0deg,
    transparent 0 45px,
    #cbb49b33 46px 48px
  );
  background-size: auto;
}
.plan-sheet[data-background="tile"] {
  background-color: #f0f1f0;
  background-image:
    linear-gradient(#c9cecb55 1px, transparent 1px),
    linear-gradient(90deg, #c9cecb55 1px, transparent 1px);
  background-size: 48px 48px;
}
.plan-sheet[data-background="garden"] {
  background-color: #e9f2e5;
}
.plan-sheet[data-background="brick"] {
  background-color: #e9ddd6;
}
.plan-sheet[data-background="concrete"] {
  background-color: #e4e6e7;
}
.plan-sheet[data-background="terrazzo"] {
  background-color: #eeeae3;
}
@media (max-width: 639px) {
  .plan-grid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 8px;
  }
  .plan-stat {
    padding: 10px 12px !important;
  }
}
</style>
