<template>
  <PageHeader :title="t('shiftOverview.title')"
    ><Button
      id="shift-overview-print-button"
      variant="outline"
      size="lg"
      icon="lucide-printer"
      :aria-label="t('saleSummary.print.action')"
      :title="t('saleSummary.print.action')"
      aria-haspopup="dialog"
      :aria-expanded="print.optionsOpen || print.previewOpen"
      :disabled="!report || busy || !!error"
      @click="print.openOptions"
      class="hidden md:inline-flex"
    /><Button
      variant="ghost"
      size="lg"
      icon="lucide-refresh-cw"
      :loading="busy"
      :aria-label="t('salesDashboard.refresh')"
      @click="refresh"
    />
    <Dropdown :options="exportActions" align="end">
      <Button
        variant="ghost"
        size="lg"
        icon="lucide-ellipsis"
        :loading="exporting"
        :disabled="!report || busy || !!error"
        :aria-label="t('common.moreActions')"
        :title="t('common.moreActions')"
      />
    </Dropdown>
  </PageHeader>
  <div class="space-y-5 pb-8">
    <p v-if="exporting" role="status" class="text-sm text-ink-gray-5">
      {{ t("saleSummary.exporting") }}
    </p>
    <div
      v-if="exportError"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-red-50 p-3 text-sm text-red-700"
    >
      <span>{{ exportError }}</span>
      <Button
        variant="outline"
        :disabled="!report || busy || !!error"
        @click="retryExport"
      >
        {{ t("saleSummary.retry") }}
      </Button>
    </div>
    <section class="card grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-4">
      <Select
        v-if="branchOptions.length > 2"
        v-model="branch"
        :label="t('salesDashboard.branch')"
        :options="branchOptions"
        size="lg"
        variant="outline"
      />
      <Select
        v-if="profileOptions.length > 2"
        v-model="profile"
        :label="t('salesDashboard.register')"
        :options="profileOptions"
        size="lg"
        variant="outline"
      />
      <Select
        v-model="status"
        :label="t('shiftOverview.status')"
        :options="statusOptions"
        size="lg"
        variant="outline"
      />
      <Combobox
        :model-value="selected || null"
        @update:model-value="selected = String($event ?? '')"
        :label="t('shiftOverview.cashierShift')"
        :options="shiftOptions"
        :loading="listLoading"
        :disabled="!list && listLoading"
        :query="shiftQuery"
        :filterable="false"
        :debounce="750"
        trigger="button"
        :placeholder="t('shiftOverview.searchShift')"
        :empty-text="shiftSearchError || t('shiftOverview.noMatchingShifts')"
        @update:query="searchShifts"
        @update:open="openShiftSearch"
        size="lg"
        variant="outline"
      >
        <template #trigger="{ disabled, open }">
          <Button
            size="lg"
            variant="outline"
            class="w-full min-w-0 justify-between"
            icon-right="lucide-chevron-down"
            :disabled="disabled"
            :aria-label="t('shiftOverview.cashierShift')"
            :aria-expanded="open"
            aria-haspopup="listbox"
          >
            <span class="block truncate text-start">{{
              selectedShiftLabel || t("shiftOverview.searchShift")
            }}</span>
          </Button>
        </template>
      </Combobox>
      <div
        v-if="list && (list.has_more || list.page > 1)"
        class="flex flex-wrap items-center gap-2 sm:col-span-2 xl:col-span-4"
      >
        <span class="mr-auto text-sm text-ink-gray-5">{{
          t("salesDashboard.page", { page: list.page, total: list.total })
        }}</span>
        <Button
          :disabled="busy || list.page <= 1"
          @click="loadList(list.page - 1, true, true)"
          >{{ t("salesDashboard.previousPage") }}</Button><Button
          :disabled="busy || !list.has_more"
          @click="loadList(list.page + 1, true, true)"
          >{{ t("salesDashboard.nextPage") }}</Button
        >
      </div>
    </section>
    <Alert v-if="shiftSearchError" theme="red" :title="shiftSearchError" />
    <Alert v-if="error" theme="red" :title="error" />
    <LoadingText
      v-if="busy && !report"
      :text="t('common.loading')"
      class="py-12"
    />
    <div
      v-else-if="!report && !error"
      class="card p-10 text-center text-ink-gray-5"
    >
      {{ t("operations.noMatches") }}
    </div>
    <template v-if="report && record">
      <section
        class="card grid divide-y divide-black/10 lg:grid-cols-2 lg:divide-x lg:divide-y-0"
      >
        <div class="p-5">
          <div class="flex items-center gap-2">
            <CalendarDays :size="18" />
            <h2 class="m-0 text-base font-semibold">
              {{ t("shiftOverview.workingDay") }}
            </h2>
            <Badge
              v-if="day"
              :theme="day.closed_at ? 'gray' : 'green'"
              :label="
                t(day.closed_at ? 'operations.closed' : 'operations.open')
              "
            />
          </div>
          <template v-if="day"
            ><div
              class="mt-3 flex flex-wrap items-center justify-between gap-2"
            >
              <p class="m-0 text-xl font-semibold">
                {{ date(day.business_date) }}
              </p>
              <Button
                variant="ghost"
                @click="openReport('working-days', day.id)"
                >{{ t("operations.report.dayTitle") }}</Button
              >
            </div>
            <p class="mb-0 mt-2 text-sm text-ink-gray-5">
              <Button
                v-if="canViewDays"
                variant="ghost"
                class="!h-auto !px-0 font-mono text-teal-800"
                :aria-label="t('operations.dayDetail') + ' ' + reference(day)"
                @click="openDay(day.id)"
                >{{ reference(day) }}</Button><span v-else>{{
                reference(day)
              }}</span>
              · {{ day.opened_by_name || "—" }} · {{ time(day.opened_at) }}
            </p></template
          >
          <p v-else class="mb-0 mt-3 text-sm text-ink-gray-5">
            {{ t("shiftOverview.noDay") }}
          </p>
        </div>
        <div class="p-5">
          <div class="flex items-center gap-2">
            <Monitor :size="18" />
            <h2 class="m-0 text-base font-semibold">
              {{ t("shiftOverview.cashierShift") }}
            </h2>
            <Badge
              :theme="record.closed_at ? 'gray' : 'green'"
              :label="
                t(record.closed_at ? 'operations.closed' : 'operations.open')
              "
            />
          </div>
          <div class="mt-3 flex flex-wrap items-center justify-between gap-2">
            <p class="m-0 text-xl font-semibold">{{ record.profile_name }}</p>
            <Button
              variant="ghost"
              @click="openReport('cashier-shifts', record.id)"
              >{{ t("operations.report.viewReport") }}</Button
            >
          </div>
          <p class="mb-0 mt-2 text-sm text-ink-gray-5">
            <Button
              v-if="canViewShifts"
              variant="ghost"
              class="!h-auto !px-0 font-mono text-teal-800"
              :aria-label="
                t('operations.shiftDetail') + ' ' + reference(record)
              "
              @click="openShift(record.id)"
              >{{ reference(record) }}</Button><span v-else>{{
              reference(record)
            }}</span>
            · {{ record.branch_name }} · {{ record.opened_by_name || "—" }} ·
            {{ time(record.opened_at) }}
          </p>
          <p v-if="record.closed_at" class="mb-0 mt-2 text-sm text-ink-gray-5">
            {{ t("operations.closedAt") }} {{ time(record.closed_at) }} ·
            {{ record.closed_by_name || "—" }}
          </p>
        </div>
      </section>
      <section class="card p-5">
        <div class="mb-4 flex flex-wrap items-center justify-between gap-2">
          <h2 class="m-0 text-base font-semibold">
            {{ t("shiftOverview.performance") }}
          </h2>
          <span class="text-xs text-ink-gray-5"
            >{{
              t("salesDashboard.updated", { time: time(report.generated_at) })
            }}
            · {{ record.base_currency }}</span
          >
        </div>
        <Alert
          v-if="report.totals.incomplete"
          theme="amber"
          :title="t('shiftOverview.incomplete')"
          class="mb-4"
        />
        <div class="grid grid-cols-2 gap-3 xl:grid-cols-4">
          <div
            v-for="metric in metrics"
            :key="metric.label"
            class="min-w-0 rounded-xl border p-4"
            :class="metric.color"
          >
            <p class="m-0 text-sm">{{ metric.label }}</p>
            <p
              class="mb-0 mt-2 break-words text-2xl font-semibold tabular-nums"
            >
              {{ metric.value }}
            </p>
          </div>
        </div>
      </section>
      <div class="grid items-start gap-5 lg:grid-cols-2">
        <div class="space-y-5">
          <section class="card p-5">
            <h2 class="m-0 flex items-center gap-2 text-base font-semibold">
              <Banknote :size="19" />{{ t("shiftOverview.drawer") }}
            </h2>
            <div
              v-for="group in drawers"
              :key="group.currency"
              class="mt-4 border-t border-black/10 pt-4 first-of-type:border-0 first-of-type:pt-0"
            >
              <h3 class="m-0 mb-3 text-sm font-semibold">
                {{ group.currency }}
              </h3>
              <dl class="m-0 space-y-3 text-sm">
                <div class="flex justify-between gap-3">
                  <dt>{{ t("operations.report.openingCash") }}</dt>
                  <dd class="m-0 tabular-nums">
                    {{ money(group.opening, group.currency) }}
                  </dd>
                </div>
                <div class="flex justify-between gap-3">
                  <dt>{{ t("operations.report.cashSales") }}</dt>
                  <dd class="m-0 tabular-nums">
                    {{ money(group.sales, group.currency) }}
                  </dd>
                </div>
                <div class="flex justify-between gap-3">
                  <dt>{{ t("operations.movementKinds.cash_in") }}</dt>
                  <dd class="m-0 text-green-700 tabular-nums">
                    {{ money(group.cashIn, group.currency) }}
                  </dd>
                </div>
                <div class="flex justify-between gap-3">
                  <dt>{{ t("operations.movementKinds.cash_out") }}</dt>
                  <dd class="m-0 text-red-700 tabular-nums">
                    {{ money(group.cashOut, group.currency) }}
                  </dd>
                </div>
                <div class="flex justify-between gap-3 font-semibold">
                  <dt>{{ t("shiftOverview.expectedCash") }}</dt>
                  <dd class="m-0 tabular-nums">
                    {{ money(group.expected, group.currency) }}
                  </dd>
                </div>
              </dl>
              <div
                v-for="drawer in group.rows"
                :key="drawer.payment_type_id"
                class="mt-3 rounded-lg bg-surface-gray-1 p-3 text-sm"
              >
                <div class="flex justify-between gap-2">
                  <span>{{ drawer.payment_type_name }}</span><span
                    class="tabular-nums"
                    >{{ money(drawer.expected_minor, drawer.currency) }}</span
                  >
                </div>
                <div
                  v-if="record.closed_at"
                  class="mt-2 flex flex-wrap justify-between gap-2 text-ink-gray-5"
                >
                  <span
                    >{{ t("operations.declared") }}:
                    {{ money(drawer.declared_minor, drawer.currency) }}</span
                  ><span :class="drawer.variance_minor ? 'text-red-700' : ''"
                    >{{ t("operations.variance") }}:
                    {{ money(drawer.variance_minor, drawer.currency) }}</span
                  >
                </div>
              </div>
            </div>
            <p v-if="!drawers.length" class="mb-0 mt-5 text-sm text-ink-gray-5">
              {{ t("operations.report.noCashDrawers") }}
            </p>
          </section>
          <section class="card p-5">
            <h2 class="m-0 flex items-center gap-2 text-base font-semibold">
              <ArrowDownUp :size="18" />{{ t("shiftOverview.activity") }}
            </h2>
            <div
              v-for="row in report.movements"
              :key="row.id"
              class="mt-4 border-t border-black/5 pt-3 text-sm"
            >
              <div class="flex justify-between gap-3 font-medium">
                <span>{{
                  t("operations.movementKinds." + row.kind)
                }}</span><span
                  :class="
                    row.kind === 'cash_out' ? 'text-red-700' : 'text-green-700'
                  "
                  >{{ money(row.amount_minor, row.currency) }}</span
                >
              </div>
              <p class="mb-0 mt-2 text-ink-gray-5">
                {{ time(row.created_at) }} · {{ row.created_by_name || "—" }}
              </p>
              <p v-if="row.reason" class="mb-0 mt-1 break-words">
                {{ row.reason }}
              </p>
            </div>
            <p
              v-if="!report.movements.length"
              class="mb-0 mt-4 text-sm text-ink-gray-5"
            >
              {{ t("operations.report.noCashMovements") }}
            </p>
          </section>
        </div>
        <div class="space-y-5">
          <section class="card p-5">
            <h2 class="m-0 flex items-center gap-2 text-base font-semibold">
              <ReceiptText :size="18" />{{
                t("operations.report.saleBreakdown")
              }}
            </h2>
            <dl class="mb-0 mt-5 space-y-3 text-sm">
              <div
                v-for="row in breakdown"
                :key="row.label"
                class="flex justify-between gap-3"
              >
                <dt>{{ row.label }}</dt>
                <dd class="m-0 tabular-nums">{{ money(row.value) }}</dd>
              </div>
              <div
                class="flex justify-between gap-3 border-t border-black/10 pt-4 font-semibold"
              >
                <dt>{{ t("salesDashboard.salesRevenue") }}</dt>
                <dd class="m-0 tabular-nums">
                  {{ money(report.totals.revenue) }}
                </dd>
              </div>
            </dl>
          </section>
          <section class="card p-5">
            <h2 class="m-0 flex items-center gap-2 text-base font-semibold">
              <CreditCard :size="18" />{{ t("shiftOverview.payments") }}
            </h2>
            <div
              v-for="group in payments"
              :key="group.currency"
              class="mt-5 border-t border-black/10 pt-4 first-of-type:border-0 first-of-type:pt-0"
            >
              <div
                class="mb-3 flex justify-between gap-3 text-sm font-semibold"
              >
                <span>{{ group.currency }}</span><span class="tabular-nums">{{
                  money(group.total, group.currency)
                }}</span>
              </div>
              <dl class="m-0 space-y-3 text-sm">
                <div
                  v-for="row in group.rows"
                  :key="row.payment_type_id"
                  class="flex justify-between gap-3"
                >
                  <dt>{{ row.payment_type_name }}</dt>
                  <dd class="m-0 tabular-nums">
                    {{ money(row.amount_minor, group.currency) }}
                  </dd>
                </div>
              </dl>
            </div>
            <p
              v-if="!payments.length"
              class="mb-0 mt-4 text-sm text-ink-gray-5"
            >
              {{ t("salesDashboard.noRows") }}
            </p>
          </section>
        </div>
      </div>
    </template>
  </div>
  <OperationSummaryPreview
    v-model:report-type="reportType"
    :report-type-options="reportTypeOptions"
    v-model:paper="paper"
    :paper-options="paperOptions"
    :open="reportOpen"
    :title="reportTitle"
    :html="previewHtml"
    :loading="reportLoading"
    :printing="printing"
    :error="reportError"
    :section-options="sectionOptions"
    @section="toggleSection"
    @close="closeReport"
    @retry="loadReport"
    @print="printReport"
  />
  <ComWorkingDayDetail
    v-if="selectedDayId"
    :working-day-id="selectedDayId"
    @close="closeRelatedDetail"
    @select-shift="openShift"
  />
  <ComCashierShiftDetail
    v-if="selectedShiftId"
    :cashier-shift-id="selectedShiftId"
    @close="closeRelatedDetail"
    @select-day="openDay"
  />
  <OverviewPrintDialogs :flow="print" />
</template>

<script setup lang="ts">
import { Alert, Badge, Button, Dropdown, LoadingText, Select } from "frappe-ui";
import {
  ArrowDownUp,
  Banknote,
  CalendarDays,
  CreditCard,
  Monitor,
  ReceiptText,
} from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import Combobox from "../../components/DebouncedCombobox.vue";
import OverviewPrintDialogs from "./component/OverviewPrintDialogs.vue";
import OperationSummaryPreview from "../operations/components/OperationSummaryPreview.vue";
import ComWorkingDayDetail from "../working_days/components/ComWorkingDayDetail.vue";
import ComCashierShiftDetail from "../cashier_shifts/components/ComCashierShiftDetail.vue";
import { useCashierShiftOverview } from "./composables/useCashierShiftOverview";
const {
  t,
  print,
  exporting,
  exportError,
  exportActions,
  retryExport,
  branch,
  profile,
  status,
  selected,
  branchOptions,
  profileOptions,
  statusOptions,
  shiftOptions,
  selectedShiftLabel,
  shiftSearchError,
  shiftQuery,
  listLoading,
  searchShifts,
  openShiftSearch,
  record,
  day,
  report,
  list,
  busy,
  error,
  metrics,
  breakdown,
  drawers,
  payments,
  money,
  time,
  reference,
  date,
  loadList,
  refresh,
  reportOpen,
  reportLoading,
  reportError,
  previewHtml,
  openReport,
  closeReport,
  reportType,
  reportTypeOptions,
  paper,
  paperOptions,
  printing,
  reportTitle,
  loadReport,
  printReport,
  sectionOptions,
  toggleSection,
  selectedDayId,
  selectedShiftId,
  canViewDays,
  canViewShifts,
  openDay,
  openShift,
  closeRelatedDetail,
} = useCashierShiftOverview();
</script>
