<template>
  <PageHeader :title="t('nav.tablePlan')">
    <TabButtons
      v-model="view"
      class="shrink-0"
      size="md"
      :aria-label="t('tablePlan.view')"
      :options="[
        { value: 'grid', label: t('tablePlan.grid'), iconLeft: Grid2X2 },
        { value: 'layout', label: t('tablePlan.layout'), iconLeft: Map },
      ]"
    />

    <Button
      variant="outline"
      size="lg"
      :loading="loading"
      :aria-label="t('pages.orders.refresh')"
      :title="t('pages.orders.refresh')"
      :tooltip="t('tablePlan.refreshHelp')"
      @click="load"
      ><template #icon><RefreshCw :size="16" /></template
    ></Button>
  </PageHeader>
  <div
    class="mb-4 flex flex-wrap items-center justify-between gap-2 text-xs text-ink-gray-5"
  >
    <span
      v-if="report"
      class="flex items-center gap-1.5"
      :title="report.timezone"
    >
      <CalendarDays :size="14" aria-hidden="true" />{{
        formatBusinessDate(report.date)
      }}
    </span>
    <Tooltip
      v-if="report"
      :text="t('tablePlan.refreshHelp') + ' · ' + time(report.updated_at)"
    >
      <span class="flex items-center gap-1.5" role="status">
        <span
          class="h-1.5 w-1.5 rounded-full"
          :class="
            error ? 'bg-amber-500' : loading ? 'bg-blue-500' : 'bg-emerald-500'
          "
          aria-hidden="true"
        />
        {{
          error
            ? t("tablePlan.offline")
            : loading
              ? t("common.loading")
              : t("tablePlan.live")
        }}
      </span>
    </Tooltip>
  </div>
  <Alert v-if="error" theme="red" :title="error" class="mb-4" role="alert" />
  <Button
    v-if="error && (branchId || groupId)"
    class="mb-4"
    variant="subtle"
    @click="resetFilters"
    >{{ t("pages.orders.clearFilters") }}</Button
  >
  <div
    v-if="loading && !report"
    class="grid grid-cols-2 gap-4 lg:grid-cols-3"
    role="status"
  >
    <div
      v-for="index in 6"
      :key="index"
      class="card h-28 animate-pulse bg-surface-gray-2"
    />
    <LoadingText class="sr-only" :text="t('common.loading')" />
  </div>
  <template v-if="report">
    <section
      :aria-label="t('tablePlan.todaySummary')"
      class="mb-5 grid grid-cols-2 gap-3 lg:grid-cols-3 xl:grid-cols-6"
    >
      <article
        v-for="kpi in kpis"
        :key="kpi.key"
        class="table-plan-kpi table-plan-tone"
        :data-tone="kpiTones[kpi.key]"
        :title="kpi.help"
      >
        <div class="mb-3 flex items-center justify-between gap-2">
          <span
            class="min-w-0 text-xs font-medium leading-snug text-ink-gray-6"
            >{{ kpi.label }}</span
          >
          <span class="table-plan-kpi-icon"
            ><component :is="kpiIcons[kpi.key]" :size="17" aria-hidden="true"
          /></span>
        </div>
        <p
          v-for="value in kpi.values"
          :key="value"
          class="m-0 break-words text-2xl font-semibold leading-tight tracking-tight text-ink-gray-9 tabular-nums"
        >
          {{ value }}
        </p>
        <p v-if="kpi.detail" class="mb-0 mt-2 text-xs text-ink-gray-5">
          {{ kpi.detail }}
        </p>
        <Progress
          v-if="kpi.key === 'occupied'"
          class="table-plan-occupancy mt-3"
          :value="occupancyPercent"
          :aria-label="t('tablePlan.occupied')"
          size="md"
        />
      </article>
    </section>
    <section
      class="table-plan-toolbar mb-4"
      :aria-label="t('tablePlan.filters')"
    >
      <div class="flex min-w-0 flex-wrap items-center gap-2">
        <TextInput
          v-model="search"
          type="search"
          size="lg"
          variant="outline"
          class="min-w-0 flex-1 sm:w-64 sm:flex-none"
          :aria-label="t('common.search')"
          :placeholder="t('tablePlan.search')"
          ><template #prefix><Search :size="16" /></template
        ></TextInput>
        <Select
          v-if="showBranchFilter"
          v-model="branchId"
          :options="branchOptions"
          :aria-label="t('salesDashboard.branch')"
          size="lg"
          variant="outline"
          class="min-w-0 flex-1 sm:w-44 sm:flex-none"
        />
      </div>
      <div
        class="flex flex-wrap items-center gap-1.5"
        role="group"
        :aria-label="t('tablePlan.legend')"
      >
        <Button
          variant="ghost"
          size="lg"
          class="table-plan-filter table-plan-filter-all"
          :aria-pressed="!status"
          @click="status = ''"
        >
          {{ t("tablePlan.all")
          }}<span class="table-plan-filter-count">{{
            report.summary.tables
          }}</span>
        </Button>
        <Button
          v-for="item in legend"
          :key="item.status"
          variant="ghost"
          size="lg"
          class="table-plan-filter table-plan-tone"
          :data-tone="item.status"
          :aria-pressed="status === item.status"
          @click="status = status === item.status ? '' : item.status"
        >
          <template #prefix
            ><ComTablePlanStatusIcon :status="item.status" :size="14"
          /></template>
          {{ item.label
          }}<span class="table-plan-filter-count">{{ item.count }}</span>
        </Button>
      </div>
    </section>
    <Tabs v-model="groupId" class="min-w-0">
      <div
        class="mb-5 flex min-w-0 items-center gap-3 border-b border-outline-gray-1 pb-3"
      >
        <Layers3
          :size="17"
          class="hidden shrink-0 text-ink-gray-5 sm:block"
          aria-hidden="true"
        />
        <div class="min-w-0 flex-1 overflow-x-auto">
          <TabList
            variant="ghost"
            size="md"
            :aria-label="t('pages.tables.groups')"
          >
            <TabTrigger
              v-for="tab in groupTabs"
              :key="tab.id"
              :value="tab.id"
              :label="tab.label"
            />
          </TabList>
        </div>
        <span class="hidden shrink-0 text-xs text-ink-gray-5 sm:block">{{
          t("tablePlan.tableCount", { count: visibleTableCount })
        }}</span>
      </div>
      <div
        v-if="loading && !sections.length"
        class="card px-6 py-14 text-center"
        role="status"
      >
        <LoadingText :text="t('common.loading')" />
      </div>
      <div v-else-if="!sections.length" class="card px-6 py-14 text-center">
        <Armchair :size="30" class="mx-auto text-ink-gray-4" />
        <h2 class="mt-4 text-lg font-semibold">
          {{ t("tablePlan.noTables") }}
        </h2>
        <p class="text-sm text-ink-gray-5">{{ t("tablePlan.noTablesHelp") }}</p>
        <Button
          v-if="search || status"
          variant="subtle"
          @click="
            search = '';
            status = '';
          "
          >{{ t("pages.orders.clearFilters") }}</Button
        >
      </div>
      <section
        v-for="group in sections"
        :key="group.id"
        class="mb-6 min-w-0"
        :aria-label="group.name"
      >
        <div class="mb-3 flex flex-wrap items-center gap-2">
          <span class="table-plan-group-icon"
            ><Armchair :size="16" aria-hidden="true"
          /></span>
          <h2 class="m-0 text-base font-semibold">{{ group.name }}</h2>
          <Badge :label="String(group.tables.length)" size="sm" />
          <span v-if="!branchId" class="text-sm text-ink-gray-5">{{
            group.branch_name
          }}</span>
          <Tooltip
            v-if="view === 'layout' && !group.layout"
            :text="t('tablePlan.noLayout')"
          >
            <span
              class="ml-auto flex items-center gap-1.5 text-xs text-ink-gray-5"
              ><Grid2X2 :size="13" aria-hidden="true" />{{
                t("tablePlan.grid")
              }}</span
            >
          </Tooltip>
        </div>
        <template v-if="view === 'layout' && group.layout">
          <p
            v-if="imageErrors[group.id]"
            class="mb-3 text-sm text-ink-amber-4"
            role="status"
          >
            {{ t("tablePlan.imageFailed") }}
          </p>
          <div class="table-plan-floor overflow-x-auto p-2 sm:p-3">
            <div
              class="table-plan-canvas relative min-w-[640px] overflow-hidden rounded-xl"
              :data-background="group.layout.canvas.background || 'plain'"
              :style="{
                aspectRatio:
                  group.layout.canvas.width + '/' + group.layout.canvas.height,
              }"
              :aria-label="t('tablePlan.floorPlan', { group: group.name })"
            >
              <img
                v-if="images[group.id]"
                :src="images[group.id]"
                alt=""
                class="pointer-events-none absolute inset-0 h-full w-full object-fill"
              />
              <ComTablePlanNode
                v-for="{ placement, table } in group.placements"
                :key="table.id"
                :table="table"
                :placement="placement"
                :layout="group.layout"
                :label="tableAria(table)"
                :name="tableName(table)"
                :total="tableTotal(table)"
                @select="openTable(table)"
              />
            </div>
          </div>
          <div v-if="group.unplaced.length" class="mt-4">
            <h3 class="mb-3 text-sm font-semibold">
              {{ t("tablePlan.unplaced") }}
            </h3>
            <div class="table-plan-grid">
              <ComTablePlanCard
                v-for="table in group.unplaced"
                :key="table.id"
                :table="table"
                :name="tableName(table)"
                :label="tableAria(table)"
                :total="tableTotal(table)"
                :reference="tableReference(table)"
                :duration="since(table)"
                :items="tableItems(table)"
                :booking-time="time(table.booking_arrival_at)"
                :theme="theme(table.status)"
                @select="openTable(table)"
              />
            </div>
          </div>
        </template>
        <template v-else>
          <div class="table-plan-grid">
            <ComTablePlanCard
              v-for="table in group.tables"
              :key="table.id"
              :table="table"
              :name="tableName(table)"
              :label="tableAria(table)"
              :total="tableTotal(table)"
              :reference="tableReference(table)"
              :duration="since(table)"
              :items="tableItems(table)"
              :booking-time="time(table.booking_arrival_at)"
              :theme="theme(table.status)"
              @select="openTable(table)"
            />
          </div>
        </template>
      </section>
    </Tabs>
  </template>
  <Button v-else-if="error && !loading" variant="subtle" @click="load">{{
    t("common.tryAgain")
  }}</Button>
  <ModalPanel
    :open="billsOpen"
    :title="
      selectedTable
        ? tableName(selectedTable) + ' · ' + t('tablePlan.currentBills')
        : t('tablePlan.currentBills')
    "
    mobile-fullscreen
    @close="billsOpen = false"
  >
    <p v-if="!selectedTable?.sales.length" class="text-sm text-ink-gray-5">
      {{ t("tablePlan.noCurrentBills") }}
    </p>
    <div class="space-y-3">
      <Button
        v-for="bill in selectedTable?.sales || []"
        :key="bill.id"
        variant="outline"
        class="!h-auto !w-full !whitespace-normal !p-4 !text-left [&>span]:w-full"
        @click="openBill(bill)"
        ><div class="w-full space-y-2">
          <div class="flex items-center justify-between gap-3">
            <span class="font-semibold">{{
              saleReferenceLabel(bill)
            }}</span><span class="shrink-0 font-semibold tabular-nums">{{
              money(bill.balance_minor ?? bill.total_minor + bill.tip_minor, bill.currency)
            }}</span>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <Badge
              :theme="bill.status === 'bill_requested' ? 'amber' : 'blue'"
              :label="t('selling.statuses.' + bill.status)"
            /><span class="text-sm text-ink-gray-6">{{
              bill.customer_name
            }}</span>
          </div>
          <p class="m-0 text-xs text-ink-gray-5">
            {{ bill.profile_name }} · {{ time(bill.created_at) }}
          </p>
        </div></Button
      >
    </div>
  </ModalPanel>
  <ComSaleDetail
    v-if="selectedSaleId"
    :sale-id="selectedSaleId"
    @close="selectedSaleId = ''"
    @select="selectedSaleId = $event"
  />
</template>
<script setup lang="ts">
import {
  Alert,
  Badge,
  Button,
  LoadingText,
  Progress,
  Select,
  TabButtons,
  TabList,
  Tabs,
  TabTrigger,
  TextInput,
  Tooltip,
} from "frappe-ui";
import {
  Armchair,
  Banknote,
  CalendarDays,
  CheckCheck,
  ClipboardList,
  Grid2X2,
  Layers3,
  Map,
  ReceiptText,
  RefreshCw,
  Search,
  Users,
} from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import ComSaleDetail from "./component/ComSaleDetail.vue";
import ComTablePlanCard from "./component/ComTablePlanCard.vue";
import ComTablePlanNode from "./component/ComTablePlanNode.vue";
import ComTablePlanStatusIcon from "./component/ComTablePlanStatusIcon.vue";
import { useTablePlan } from "./composables/useTablePlan";
import "./tablePlan.css";
const {
  t,
  report,
  loading,
  error,
  branchId,
  groupId,
  search,
  status,
  view,
  sections,
  kpis,
  legend,
  visibleTableCount,
  occupancyPercent,
  showBranchFilter,
  branchOptions,
  groupTabs,
  selectedSaleId,
  selectedTable,
  billsOpen,
  images,
  imageErrors,
  load,
  resetFilters,
  money,
  tableTotal,
  tableItems,
  time,
  since,
  tableName,
  tableReference,
  tableAria,
  theme,
  openTable,
  openBill,
  saleReferenceLabel,
  formatBusinessDate,
} = useTablePlan();
const kpiIcons = {
  occupied: Users,
  available: Armchair,
  openBills: ClipboardList,
  outstanding: ReceiptText,
  served: CheckCheck,
  netSales: Banknote,
};
const kpiTones = {
  occupied: "occupied",
  available: "available",
  openBills: "booked",
  outstanding: "bill_requested",
  served: "served",
  netSales: "available",
};
</script>
<style scoped>
.table-plan-kpi {
  min-width: 0;
  padding: 14px 16px;
  border: 1px solid var(--plan-border);
  border-radius: 14px;
  background: linear-gradient(
    120deg,
    var(--plan-wash),
    var(--surface-base) 90%
  );
}
.table-plan-kpi-icon {
  display: grid;
  width: 30px;
  height: 30px;
  flex-shrink: 0;
  place-items: center;
  border-radius: 9px;
  background: var(--plan-icon);
  color: var(--plan-accent);
}
.table-plan-occupancy :deep([role="progressbar"]) {
  background: var(--plan-icon);
}
.table-plan-occupancy :deep([data-state] > [data-state]) {
  background: var(--plan-accent);
}
.table-plan-toolbar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 12px;
  border: 1px solid var(--outline-gray-1);
  border-radius: 14px;
  background: var(--surface-base);
}
.table-plan-filter {
  border: 1px solid transparent !important;
  border-radius: 9px !important;
  color: var(--plan-ink) !important;
  background: var(--plan-wash) !important;
}
.table-plan-filter[aria-pressed="true"] {
  border-color: var(--plan-accent) !important;
  box-shadow: 0 0 0 1px var(--plan-accent);
}
.table-plan-filter:hover {
  filter: brightness(0.97);
}
.table-plan-filter-all {
  --plan-accent: var(--ink-gray-8);
  --plan-ink: var(--ink-gray-7);
  --plan-wash: var(--surface-gray-2);
}
.table-plan-filter-count {
  margin-left: 7px;
  font-weight: 600;
  font-variant-numeric: tabular-nums;
}
.table-plan-group-icon {
  display: grid;
  width: 28px;
  height: 28px;
  flex-shrink: 0;
  place-items: center;
  border: 1px solid var(--outline-gray-1);
  border-radius: 8px;
  background: var(--surface-base);
  color: var(--ink-gray-6);
}
.table-plan-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(min(100%, 184px), 1fr));
  gap: 12px;
}
.table-plan-floor {
  border: 1px solid var(--outline-gray-1);
  border-radius: 16px;
  background: var(--surface-base);
}
.table-plan-canvas {
  background-color: #f7f9fb;
  background-image: radial-gradient(#d8e0e8 1px, transparent 1px);
  background-size: 20px 20px;
}
.table-plan-canvas[data-background="wood"] {
  background-color: #f5efe6;
  background-image: repeating-linear-gradient(
    0deg,
    transparent 0 45px,
    #cbb49b33 46px 48px
  );
}
.table-plan-canvas[data-background="tile"] {
  background-color: #f0f1f0;
  background-image:
    linear-gradient(#c9cecb55 1px, transparent 1px),
    linear-gradient(90deg, #c9cecb55 1px, transparent 1px);
  background-size: 48px 48px;
}
.table-plan-canvas[data-background="garden"] {
  background-color: #e9f2e5;
}
.table-plan-canvas[data-background="brick"] {
  background-color: #e9ddd6;
}
.table-plan-canvas[data-background="concrete"] {
  background-color: #e4e6e7;
}
.table-plan-canvas[data-background="terrazzo"] {
  background-color: #eeeae3;
}
@media (max-width: 639px) {
  .table-plan-toolbar > div {
    width: 100%;
  }
  .table-plan-filter {
    padding-inline: 8px !important;
    font-size: 11px !important;
  }
  .table-plan-filter-count {
    margin-left: 4px;
  }
  .table-plan-kpi {
    padding: 12px;
  }
}
</style>
