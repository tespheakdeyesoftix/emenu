<template>
  <PageHeader :title="t('pages.managePrices.title')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading"
      :disabled="blocked"
      @click="load(data.page)"
    />
  </PageHeader>
  <div
    class="card mb-4 grid gap-3 p-4 sm:grid-cols-[minmax(0,1fr)_minmax(12rem,20rem)]"
  >
    <TextInput
      v-model="search"
      size="lg"
      variant="outline"
      :placeholder="t('menus.searchProducts')"
      :aria-label="t('common.search')"
      :disabled="autosave.pending.value"
      :maxlength="120"
      ><template #prefix><Search :size="16" /></template
    ></TextInput>
    <Combobox
      v-model="categoryId"
      :options="categoryOptions"
      :aria-label="t('pages.catalog.productCategory.label')"
      :placeholder="t('menus.allCategories')"
      trigger="button"
      size="lg"
      variant="outline"
      :disabled="blocked"
    />
  </div>
  <Alert
    v-if="autosave.hasErrors.value"
    theme="red"
    :title="t('managePricePaging.unsaved')"
    :primary-action="{
      label: t('common.tryAgain'),
      onClick: async () => {
        await autosave.flush();
      },
    }"
    class="mb-4"
  />
  <Alert
    v-if="error"
    theme="red"
    :title="error"
    :primary-action="{
      label: t('common.tryAgain'),
      onClick: () => load(data.page),
    }"
    class="mb-4"
  />
  <section
    v-if="(ready && !error) || loading"
    class="card overflow-hidden"
    :aria-busy="loading"
  >
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-b border-outline-gray-2 p-4"
    >
      <span class="text-sm text-ink-gray-5" aria-live="polite">{{
        showing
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
          :disabled="blocked"
          variant="outline"
          class="w-32"
        />
        <Button
          :disabled="blocked || data.page <= 1"
          @click="load(data.page - 1)"
          >{{ t("pages.orders.previous") }}</Button
        >
        <span class="text-sm text-ink-gray-5">{{
          t("pages.orders.page", { page: data.page })
        }}</span>
        <Button
          :disabled="blocked || !data.hasMore"
          @click="load(data.page + 1)"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
    <LoadingText v-if="loading" :text="t('common.loading')" class="p-8" />
    <div v-else class="overflow-x-auto">
      <List
        class="mobile-record-grid w-full [--list-gap:0px]"
        :columns="columns"
        :style="{ minWidth: 16 + options.priceLists.length * 12 + 'rem' }"
      >
        <ListHeader
          class="!h-auto min-h-9 bg-surface-gray-1 py-2 text-ink-gray-7"
        >
          <ListHeaderCell
            class="sticky start-0 z-10 self-stretch bg-surface-gray-1 px-4"
            >{{ t("managePricePaging.product") }}</ListHeaderCell
          >
          <ListHeaderCell
            v-for="list in options.priceLists"
            :key="list.id"
            class="px-2"
            ><span class="block font-semibold">{{ displayListName(list) }}</span
            ><small class="font-normal">{{
              t(
                list.isNormal
                  ? "managePricePaging.requiredColumn"
                  : "managePricePaging.overrideColumn",
              )
            }}</small></ListHeaderCell
          >
        </ListHeader>
        <ListRow v-for="row in rows" :key="row.key">
          <ListCell
            role="rowheader"
            class="sticky start-0 z-10 self-stretch bg-surface-base px-4 font-medium"
            ><span :class="row.portionId ? 'pl-5 text-ink-gray-6' : ''">{{
              row.label
            }}</span></ListCell
          >
          <ListCell
            v-for="list in options.priceLists"
            :key="list.id"
            class="!block px-2 py-2"
            :data-label="displayListName(list)"
          >
            <TextInput
              v-model="autosave.drafts[cell(row, list).key]"
              size="lg"
              variant="outline"
              type="number"
              min="0"
              :step="store.business.currency === 'USD' ? '0.01' : '1'"
              :disabled="loading || store.isReadOnly"
              :placeholder="list.isNormal ? '' : String(normalPrice(row))"
              :aria-label="row.label + ' · ' + displayListName(list)"
              :class="
                autosave.errors[cell(row, list).key]
                  ? '[&_[data-slot=control]]:!border-outline-red-3'
                  : ''
              "
              @input="autosave.queue(cell(row, list))"
              @blur="autosave.persist(cell(row, list).key)"
            />
            <p
              class="mb-0 mt-1 min-h-4 text-xs"
              :class="
                autosave.errors[cell(row, list).key]
                  ? 'text-ink-red-3'
                  : autosave.statuses[cell(row, list).key] === 'saved'
                    ? 'text-ink-green-3'
                    : 'text-ink-gray-5'
              "
            >
              {{ status(row, list) }}
            </p>
          </ListCell>
        </ListRow>
      </List>
      <p v-if="!rows.length" class="p-8 text-center text-sm text-ink-gray-5">
        {{ t("productManagement.empty") }}
      </p>
    </div>
    <div
      v-if="data.total > data.pageSize"
      class="flex flex-wrap items-center justify-between gap-3 border-t border-outline-gray-2 p-4"
    >
      <span class="text-sm text-ink-gray-5">{{ showing }}</span>
      <div class="flex items-center gap-2">
        <Button
          :disabled="blocked || data.page <= 1"
          @click="load(data.page - 1)"
          >{{ t("pages.orders.previous") }}</Button><span
          class="text-sm text-ink-gray-5"
          >{{ t("pages.orders.page", { page: data.page }) }}</span
        ><Button
          :disabled="blocked || !data.hasMore"
          @click="load(data.page + 1)"
          >{{ t("pages.orders.next") }}</Button
        >
      </div>
    </div>
  </section>
</template>
<script setup lang="ts">
import {
  List,
  ListCell,
  ListHeader,
  ListHeaderCell,
  ListRow,
} from "frappe-ui/list";
import { Alert, Button, Select, TextInput, LoadingText } from "frappe-ui";
import { Search } from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import Combobox from "../../components/DebouncedCombobox.vue";
import { useManageProductPrices } from "./composables/useManageProductPrices";
const {
  store,
  t,
  search,
  categoryId,
  pageSize,
  options,
  data,
  loading,
  error,
  ready,
  rows,
  columns,
  cell,
  normalPrice,
  categoryOptions,
  showing,
  status,
  autosave,
  load,
  blocked,
  displayListName,
} = useManageProductPrices();
</script>
