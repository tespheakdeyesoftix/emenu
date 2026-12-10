<template>
  <PageHeader :title="t('nav.products')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading"
      @click="refresh"
    />
    <Dropdown
      v-if="bulk.selectedIds.value.length"
      :options="bulk.actionOptions.value"
      align="end"
      ><template #trigger
        ><Button
          variant="solid"
          size="lg"
          icon-right="lucide-chevron-down"
          :disabled="bulk.busy.value || loading"
          >{{
            t("productBulk.actions", { count: bulk.selectedIds.value.length })
          }}</Button
        ></template
      ></Dropdown
    >
    <PageCreateActions
      v-else
      :actions="[
        {
          label: t('pages.catalog.productForm.addTitle'),
          disabled: store.isReadOnly || opening,
          onClick: openNewProduct,
        },
      ]"
    />
    <Dropdown :options="pageActions" align="end"
      ><template #trigger
        ><Button
          variant="ghost"
          size="lg"
          icon="lucide-ellipsis"
          :aria-label="t('common.moreActions')" /></template
    ></Dropdown>
  </PageHeader>
  <nav
    class="mb-3 flex gap-2 overflow-x-auto pb-1 sm:flex-wrap"
    :aria-label="t('productQuick.title')"
  >
    <Button
      v-for="shortcut in quickFilterOptions"
      :key="shortcut.id"
      size="md"
      :variant="selectedQuickFilter === shortcut.id ? 'solid' : 'subtle'"
      class="shrink-0 !rounded-full !px-4"
      :aria-pressed="selectedQuickFilter === shortcut.id"
      :disabled="bulk.busy.value"
      @click="selectQuickFilter(shortcut.id)"
      >{{ shortcut.label }}</Button
    >
  </nav>
  <section
    class="products-filter-card card mb-5 p-4 sm:p-5"
    :aria-label="t('sales.filters')"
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
          :placeholder="t('productManagement.search')"
          :maxlength="120"
          ><template #prefix><Search :size="16" /></template
        ></TextInput>
      </div>
      <ProductFilterFields
        v-model="filterValues"
        :fields="inlineFilterKeys"
        :choices="filterChoices"
      />
      <div
        ref="filterActions"
        class="ml-auto flex shrink-0 items-center gap-2.5"
      >
        <Button
          variant="subtle"
          size="lg"
          id="products-advanced-filters-button"
          :aria-label="t('sales.advancedFilters')"
          :title="t('sales.advancedFilters')"
          aria-haspopup="dialog"
          :aria-expanded="filtersOpen"
          @click="openFilters"
          ><template #prefix
            ><SlidersHorizontal :size="16" aria-hidden="true" /></template
          ><span class="products-filter-action-label">{{
            t("sales.advancedFilters")
          }}</span
          ><Badge
            v-if="activeOverflowCount"
            :label="String(activeOverflowCount)"
            theme="blue"
        /></Button>
        <Button
          variant="ghost"
          size="lg"
          :disabled="!hasFilters"
          :aria-label="t('pages.orders.clearFilters')"
          :title="t('pages.orders.clearFilters')"
          @click="clearFilters"
          ><template #prefix
            ><RotateCcw :size="15" aria-hidden="true" /></template
          ><span class="products-filter-action-label">{{
            t("pages.orders.clearFilters")
          }}</span></Button
        >
      </div>
    </div>
    <Alert v-if="optionsError" theme="red" :title="optionsError" class="mt-3" />
  </section>
  <Alert
    v-if="bulk.message.value"
    class="mb-4"
    theme="green"
    :title="bulk.message.value"
  />
  <section
    class="card overflow-hidden"
    :aria-busy="loading || opening || bulk.busy.value"
  >
    <LoadingText
      v-if="loading && !products.length"
      :text="t('common.loading')"
      class="p-6"
      role="status"
    />
    <div v-else-if="error" class="p-5">
      <Alert theme="red" :title="error" /><Button
        variant="subtle"
        class="mt-3"
        @click="load(page)"
        >{{ t("common.tryAgain") }}</Button
      >
    </div>
    <div
      v-else-if="!products.length"
      class="grid min-h-64 place-items-center p-6 text-center"
    >
      <div>
        <PackageOpen :size="32" class="mx-auto mb-4 text-ink-gray-4" />
        <h2 class="text-lg font-semibold">
          {{ t("productManagement.empty") }}
        </h2>
        <p class="text-sm text-ink-gray-5">
          {{ t("productManagement.emptyHelp") }}
        </p>
        <Button v-if="hasFilters" variant="subtle" @click="clearFilters">{{
          t("pages.orders.clearFilters")
        }}</Button>
      </div>
    </div>
    <div
      v-else
      class="products-list-container min-w-0"
      :class="{ 'opacity-60': loading || searchPending }"
    >
      <ResponsiveListView
        hide-selection-banner
        v-model:selections="bulk.selectedIds.value"
        :selection-label="t('productBulk.selectPage')"
        card-action
        :columns="columns"
        :rows="products"
        row-key="id"
        :options="{
          selectable: !store.isReadOnly && !bulk.busy.value,
          rowHeight: 72,
          getRowRoute: () => null,
          onRowClick: editProduct,
        }"
        :style="{ minWidth: isMobile ? '0' : minWidth + 'px' }"
        class="products-list-content !w-full p-2"
      >
        <template #cell="{ column, row }">
          <div
            v-if="column.key === 'actions'"
            class="flex justify-end"
            @click.stop
            @keydown.stop
          >
            <Dropdown :options="rowActions(row)" align="end">
              <template #trigger>
                <Button
                  variant="ghost"
                  icon="lucide-ellipsis"
                  :disabled="opening || store.isReadOnly"
                  :aria-label="t('common.moreActions')"
                />
              </template>
            </Dropdown>
          </div>
          <div
            v-else-if="column.key === 'name'"
            class="flex min-w-0 items-center gap-3"
          >
            <Avatar
              :key="row.id + ':' + (row.imageUrl || '')"
              :image="row.imageUrl || undefined"
              :label="row.name"
              size="2xl"
              shape="square"
              theme="gray"
            />
            <Button
              variant="ghost"
              class="min-w-0 !justify-start !p-0 text-start"
              :disabled="opening || store.isReadOnly"
              @click.stop="editProduct(row)"
              ><span class="truncate" :title="row.name">{{
                row.name
              }}</span></Button
            >
          </div>
          <Badge
            v-else-if="column.key === 'isActive'"
            :theme="row.isActive ? 'green' : 'gray'"
            :label="String(cellValue(row, column.key))"
          />
          <span
            v-else-if="column.key === 'priceCents'"
            class="font-semibold tabular-nums"
            >{{ money(Number(row.priceCents)) }}</span
          >
          <div v-else-if="column.key === 'tags'" class="flex flex-wrap gap-1">
            <DocumentTagChip v-for="tag in row.tags" :key="tag.id" :tag="tag" />
          </div>
          <span
            v-else-if="column.key === 'updatedAt'"
            class="block truncate text-sm text-ink-gray-5"
            :title="String(cellValue(row, column.key))"
            >{{ activityLabel(row) }}</span
          >
          <span
            v-else
            class="block truncate text-sm"
            :class="column.key === 'code' ? 'font-mono' : ''"
            :title="String(cellValue(row, column.key))"
            >{{ cellValue(row, column.key) || "—" }}</span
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
          from: (page - 1) * Number(pageSize) + 1,
          to: Math.min(page * Number(pageSize), total),
          total,
        })
      }}</span>
      <div class="flex items-center gap-2">
        <Select
          v-model="pageSize"
          :aria-label="t('categoryList.pageSize')"
          :options="
            ['20', '50', '100'].map((value) => ({
              value,
              label: t('categoryList.perPage', { count: value }),
            }))
          "
          :disabled="loading || searchPending"
          variant="outline"
          class="w-32"
        />
        <Button
          variant="subtle"
          :disabled="loading || searchPending || page === 1"
          @click="load(page - 1)"
          >{{ t("pages.orders.previous") }}</Button
        >
        <span class="px-2 text-sm text-ink-gray-6">{{
          t("pages.orders.page", { page })
        }}</span>
        <Button
          variant="subtle"
          :disabled="loading || searchPending || !hasMore"
          @click="load(page + 1)"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
  </section>
  <ProductSelectionBar
    :bulk="bulk"
    :rows="products"
    :mobile="isMobile"
    :disabled="loading || searchPending"
  />
  <ProductEditorDialog
    ref="editor"
    :categories="options.categories"
    @saved="saved"
    @deleted="saved(false)"
  />
  <ProductBulkActionDialog :bulk="bulk" />
  <BottomSheet
    v-if="mobileAdvancedFilters"
    v-model:open="filtersOpen"
    :title="t('sales.advancedFilters')"
    @after-leave="restoreFilterFocus"
  >
    <form data-no-sheet-drag @submit.prevent="applyFilters">
      <div class="grid gap-4 px-5 pb-5">
        <ProductFilterFields
          v-model="draftFilters"
          :fields="advancedFilterKeys"
          :choices="filterChoices"
          in-modal
        />
      </div>
      <div
        class="sticky bottom-0 grid grid-cols-2 gap-2 border-t border-outline-gray-1 bg-surface-base p-5"
      >
        <Button type="button" @click="filtersOpen = false">{{
          t("common.cancel")
        }}</Button><Button type="submit" variant="solid">{{
          t("pages.reports.apply")
        }}</Button>
      </div>
    </form>
  </BottomSheet>
  <ModalPanel
    v-else
    :open="filtersOpen"
    :title="t('sales.advancedFilters')"
    size="large"
    @close="filtersOpen = false"
  >
    <div class="grid gap-4 sm:grid-cols-2">
      <ProductFilterFields
        v-model="draftFilters"
        :fields="advancedFilterKeys"
        :choices="filterChoices"
        in-modal
      />
    </div>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button @click="filtersOpen = false">{{
          t("common.cancel")
        }}</Button><Button variant="solid" @click="applyFilters">{{
          t("pages.reports.apply")
        }}</Button>
      </div></template
    >
  </ModalPanel>
  <ModalPanel
    :open="columnsOpen"
    :title="t('sales.showHideColumns')"
    @close="columnsOpen = false"
    ><ProductColumnPicker v-model="visibleColumns" /><template #footer
      ><div class="flex justify-end">
        <Button variant="solid" @click="columnsOpen = false">{{
          t("common.close")
        }}</Button>
      </div></template
    ></ModalPanel
  >
  <ModalPanel
    :open="exportOpen"
    :title="t('sales.exportTitle')"
    :close-on-backdrop="!exporting"
    @close="closeExport"
  >
    <div class="space-y-4">
      <Select
        v-model="exportFormat"
        :label="t('sales.exportFormat')"
        :options="[
          { value: 'xlsx', label: 'Excel (.xlsx)' },
          { value: 'csv', label: 'CSV (.csv)' },
        ]"
        :disabled="exporting"
        variant="outline"
      />
      <Select
        v-model="exportScope"
        :label="t('sales.exportScope')"
        :options="[
          {
            value: 'page',
            label: t('productManagement.exportCurrent', {
              count: products.length,
            }),
          },
          {
            value: 'all',
            label: t('productManagement.exportAll', { count: total }),
          },
        ]"
        :disabled="exporting"
        variant="outline"
      />
      <ProductColumnPicker v-model="exportKeys" :disabled="exporting" /><Alert
        v-if="exportError"
        theme="red"
        :title="exportError"
      />
    </div>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button @click="closeExport">{{ t("common.cancel") }}</Button><Button
          variant="solid"
          :loading="exporting"
          :disabled="!exportKeys.length"
          @click="exportProducts"
          >{{ t("sales.exportDownload") }}</Button
        >
      </div></template
    >
  </ModalPanel>
</template>
<script setup lang="ts">
import {
  Alert,
  Avatar,
  Badge,
  BottomSheet,
  Button,
  Dropdown,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import {
  Search,
  PackageOpen,
  SlidersHorizontal,
  RotateCcw,
} from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import DocumentTagChip from "../../components/DocumentTagChip.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";
import ProductEditorDialog from "./components/ProductEditorDialog.vue";
import ProductFilterFields from "./components/ProductFilterFields.vue";
import ProductColumnPicker from "./components/ProductColumnPicker.vue";
import { useProducts } from "./composables/useProducts";
import { useProductBulkActions } from "./composables/useProductBulkActions";
import ProductBulkActionDialog from "./components/ProductBulkActionDialog.vue";
import ProductSelectionBar from "./components/ProductSelectionBar.vue";
const { isMobile } = useWorkspaceShell();
const {
  store,
  t,
  quickFilterOptions,
  selectedQuickFilter,
  selectQuickFilter,
  editor,
  products,
  options,
  loading,
  opening,
  error,
  optionsError,
  page,
  total,
  hasMore,
  pageSize,
  search,
  searchPending,
  filterValues,
  draftFilters,
  filtersOpen,
  columnsOpen,
  visibleColumns,
  columns,
  minWidth,
  exportOpen,
  exporting,
  exportError,
  exportFormat,
  exportScope,
  exportKeys,
  filterRow,
  filterActions,
  inlineFilterKeys,
  advancedFilterKeys,
  filterChoices,
  activeOverflowCount,
  mobileAdvancedFilters,
  restoreFilterFocus,
  activityLabel,
  hasFilters,
  load,
  refresh,
  openNewProduct,
  editProduct,
  rowActions,
  saved,
  openFilters,
  applyFilters,
  clearFilters,
  cellValue,
  exportProducts,
  closeExport,
  pageActions,
  money,
} = useProducts();
const bulk = useProductBulkActions(products, options, async () => {
  await load(1);
});
</script>
<style scoped>
.products-list-container :deep(.products-list-content),
.products-list-container :deep(.products-list-content > .overflow-y-auto) {
  /* The Frappe ListView root owns scrolling for the header and rows together. */
  overflow: visible;
}
.products-filter-card {
  container-type: inline-size;
}
@container (max-width:640px) {
  .products-filter-action-label {
    display: none;
  }
}
</style>
