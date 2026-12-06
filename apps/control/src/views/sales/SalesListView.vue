<template>
  <PageHeader :title="t(pendingOnly ? 'nav.pendingSales' : 'nav.salesList')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading"
      @click="refresh"
    />
    <PageCreateActions
      :actions="[{ label: t('sales.addNew'), onClick: openNewSale }]"
    />
    <Dropdown :options="pageActions" align="end">
      <template #trigger>
        <Button
          variant="ghost"
          size="lg"
          icon="lucide-ellipsis"
          :aria-label="t('common.moreActions')"
          :title="t('common.moreActions')"
        />
      </template>
    </Dropdown>
  </PageHeader>

  <section
    class="sales-filter-card card p-4 sm:p-5"
    :aria-label="t('sales.filters')"
    data-sales-filters
  >
    <div ref="filterRow" class="flex min-w-0 flex-nowrap items-center gap-2.5">
      <div class="min-w-0 max-w-[14rem] flex-1">
        <TextInput
          v-model="search"
          type="search"
          size="lg"
          variant="outline"
          class="w-full min-w-0"
          :aria-label="t('common.search')"
          :placeholder="t('sales.searchShort')"
          :maxlength="120"
        >
          <template #prefix><Search :size="16" aria-hidden="true" /></template>
        </TextInput>
      </div>
      <SalesFilterFields
        v-model="filterValues"
        :fields="inlineFilterKeys"
        :choices="filterChoices"
      />
      <div
        ref="filterActions"
        class="ml-auto flex shrink-0 items-center gap-2.5"
      >
        <Button
          id="sales-advanced-filters-button"
          variant="subtle"
          size="lg"
          class="shrink-0"
          :aria-label="t('sales.advancedFilters')"
          :title="t('sales.advancedFilters')"
          aria-haspopup="dialog"
          :aria-controls="
            advancedFiltersOpen ? 'sales-advanced-filter-options' : undefined
          "
          :aria-expanded="advancedFiltersOpen"
          @click="openAdvancedFilters"
        >
          <template #prefix
            ><SlidersHorizontal :size="16" aria-hidden="true"
          /></template>
          <span class="sales-filter-action-label">{{
            t("sales.advancedFilters")
          }}</span>
          <Badge
            v-if="activeOverflowCount"
            :label="String(activeOverflowCount)"
            theme="blue"
          />
        </Button>
        <Button
          variant="ghost"
          size="lg"
          class="shrink-0"
          :disabled="!hasFilters"
          :aria-label="t('pages.orders.clearFilters')"
          :title="t('pages.orders.clearFilters')"
          @click="clearFilters"
        >
          <template #prefix
            ><RotateCcw :size="15" aria-hidden="true"
          /></template>
          <span class="sales-filter-action-label">{{
            t("pages.orders.clearFilters")
          }}</span>
        </Button>
      </div>
    </div>
    <div
      v-if="optionsError"
      class="mt-3 flex flex-wrap items-center gap-2 text-sm text-ink-red-4"
      role="alert"
    >
      <span>{{ optionsError }}</span
      ><Button variant="ghost" :loading="optionsLoading" @click="loadOptions">{{
        t("common.tryAgain")
      }}</Button>
    </div>
  </section>

  <section class="card mt-5 overflow-hidden" :aria-busy="loading">
    <LoadingText
      v-if="loading"
      :text="t('common.loading')"
      role="status"
      class="sr-only"
    />
    <div v-if="error" class="p-5">
      <Alert theme="red" :title="error" />
      <Button variant="subtle" class="mt-3" @click="load(page)">{{
        t("common.tryAgain")
      }}</Button>
    </div>
    <div
      v-else-if="loading && !sales.length"
      class="space-y-4 p-5"
      aria-hidden="true"
    >
      <div
        v-for="row in 6"
        :key="row"
        class="h-12 animate-pulse rounded-lg bg-surface-gray-2"
      />
    </div>
    <div
      v-else-if="!sales.length"
      class="flex flex-col items-center px-6 py-16 text-center"
    >
      <div class="mb-4 rounded-2xl bg-surface-gray-2 p-4 text-ink-gray-5">
        <ReceiptText :size="26" />
      </div>
      <h3 class="m-0 text-lg font-semibold text-ink-gray-9">
        {{
          hasFilters
            ? t("sales.noMatches")
            : t(pendingOnly ? "sales.noPendingSales" : "sales.noSales")
        }}
      </h3>
      <p class="mb-0 mt-2 text-sm text-ink-gray-5">
        {{
          hasFilters
            ? t("sales.adjustFilters")
            : t(pendingOnly ? "sales.noPendingSalesHelp" : "sales.noSalesHelp")
        }}
      </p>
      <Button
        v-if="hasFilters"
        variant="subtle"
        class="mt-5"
        @click="clearFilters"
        >{{ t("pages.orders.clearFilters") }}</Button
      >
    </div>
    <div v-else class="overflow-x-auto" :class="{ 'opacity-60': loading }">
      <ResponsiveListView
        card-action
        :columns="saleColumns"
        :rows="sales"
        row-key="id"
        :options="saleListOptions"
        :style="{ minWidth: gridMinWidth + 'px' }"
        class="!w-full p-2 [&_button:focus-visible]:outline [&_button:focus-visible]:outline-2 [&_button:focus-visible]:-outline-offset-2 [&_button:focus-visible]:outline-outline-gray-4"
      >
        <template #cell="{ column, row, item }">
          <span
            v-if="column.key === 'id'"
            class="block truncate font-mono text-sm font-medium"
            :title="fullSaleReference(row)"
            >{{ saleReferenceLabel(row) }}</span
          >
          <span
            v-else-if="column.key === 'sale_id'"
            class="block truncate font-mono text-sm"
            :title="row.id"
            >{{ row.id.slice(-8) }}</span
          >
          <div v-else-if="column.key === 'profile_name'" class="min-w-0">
            <p class="m-0 truncate text-base-medium" :title="row.profile_name">
              {{ row.profile_name }}
            </p>
            <p
              v-if="!visibleColumns.includes('branch_name')"
              class="m-0 mt-1 truncate text-sm text-ink-gray-5"
              :title="row.branch_name"
            >
              {{ row.branch_name }}
            </p>
          </div>
          <span
            v-else-if="column.key === 'activity_at'"
            class="block truncate text-sm text-ink-gray-5"
            :title="activityTitle(row)"
            >{{ activityLabel(row) }}</span
          >
          <Badge
            v-else-if="column.key === 'status'"
            :theme="row.payment_status === 'partially_paid' ? 'amber' : statusTheme(row)"
            :label="row.payment_status === 'partially_paid' ? t('saleForm.paymentStatuses.partially_paid') : t('selling.statuses.' + displaySaleStatus(row))"
          />
          <span
            v-else-if="columnKind(column.key) === 'money'"
            class="block text-right text-base-semibold tabular-nums"
            >{{ formatPosAmount(Number(item ?? 0), row.currency) }}</span
          >
          <span
            v-else
            class="block truncate text-base"
            :title="String(cellValue(row, column.key))"
            >{{
              cellValue(row, column.key) ||
              (cellValue(row, column.key) === 0 ? "0" : "—")
            }}</span
          >
        </template>
      </ResponsiveListView>
    </div>
    <div
      v-if="total && !error"
      class="flex flex-wrap items-center justify-between gap-3 border-t border-outline-gray-1 px-5 py-4"
    >
      <span class="text-sm text-ink-gray-5" aria-live="polite">{{
        t("sales.showing", {
          from: (page - 1) * pageSize + 1,
          to: Math.min(page * pageSize, total),
          total,
        })
      }}</span>
      <div class="flex items-center gap-2">
        <Button
          variant="subtle"
          :disabled="loading || page === 1"
          @click="load(page - 1)"
          >{{ t("pages.orders.previous") }}</Button
        >
        <span class="px-2 text-sm text-ink-gray-6">{{
          t("pages.orders.page", { page })
        }}</span>
        <Button
          variant="subtle"
          :disabled="loading || !hasMore"
          @click="load(page + 1)"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
  </section>

  <ComSaleDetail
    v-if="selectedSaleId"
    :sale-id="selectedSaleId"
    navigation-enabled
    edit-enabled
    :can-previous="canPreviousSale"
    :can-next="canNextSale"
    :navigation-loading="navigationLoading"
    :navigation-error="navigationError"
    @previous="previousSale"
    @next="nextSale"
    @close="closeSaleDetail"
    @select="openSaleDetail"
    @edit="editSale"
    @record-payment="editSale($event, true)"
    @cancelled="saleSaved"
  />
  <ComSaleForm
    v-if="saleFormOpen"
    :sale-id="editingSaleId || undefined"
    :start-with-payment="startWithPayment"
    @close="closeSaleForm"
    @saved="saleSaved"
  />

  <BottomSheet
    v-if="mobileAdvancedFilters"
    v-model:open="advancedFiltersOpen"
    :title="t('sales.advancedFilters')"
    @after-leave="restoreAdvancedFilterFocus"
  >
    <form
      id="sales-advanced-filter-options"
      data-no-sheet-drag
      @submit.prevent="applyAdvancedFilters"
    >
      <div class="grid gap-4 px-5 pb-5 pt-2">
        <SalesFilterFields
          v-model="advancedDraft"
          :fields="advancedFilterKeys"
          :choices="advancedFilterChoices"
          in-modal
          in-sheet
        />
      </div>
      <div
        class="sticky bottom-0 grid grid-cols-2 gap-2 border-t border-outline-gray-1 bg-surface-base px-5 pt-4 pb-[max(1rem,env(safe-area-inset-bottom))]"
      >
        <Button
          type="button"
          variant="subtle"
          size="lg"
          @click="advancedFiltersOpen = false"
          >{{ t("common.cancel") }}</Button
        >
        <Button type="submit" variant="solid" size="lg">{{
          t("pages.reports.apply")
        }}</Button>
      </div>
    </form>
  </BottomSheet>
  <ModalPanel
    v-else
    :open="advancedFiltersOpen"
    :title="t('sales.advancedFilters')"
    size="large"
    @close="advancedFiltersOpen = false"
  >
    <div id="sales-advanced-filter-options" class="grid gap-4 sm:grid-cols-2">
      <SalesFilterFields
        v-model="advancedDraft"
        :fields="advancedFilterKeys"
        :choices="advancedFilterChoices"
        in-modal
      />
    </div>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" @click="advancedFiltersOpen = false">{{
          t("common.cancel")
        }}</Button>
        <Button variant="solid" @click="applyAdvancedFilters">{{
          t("pages.reports.apply")
        }}</Button>
      </div>
    </template>
  </ModalPanel>

  <ModalPanel
    :open="columnsOpen"
    :title="t('sales.showHideColumns')"
    size="large"
    @close="columnsOpen = false"
  >
    <SalesColumnPicker v-model="visibleColumns" />
    <template #footer
      ><div class="flex justify-end">
        <Button variant="solid" @click="columnsOpen = false">{{
          t("common.close")
        }}</Button>
      </div></template
    >
  </ModalPanel>

  <ModalPanel
    :open="exportOpen"
    :title="t('sales.exportTitle')"
    size="large"
    :close-on-backdrop="!exporting"
    @close="closeExport"
  >
    <div class="space-y-5">
      <div class="grid gap-4 sm:grid-cols-2">
        <Select
          v-model="exportFormat"
          size="lg"
          variant="outline"
          :label="t('sales.exportFormat')"
          :disabled="exporting"
          :options="[
            { value: 'xlsx', label: 'Excel (.xlsx)' },
            { value: 'csv', label: 'CSV (.csv)' },
          ]"
        />
        <Select
          v-model="exportScope"
          size="lg"
          variant="outline"
          :label="t('sales.exportScope')"
          :disabled="exporting"
          :options="[
            {
              value: 'page',
              label: t('sales.exportCurrent', {
                count: exportContext.rows.length,
              }),
            },
            {
              value: 'all',
              label: t('sales.exportAll', { count: exportContext.total }),
            },
          ]"
        />
      </div>
      <p class="m-0 text-sm text-ink-gray-5">{{ t("sales.exportHelp") }}</p>
      <SalesColumnPicker
        v-model="exportColumns"
        :disabled="exporting"
        :reset-keys="visibleColumns"
        reset-label="sales.useVisibleColumns"
      />
      <p
        v-if="exporting"
        class="m-0 text-sm text-ink-gray-6"
        role="status"
        aria-live="polite"
      >
        {{
          t("sales.exportProgress", {
            count: exportProgress,
            total:
              exportScope === "all"
                ? exportContext.total
                : exportContext.rows.length,
          })
        }}
      </p>
      <Alert v-if="exportError" theme="red" :title="exportError" />
    </div>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" @click="closeExport">{{
          t("common.cancel")
        }}</Button>
        <Button
          variant="solid"
          :loading="exporting"
          :disabled="!exportColumns.length"
          @click="exportSales"
        >
          <template #prefix><Download :size="16" /></template
          >{{ t("sales.exportDownload") }}
        </Button>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import {
  Alert,
  Badge,
  BottomSheet,
  Button,
  Dropdown,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import { Download, ReceiptText, RotateCcw, Search, SlidersHorizontal } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../components/ModalPanel.vue";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import ComSaleDetail from "./component/ComSaleDetail.vue";
import ComSaleForm from "./component/ComSaleForm.vue";
import SalesColumnPicker from "./component/SalesColumnPicker.vue";
import SalesFilterFields from "./component/SalesFilterFields.vue";
import { useSalesList } from "./composables/useSalesList";

const props = withDefaults(defineProps<{ pendingOnly?: boolean }>(), {
  pendingOnly: false,
});
const { t } = useI18n();
const {
  search,
  hasFilters,
  filterValues,
  filterChoices,
  filterRow,
  filterActions,
  inlineFilterKeys,
  activeOverflowCount,
  optionsError,
  optionsLoading,
  loadOptions,
  clearFilters,
  advancedFiltersOpen,
  mobileAdvancedFilters,
  advancedDraft,
  advancedFilterKeys,
  advancedFilterChoices,
  openAdvancedFilters,
  applyAdvancedFilters,
  restoreAdvancedFilterFocus,
  columnsOpen,
  visibleColumns,
  saleColumns,
  gridMinWidth,
  saleListOptions,
  selectedSaleId,
  canPreviousSale,
  canNextSale,
  navigationLoading,
  navigationError,
  previousSale,
  nextSale,
  openSaleDetail,
  closeSaleDetail,
  columnKind,
  cellValue,
  activityTitle,
  activityLabel,
  statusTheme,
  formatPosAmount,
  fullSaleReference,
  saleReferenceLabel,
  displaySaleStatus,
  exportOpen,
  exporting,
  exportFormat,
  exportScope,
  exportColumns,
  exportContext,
  exportProgress,
  exportError,
  closeExport,
  exportSales,
  sales,
  pageSize,
  page,
  total,
  hasMore,
  loading,
  error,
  load,
  refresh,
  pageActions,
  saleFormOpen,
  editingSaleId,
  startWithPayment,
  openNewSale,
  editSale,
  closeSaleForm,
  saleSaved,
} = useSalesList(props.pendingOnly);
</script>

<style scoped>
.sales-filter-card {
  container-type: inline-size;
}
@container (max-width: 640px) {
  .sales-filter-action-label {
    display: none;
  }
}
</style>
