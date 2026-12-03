<template>
  <section :aria-label="t('saleDetail.items')" class="min-w-0">
    <div class="mb-3 flex flex-wrap items-center justify-between gap-2">
      <div class="flex items-center gap-3">
        <Checkbox
          class="sm:hidden"
          :model-value="allPageSelected"
          :indeterminate="somePageSelected"
          :disabled="disabled"
          :aria-label="t('saleForm.selectItemsOnPage')"
          @update:model-value="selectPage(Boolean($event))"
        />
        <h3 class="m-0 text-base-semibold text-ink-gray-9">
          {{ t("saleDetail.items") }}
        </h3>
      </div>
      <span class="text-sm text-ink-gray-5">{{
        t("saleDetail.itemCount", { count: itemCount })
      }}</span>
    </div>
    <SaleItemSelectionActions :actions="bulkActions" />
    <div class="overflow-x-auto rounded-lg border border-outline-gray-2">
      <table
        class="block w-full border-collapse text-sm sm:table sm:min-w-[780px]"
      >
        <caption class="sr-only">
          {{
            t("saleForm.itemsHelp")
          }}
        </caption>
        <thead
          class="hidden border-b border-outline-gray-2 bg-surface-gray-2 text-left text-ink-gray-6 sm:table-header-group"
        >
          <tr>
            <th scope="col" class="w-16 p-2">
              <Checkbox
                :model-value="allPageSelected"
                :indeterminate="somePageSelected"
                :disabled="disabled"
                :aria-label="t('saleForm.selectItemsOnPage')"
                @update:model-value="selectPage(Boolean($event))"
              />
            </th>
            <th scope="col" class="min-w-[260px] p-2">
              {{ t("saleDetail.invoiceDescription") }}
            </th>
            <th scope="col" class="w-28 p-2 text-right">
              {{ t("saleDetail.invoiceQuantity") }}
            </th>
            <th scope="col" class="w-32 p-2 text-right">
              {{ t("saleDetail.invoiceUnitPrice") }}
            </th>
            <th scope="col" class="w-40 p-2 text-right">
              {{ t("sales.columns.discount") }}
            </th>
            <th scope="col" class="w-32 p-2 text-right">
              {{ t("saleDetail.invoiceAmount") }}
            </th>
            <th scope="col" class="w-20 p-2">
              <span class="sr-only">{{ t("common.moreActions") }}</span>
            </th>
          </tr>
        </thead>
        <tbody class="block sm:table-row-group">
          <SaleItemRow
            v-for="row in pagedItems"
            :key="row.line.key"
            :line="row.line"
            :index="row.index"
            :selected="selectedKeys.has(row.line.key)"
            @select="selectRow(row.line.key, $event)"
          />
        </tbody>
      </table>
    </div>
    <div class="mt-3 flex flex-wrap items-center justify-between gap-3">
      <Button
        variant="subtle"
        type="button"
        :disabled="disabled || !draft.branchId || draft.lines.length >= 60"
        @click="addPagedItem"
      >
        <template #prefix><Plus :size="15" /></template
        >{{ t("saleForm.addItem") }}
      </Button>
      <div class="flex flex-wrap items-center gap-2">
        <span class="text-xs text-ink-gray-5">{{
          t("sales.showing", {
            from: itemOffset + 1,
            to: itemOffset + pagedItems.length,
            total: draft.lines.length,
          })
        }}</span>
        <Select
          :model-value="String(itemPageSize)"
          :options="itemPageSizeOptions"
          :aria-label="t('saleForm.itemsPerPage')"
          variant="outline"
          class="w-20"
          @update:model-value="setItemPageSize(String($event))"
        />
        <Button
          type="button"
          variant="ghost"
          icon="lucide-chevron-left"
          :disabled="itemPage === 1"
          :aria-label="t('pages.orders.previous')"
          @click="setItemPage(itemPage - 1)"
        />
        <span class="text-xs text-ink-gray-6"
          >{{ itemPage }} / {{ itemPages }}</span
        >
        <Button
          type="button"
          variant="ghost"
          icon="lucide-chevron-right"
          :disabled="itemPage >= itemPages"
          :aria-label="t('pages.orders.next')"
          @click="setItemPage(itemPage + 1)"
        />
      </div>
    </div>
    <SaleItemsBulkEditor :actions="bulkActions" />
  </section>
</template>
<script setup lang="ts">
import { computed } from "vue";
import { Button, Checkbox, Select } from "frappe-ui";
import { Plus } from "lucide-vue-next";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SaleItemRow from "./SaleItemRow.vue";
import { useSaleItemsPaging } from "../../composables/useSaleItemsPaging";
import { useSaleItemsBulkActions } from "../../composables/useSaleItemsBulkActions";
import SaleItemSelectionActions from "./SaleItemSelectionActions.vue";
import SaleItemsBulkEditor from "./SaleItemsBulkEditor.vue";
const { t, draft, currency, disabled, quote, itemCount, addLine } =
  useSaleFormContext();
const {
  pagedItems,
  itemPage,
  itemPageSize,
  itemPageSizeOptions,
  itemPages,
  itemOffset,
  setItemPage,
  setItemPageSize,
  addPagedItem,
} = useSaleItemsPaging(draft, addLine);
const bulkActions = useSaleItemsBulkActions({
  draft,
  currency,
  disabled,
  quote,
  pageLines: computed(() => pagedItems.value.map((row) => row.line)),
});
const {
  selectedKeys,
  allPageSelected,
  somePageSelected,
  selectRow,
  selectPage,
} = bulkActions;
</script>
