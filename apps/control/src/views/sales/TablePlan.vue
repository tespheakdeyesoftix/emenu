<template>
  <PageHeader :title="t('nav.tablePlan')">
    <TabButtons
      v-model="view"
      class="shrink-0"
      :aria-label="t('tablePlan.view')"
      :options="[
        { value: 'grid', label: t('tablePlan.grid') },
        { value: 'layout', label: t('tablePlan.layout') },
      ]"
    />

    <Button
      variant="subtle"
      size="lg"
      :loading="loading"
      :aria-label="t('pages.orders.refresh')"
      :title="t('pages.orders.refresh')"
      @click="load"
      ><template #prefix><RefreshCw :size="16" /></template
      ><span class="hidden sm:inline">{{
        t("pages.orders.refresh")
      }}</span></Button
    >
  </PageHeader>
  <div
    class="mb-4 flex flex-wrap items-center justify-between gap-2 text-sm text-ink-gray-5"
  >
    <span
      >{{ report ? formatBusinessDate(report.date) : ""
      }}<span v-if="report"> · {{ report.timezone }}</span></span
    >
    <span
      >{{ t("tablePlan.refreshHelp")
      }}<span v-if="report"> · {{ time(report.updated_at) }}</span></span
    >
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
        class="card min-w-0 p-4"
        :title="kpi.help"
      >
        <div class="mb-3 flex items-center justify-between gap-2">
          <span class="text-sm text-ink-gray-6">{{ kpi.label }}</span
          ><component
            :is="kpiIcons[kpi.key]"
            :size="17"
            class="shrink-0 text-ink-gray-5"
          />
        </div>
        <p
          v-for="value in kpi.values"
          :key="value"
          class="m-0 break-words text-xl font-semibold tabular-nums"
        >
          {{ value }}
        </p>
        <p v-if="kpi.detail" class="mb-0 mt-2 text-xs text-ink-gray-5">
          {{ kpi.detail }}
        </p>
      </article>
    </section>
    <section
      class="card mb-5 grid grid-cols-2 items-center gap-3 p-3 sm:flex sm:flex-wrap"
      :aria-label="t('tablePlan.filters')"
    >
      <TextInput
        v-model="search"
        type="search"
        size="lg"
        variant="outline"
        class="col-span-2 w-full min-w-0 sm:w-56"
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
      <Select
        v-model="status"
        :options="statusOptions"
        :aria-label="t('pages.orders.status')"
        size="lg"
        variant="outline"
        class="min-w-0 sm:w-44"
        :class="{ 'col-span-2': !showBranchFilter }"
      />
    </section>
    <SettingsTabs
      v-model="groupId"
      :tabs="groupTabs"
      :label="t('pages.tables.groups')"
      class="min-w-0"
    >
      <div
        class="mb-4 flex flex-wrap items-center gap-x-4 gap-y-2 text-xs text-ink-gray-6"
        :aria-label="t('tablePlan.legend')"
      >
        <span
          v-for="item in legend"
          :key="item.status"
          class="flex items-center gap-1.5"
          ><span
            class="h-2.5 w-2.5 rounded-full"
            :class="statusDots[item.status]"
            aria-hidden="true"
          />{{ item.label }} · {{ item.count }}</span
        >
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
      </div>
      <section
        v-for="group in sections"
        :key="group.id"
        class="mb-6 min-w-0"
        :aria-label="group.name"
      >
        <div class="mb-3 flex flex-wrap items-center gap-2">
          <h2 class="m-0 text-lg font-semibold">{{ group.name }}</h2>
          <span v-if="!branchId" class="text-sm text-ink-gray-5"
            >· {{ group.branch_name }}</span
          ><Badge :label="String(group.tables.length)" />
        </div>
        <template v-if="view === 'layout' && group.layout">
          <p
            v-if="imageErrors[group.id]"
            class="mb-3 text-sm text-ink-amber-4"
            role="status"
          >
            {{ t("tablePlan.imageFailed") }}
          </p>
          <div class="card overflow-x-auto p-3">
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
              <Button
                v-for="{ placement, table } in group.placements"
                :key="table.id"
                variant="outline"
                class="table-plan-node !absolute !min-h-0 !whitespace-normal !p-1 disabled:!opacity-100 disabled:!cursor-default"
                :class="nodeColors[table.status]"
                :style="placementStyle(placement, group.layout)"
                :disabled="!table.sales.length"
                :aria-label="tableAria(table)"
                :title="tableAria(table)"
                :aria-haspopup="table.sales.length ? 'dialog' : undefined"
                @click="openTable(table)"
              >
                <div
                  class="flex h-full min-w-0 flex-col items-center justify-center gap-1"
                >
                  <span class="max-w-full truncate text-sm font-semibold">{{
                    table.code || tableName(table)
                  }}</span
                  ><span class="text-[10px] leading-tight">{{
                    t("tablePlan.statuses." + table.status)
                  }}</span
                  ><span class="text-[10px] leading-tight">{{
                    t("tablePlan.servedShort", { count: table.served_count })
                  }}</span
                  ><span
                    v-if="table.sales.length && placement.width >= 120"
                    class="max-w-full break-words text-[10px] font-semibold leading-tight"
                    >{{ tableTotal(table) }}</span
                  >
                </div>
              </Button>
            </div>
          </div>
          <div v-if="group.unplaced.length" class="mt-4">
            <h3 class="mb-3 text-sm font-semibold">
              {{ t("tablePlan.unplaced") }}
            </h3>
            <div
              class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-4"
            >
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
          <p v-if="view === 'layout'" class="mb-3 text-sm text-ink-gray-5">
            {{ t("tablePlan.noLayout") }}
          </p>
          <div
            class="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-4"
          >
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
    </SettingsTabs>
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
            <span class="font-semibold">{{ saleReferenceLabel(bill) }}</span
            ><span class="shrink-0 font-semibold tabular-nums">{{
              money(bill.total_minor + bill.tip_minor, bill.currency)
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
  Select,
  TabButtons,
  TextInput,
} from "frappe-ui";
import {
  Armchair,
  Banknote,
  CheckCheck,
  ClipboardList,
  ReceiptText,
  RefreshCw,
  Search,
  Users,
} from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import SettingsTabs from "../../components/SettingsTabs.vue";
import ComSaleDetail from "./component/ComSaleDetail.vue";
import ComTablePlanCard from "./component/ComTablePlanCard.vue";
import { useTablePlan } from "./composables/useTablePlan";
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
  showBranchFilter,
  branchOptions,
  groupTabs,
  statusOptions,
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
  placementStyle,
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
const statusDots = {
  available: "bg-green-500",
  occupied: "bg-blue-500",
  bill_requested: "bg-amber-500",
  booked: "bg-violet-500",
};
const nodeColors = {
  available: "!border-green-300 !bg-green-50 !text-green-900",
  occupied: "!border-blue-400 !bg-blue-50 !text-blue-900",
  bill_requested: "!border-amber-400 !bg-amber-50 !text-amber-900",
  booked: "!border-violet-300 !bg-violet-50 !text-violet-900",
};
</script>
<style scoped>
.table-plan-canvas {
  background-color: #f8faf9;
  background-image: radial-gradient(#d4dad6 1px, transparent 1px);
  background-size: 20px 20px;
}
.table-plan-canvas[data-background="wood"] {
  background-color: #eee3d4;
  background-image: repeating-linear-gradient(
    0deg,
    transparent 0 45px,
    #cbb49b55 46px 48px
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
.table-plan-node :deep(> span) {
  width: 100%;
  height: 100%;
  white-space: normal;
}
</style>
