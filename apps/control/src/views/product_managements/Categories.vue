<template>
  <PageHeader :title="t('nav.productCategories')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading"
      @click="load(1)"
    />
    <PageCreateActions
      :actions="[
        {
          label: t('pages.catalog.categoryManager.add'),
          disabled: store.isReadOnly,
          onClick: () => edit(),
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
  <section
    class="card mb-5 flex min-w-0 items-center gap-2.5 p-4 sm:p-5"
    :aria-label="t('sales.filters')"
  >
    <TextInput
      v-model="search"
      type="search"
      size="lg"
      variant="outline"
      :maxlength="120"
      :placeholder="t('pages.catalog.productCategory.search')"
      :aria-label="t('common.search')"
      class="min-w-0 max-w-[14rem] flex-1"
      ><template #prefix><Search :size="16" /></template
    ></TextInput>
    <Select
      v-model="active"
      :options="choices"
      :aria-label="t('pages.catalog.productStatus.label')"
      size="lg"
      variant="outline"
      class="hidden w-36 sm:block"
    />
    <Select
      v-model="sort"
      :options="sortChoices"
      :aria-label="t('customers.sortBy')"
      size="lg"
      variant="outline"
      class="hidden w-48 md:block"
      ><template #prefix><ArrowDownUp :size="16" /></template
    ></Select>
    <Button
      class="ml-auto md:hidden"
      variant="subtle"
      size="lg"
      icon="lucide-sliders-horizontal"
      :aria-label="t('sales.advancedFilters')"
      @click="filtersOpen = true"
    />
    <Button
      class="shrink-0 md:ml-auto"
      variant="ghost"
      size="lg"
      :disabled="!hasFilters"
      :aria-label="t('pages.orders.clearFilters')"
      :title="t('pages.orders.clearFilters')"
      @click="clearFilters"
      ><template #prefix><RotateCcw :size="15" /></template
      ><span class="hidden lg:inline">{{
        t("pages.orders.clearFilters")
      }}</span></Button
    >
  </section>
  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText
      v-if="loading && !rows.length"
      :text="t('common.loading')"
      class="p-6"
    />
    <div v-else-if="error" class="p-5">
      <Alert :title="error" theme="red" /><Button
        class="mt-3"
        @click="load(1)"
        >{{ t("common.tryAgain") }}</Button
      >
    </div>
    <div v-else-if="!rows.length" class="p-8 text-center text-ink-gray-5">
      {{ t("pages.catalog.categoryManager.emptyTitle") }}
    </div>
    <div v-else :class="{ 'opacity-60': loading || searchPending }">
      <ResponsiveListView
        v-if="view === 'list'"
        :rows="rows"
        :columns="columns"
        row-key="id"
        :options="{ selectable: false, rowHeight: 72, getRowRoute: () => null }"
        class="!w-full p-2"
      >
        <template #cell="{ column, row }">
          <Button
            v-if="column.key === 'name'"
            variant="ghost"
            class="!justify-start !p-0"
            :disabled="store.isReadOnly"
            @click="edit(row)"
            ><span class="truncate" :title="row.nameKm || row.name">{{
              row.nameKm || row.name
            }}</span></Button
          >
          <Badge
            v-else-if="column.key === 'isActive'"
            :theme="row.isActive ? 'green' : 'gray'"
            :label="
              t(
                row.isActive
                  ? 'pages.catalog.productStatus.active'
                  : 'pages.catalog.productStatus.inactive',
              )
            "
          />
          <span
            v-else-if="column.key === 'createdAt'"
            class="text-sm text-ink-gray-5"
            :title="exactDate(row)"
            >{{ timeAgo(row) }}</span
          >
          <div
            v-else-if="column.key === 'actions'"
            class="flex justify-end gap-2"
          >
            <Button
              variant="subtle"
              icon="lucide-pencil"
              :aria-label="t('common.edit') + ' ' + row.name"
              :disabled="store.isReadOnly"
              @click="edit(row)"
            /><Button
              variant="ghost"
              icon="lucide-trash-2"
              :aria-label="t('common.delete') + ' ' + row.name"
              :disabled="!canDelete(row)"
              @click="removing = row"
            />
          </div>
          <span
            v-else
            class="block truncate text-sm"
            :title="String(row[column.key as keyof CategoryRow] ?? '')"
            >{{ row[column.key as keyof CategoryRow] ?? "—" }}</span
          >
        </template>
      </ResponsiveListView>
      <Tree
        v-else
        v-model:expanded="expanded"
        :nodes="treeNodes"
        guides="lines"
        class="p-4"
        :aria-label="t('categoryList.tree')"
      >
        <template #item-label="{ node }">
          <div v-if="node.row" class="flex min-w-0 items-center gap-2">
            <Button
              variant="ghost"
              class="!p-0"
              :disabled="store.isReadOnly"
              @click.stop="edit(node.row as CategoryRow)"
              >{{ node.label }}</Button><Badge
              :theme="(node.row as CategoryRow).isActive ? 'green' : 'gray'"
              :label="String((node.row as CategoryRow).productCount)"
            /><span
              class="hidden text-xs text-ink-gray-5 sm:inline"
              :title="exactDate(node.row as CategoryRow)"
              >{{ timeAgo(node.row as CategoryRow) }}</span
            >
          </div>
          <span v-else-if="node.pending" class="text-sm text-ink-gray-5">{{
            node.label
          }}</span>
          <Button
            v-else
            variant="subtle"
            @click.stop="loadBranch(String(node.parent), Boolean(node.more))"
            >{{ node.label }}</Button
          >
        </template>
        <template #item-suffix="{ node }"
          ><div v-if="node.row" class="flex gap-1" @click.stop>
            <Button
              variant="ghost"
              icon="lucide-pencil"
              :aria-label="t('common.edit') + ' ' + node.label"
              :disabled="store.isReadOnly"
              @click="edit(node.row as CategoryRow)"
            /><Button
              variant="ghost"
              icon="lucide-trash-2"
              :aria-label="t('common.delete') + ' ' + node.label"
              :disabled="!canDelete(node.row as CategoryRow)"
              @click="removing = node.row as CategoryRow"
            /></div
        ></template>
      </Tree>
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
      <div class="flex flex-wrap items-center gap-2">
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
        /><Button
          variant="subtle"
          :disabled="loading || searchPending || page === 1"
          @click="load(page - 1)"
          >{{ t("pages.orders.previous") }}</Button
        ><span class="px-2 text-sm text-ink-gray-6">{{
          t("pages.orders.page", { page })
        }}</span
        ><Button
          variant="subtle"
          :disabled="loading || searchPending || !hasMore"
          @click="load(page + 1)"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
  </section>
  <ModalPanel
    :open="filtersOpen"
    :title="t('sales.advancedFilters')"
    @close="filtersOpen = false"
    ><div class="space-y-4">
      <Select
        v-model="active"
        :options="choices"
        :label="t('pages.catalog.productStatus.label')"
        variant="outline"
      /><Select
        v-model="sort"
        :options="sortChoices"
        :label="t('customers.sortBy')"
        variant="outline"
      />
    </div>
    <template #footer
      ><Button variant="solid" @click="filtersOpen = false">{{
        t("common.close")
      }}</Button></template
    ></ModalPanel
  >
  <ModalPanel
    :open="open"
    :title="
      t(
        editingId
          ? 'productManagement.editCategory'
          : 'pages.catalog.categoryManager.add',
      )
    "
    :close-on-backdrop="!saving"
    mobile-fullscreen
    fit-viewport
    @close="!saving && (open = false)"
  >
    <form id="product-category-form" class="space-y-4" @submit.prevent="save">
      <TextInput
        v-model="draft.nameKm"
        :label="t('productManagement.categoryNameKm')"
        required
        variant="outline"
        size="lg"
        :disabled="saving"
      />
      <TextInput
        v-if="store.business.enableEn"
        v-model="draft.nameEn"
        :label="t('productManagement.categoryNameEn')"
        variant="outline"
        size="lg"
        :disabled="saving"
      />
      <TextInput
        v-if="store.business.enableZh"
        v-model="draft.nameZh"
        :label="t('productManagement.categoryNameZh')"
        variant="outline"
        size="lg"
        :disabled="saving"
      />
      <Select
        v-model="draft.parentId"
        :label="t('productManagement.parentCategory')"
        :options="parentOptions"
        variant="outline"
        size="lg"
        :disabled="saving"
      />
      <Select
        v-model="draft.defaultRevenueGroup"
        :label="t('revenueGroups.categoryDefault')"
        :options="revenueOptions"
        variant="outline"
        size="lg"
        :disabled="saving"
      />
      <p class="m-0 text-xs text-ink-gray-5">
        {{ t("revenueGroups.categoryDefaultHelp") }}
      </p>
      <Select
        v-model="draft.productCodeSeriesId"
        :label="t('productCodes.categorySeries')"
        :options="seriesOptions"
        variant="outline"
        size="lg"
        :disabled="saving"
      />
      <Button
        variant="ghost"
        type="button"
        icon-left="lucide-plus"
        :disabled="saving"
        @click="seriesOpen = true"
        >{{ t("productCodes.create") }}</Button
      >
      <TextInput
        v-model.number="draft.sortOrder"
        :label="t('pages.catalog.productForm.sortOrder')"
        type="number"
        min="0"
        step="1"
        variant="outline"
        size="lg"
        :disabled="saving"
      />
      <ImageUploader
        v-model="draft.images"
        v-model:primary-id="draft.imageMediaId"
        :label="t('productManagement.categoryImage')"
        :max="1"
      />
      <Checkbox
        v-model="draft.isActive"
        :label="t('pages.catalog.productStatus.active')"
        :disabled="saving"
      />
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button :disabled="saving" @click="open = false">{{
          t("common.cancel")
        }}</Button><Button
          type="submit"
          form="product-category-form"
          variant="solid"
          :loading="saving"
          >{{ t("pages.catalog.productForm.save") }}</Button
        >
      </div></template
    >
  </ModalPanel>
  <CreateProductCodeSeriesDialog
    :open="open && seriesOpen"
    :category-name="draft.nameEn || draft.nameKm"
    @close="seriesOpen = false"
    @created="seriesCreated"
  />
  <ModalPanel
    :open="Boolean(removing)"
    :title="t('common.delete')"
    :close-on-backdrop="!deleting"
    @close="!deleting && (removing = null)"
    ><p>
      {{
        t("productManagement.confirmCategoryDelete", {
          name: removing?.nameKm || removing?.name,
        })
      }}
    </p>
    <Alert v-if="deleteError" theme="red" :title="deleteError" /><template
      #footer
      ><div class="flex justify-end gap-2">
        <Button :disabled="deleting" @click="removing = null">{{
          t("common.cancel")
        }}</Button><Button
          variant="solid"
          theme="red"
          :loading="deleting"
          @click="remove"
          >{{ t("common.delete") }}</Button
        >
      </div></template
    ></ModalPanel
  >
</template>
<script setup lang="ts">
import { computed } from "vue";
import {
  Alert,
  Badge,
  Button,
  Checkbox,
  Dropdown,
  Tree,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import { Search, ArrowDownUp, RotateCcw } from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import ImageUploader from "../../components/ImageUploader.vue";
import CreateProductCodeSeriesDialog from "./components/CreateProductCodeSeriesDialog.vue";
import type { CategoryRow } from "./composables/useCategoryList";
import { useProductCategories } from "./composables/useProductCategories";
const {
  store,
  t,
  rows,
  view,
  page,
  total,
  hasMore,
  pageSize,
  active,
  sort,
  choices,
  sortChoices,
  searchPending,
  hasFilters,
  clearFilters,
  pageActions,
  expanded,
  treeNodes,
  loadBranch,
  timeAgo,
  exactDate,
  filtersOpen,
  loading,
  saving,
  error,
  saveError,
  search,
  open,
  editingId,
  draft,
  parentOptions,
  revenueOptions,
  seriesOptions,
  seriesOpen,
  seriesCreated,
  removing,
  deleting,
  deleteError,
  load,
  edit,
  save,
  canDelete,
  remove,
} = useProductCategories();
const columns = computed(() => [
  {
    key: "name",
    label: t("nav.productCategories"),
    width: "minmax(220px,1fr)",
  },
  {
    key: "parentName",
    label: t("productManagement.parentCategory"),
    width: "160px",
  },
  { key: "childCount", label: t("categoryList.children"), width: "100px" },
  {
    key: "createdAt",
    label: t("productManagement.columns.createdAt"),
    width: "150px",
  },
  { key: "productCount", label: t("nav.products"), width: "100px" },
  {
    key: "isActive",
    label: t("pages.catalog.productStatus.label"),
    width: "120px",
  },
  { key: "actions", label: "", width: "100px", align: "end" },
]);
</script>
