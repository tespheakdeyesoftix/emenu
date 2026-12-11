<template>
  <ModalPanel
    :open="productOpen"
    :close-on-backdrop="false"
    size="large"
    mobile-fullscreen
    fit-viewport
    :title="
      t(
        editingProductId
          ? 'pages.catalog.productForm.editTitle'
          : 'pages.catalog.productForm.addTitle',
      )
    "
    @close="!formBusy && dismissProduct()"
  >
    <template #header-actions>
      <Dropdown :options="duplicateActions" align="end">
        <template #trigger>
          <Button variant="ghost" icon="lucide-ellipsis" :disabled="formBusy" :aria-label="t('common.moreActions')" />
        </template>
      </Dropdown>
    </template>
    <form
      id="catalog-product-form"
      class="product-editor min-w-0"
      novalidate
      @submit.prevent="submitProduct"
    >
      <SettingsTabs
        v-model="productTab"
        :tabs="productTabs"
        :label="t('pages.catalog.productTabs.label')"
        class="product-editor-tabs"
      >
        <TabPanel
          as="section"
          :force-mount="true"
          value="details"
          data-product-tab="details"
          class="data-[state=inactive]:hidden space-y-4"
        >
          <ProductFormSection
            :icon="Package"
            :title="t('pages.catalog.productForm.identity')"
          >
            <div class="grid gap-4 sm:grid-cols-2">
              <label class="sm:col-span-2"
                ><span class="label">{{
                  t("pages.catalog.productForm.nameKm")
                }}</span
                ><TextInput
                  size="lg"
                  variant="outline"
                  v-model="newProduct.nameKm"
                  required
                  lang="km"
                  placeholder="ឧ. ប៊ឺហ្គឺសាច់គោ"
              /></label>
              <label v-if="store.business.enableEn"
                ><span class="label">{{
                  t("pages.catalog.productForm.nameEn")
                }}</span
                ><TextInput
                  size="lg"
                  variant="outline"
                  v-model="newProduct.nameEn"
                  placeholder="e.g. Beef burger"
              /></label>
              <label v-if="store.business.enableZh"
                ><span class="label">{{
                  t("pages.catalog.productForm.nameZh")
                }}</span
                ><TextInput
                  size="lg"
                  variant="outline"
                  v-model="newProduct.nameZh"
                  lang="zh"
                  placeholder="例如：牛肉汉堡"
              /></label>
              <label
                ><span class="label">{{
                  t("pages.catalog.productForm.code")
                }}</span
                ><TextInput
                  size="lg"
                  variant="outline"
                  v-model.trim="newProduct.code"
                  class="uppercase"
                  maxlength="64"
                  autocomplete="off"
                  placeholder="ឧ. BURGER-001"
                /><small
                  v-if="inheritedProductCodeSeries && !newProduct.code"
                  class="mt-2 block text-sm text-ink-gray-6"
                  >{{
                    t("productCodes.generatedOnSave", {
                      name: inheritedProductCodeSeries.name,
                    })
                  }}</small
                ></label
              >
              <Select
                :model-value="newProduct.isActive ? 'active' : 'inactive'"
                @update:model-value="newProduct.isActive = $event === 'active'"
                :label="t('pages.catalog.productStatus.label')"
                :options="[
                  {
                    label: t('pages.catalog.productStatus.active'),
                    value: 'active',
                  },
                  {
                    label: t('pages.catalog.productStatus.inactive'),
                    value: 'inactive',
                  },
                ]"
                size="lg"
                variant="outline"
                :disabled="saving"
              />
            </div>
          </ProductFormSection>
          <ProductFormSection
            :icon="FolderTree"
            :title="t('pages.catalog.productForm.organization')"
          >
            <div class="grid gap-4 sm:grid-cols-2">
              <div>
                <label for="catalog-product-category" class="label">
                  {{ t("pages.catalog.productCategory.label") }}
                  <span class="text-red-600" aria-hidden="true">*</span>
                </label>
                <Button
                  variant="outline"
                  size="lg"
                  id="catalog-product-category"
                  ref="categoryButton"
                  type="button"
                  class="w-full !justify-between text-start"
                  aria-haspopup="dialog"
                  :aria-expanded="categoryPickerOpen"
                  @click="openCategoryPicker"
                >
                  <span class="truncate">
                    {{
                      selectedCategory
                        ? categoryLabel(selectedCategory)
                        : t("pages.catalog.productCategory.choose")
                    }}
                  </span>
                  <template #suffix
                    ><ChevronDown
                      :size="16"
                      class="shrink-0"
                      aria-hidden="true"
                  /></template>
                </Button>
              </div>
              <div>
                <Select
                  v-model="newProduct.revenueGroup"
                  size="lg"
                  variant="outline"
                  :label="t('revenueGroups.label')"
                  :placeholder="t('revenueGroups.choose')"
                  :options="revenueGroupOptions"
                  :required="!inheritedRevenueGroup"
                  :disabled="
                    saving ||
                    revenueGroupsLoading ||
                    Boolean(revenueGroupsError)
                  "
                />
                <p
                  v-if="inheritedRevenueGroup && !newProduct.revenueGroup"
                  class="m-0 mt-2 text-sm text-ink-gray-6"
                >
                  {{
                    t("revenueGroups.inheritedHelp", {
                      name: inheritedRevenueGroup.name,
                    })
                  }}
                </p>
                <LoadingText
                  v-if="revenueGroupsLoading"
                  :text="t('common.loading')"
                  role="status"
                  class="mt-2"
                />
                <Alert
                  v-else-if="revenueGroupsError"
                  theme="red"
                  :description="revenueGroupsError"
                  :primary-action="{
                    label: t('common.tryAgain'),
                    onClick: loadRevenueGroups,
                  }"
                  class="mt-2"
                />
                <p
                  v-else-if="!revenueGroupOptions.length"
                  class="m-0 mt-2 text-sm text-ink-gray-6"
                >
                  {{ t("revenueGroups.noActive") }}
                </p>
              </div>
              <Select
                v-model="newProduct.productType"
                :label="t('productService.productType')"
                :options="productTypeOptions"
                size="lg"
                variant="outline"
                :disabled="saving"
              />
              <div v-if="store.canAccessPage('menus')" class="min-w-0">
                <span class="label">{{ t("nav.menus") }}</span>
                <Button
                  variant="outline"
                  size="lg"
                  ref="menuButton"
                  type="button"
                  class="w-full !justify-between text-start"
                  :disabled="saving"
                  aria-haspopup="dialog"
                  :aria-expanded="menuPickerOpen"
                  @click="menuPickerOpen = true"
                >
                  <span class="truncate"
                    >{{ t("menus.choose") }} ·
                    {{
                      t("menus.selected", { count: productMenuIds.length })
                    }}</span
                  >
                  <template #suffix
                    ><ChevronDown
                      :size="16"
                      class="shrink-0"
                      aria-hidden="true"
                  /></template>
                </Button>
              </div>
              <ProductTagPicker
                v-model="newProduct.tagIds"
                class="sm:col-span-2 border-t border-outline-gray-1 pt-4"
                :disabled="saving || store.isReadOnly"
              />
            </div>
          </ProductFormSection>
        </TabPanel>
        <TabPanel
          as="section"
          :force-mount="true"
          value="presentation"
          data-product-tab="presentation"
          class="data-[state=inactive]:hidden space-y-4"
        >
          <ProductFormSection
            :icon="Image"
            :title="t('pages.catalog.productForm.media')"
          >
            <div class="space-y-5">
              <ImageUploader
                v-model="newProduct.images"
                v-model:primary-id="newProduct.primaryMediaId"
                :label="t('pages.catalog.productForm.photos')"
                :max="5"
              />
              <label class="block border-t border-outline-gray-1 pt-4">
                <span class="label">{{
                  t("pages.catalog.productForm.description")
                }}</span>
                <Textarea
                  size="lg"
                  variant="outline"
                  v-model="newProduct.description"
                  class="resize-none"
                  :rows="3"
                />
              </label>
            </div>
          </ProductFormSection>
          <ProductFormSection
            :icon="Eye"
            :title="t('pages.catalog.productForm.visibility')"
          >
            <div class="grid gap-4 sm:grid-cols-2">
              <Checkbox
                v-model="newProduct.isAvailable"
                :label="t('pages.catalog.productForm.publish')"
                :disabled="saving"
                class="product-option"
              />
              <Checkbox
                v-model="newProduct.isFeatured"
                :label="t('pages.catalog.productForm.featured')"
                :disabled="saving"
                class="product-option"
              />
              <label
                ><span class="label">{{
                  t("pages.catalog.productForm.sortOrder")
                }}</span
                ><TextInput
                  size="lg"
                  variant="outline"
                  v-model.number="newProduct.sortOrder"
                  type="number"
                  min="0"
                  step="1"
              /></label>
              <label
                ><span class="label">{{
                  t("pages.catalog.productRating")
                }}</span
                ><TextInput
                  size="lg"
                  variant="outline"
                  v-model.number="newProduct.rating"
                  type="number"
                  min="0"
                  max="5"
                  step="0.1"
                  placeholder="4.9"
                />
                <small class="mt-1 block text-xs text-black/40">
                  {{ t("pages.catalog.productRatingHelp") }}
                </small></label
              >
            </div>
          </ProductFormSection>
        </TabPanel>
        <TabPanel
          as="section"
          :force-mount="true"
          value="prices"
          data-product-tab="prices"
          class="data-[state=inactive]:hidden space-y-4"
        >
          <ProductFormSection
            :icon="Banknote"
            :title="t('pages.catalog.productForm.basePrice')"
          >
            <div class="grid gap-4 sm:grid-cols-2">
              <label class="block"
                ><span class="label">{{
                  newProduct.portions.length
                    ? t("pages.catalog.productForm.minimumPrice")
                    : t("pages.catalog.productForm.price") +
                      " · " +
                      store.business.currency
                }}</span
                ><TextInput
                  size="lg"
                  variant="outline"
                  v-model.number="newProduct.priceCents"
                  type="number"
                  min="0"
                  :step="store.business.currency === 'USD' ? '0.01' : '1'"
                  required
                  :disabled="newProduct.portions.length > 0"
                />
                <small
                  v-if="newProduct.portions.length"
                  class="mt-1 block text-xs text-black/40"
                >
                  តម្លៃអតិបរមា៖ {{ money(productMaxPrice) }}
                </small></label
              >
              <label>
                <span class="label">{{
                  t("pages.catalog.productForm.unit")
                }}</span>
                <TextInput
                  size="lg"
                  variant="outline"
                  v-model.trim="newProduct.unit"
                  maxlength="40"
                  :placeholder="t('pages.catalog.productForm.unitPlaceholder')"
                />
              </label>
              <label>
                <span class="label">{{ t('productService.duration') }}</span>
                <TextInput
                  v-model.number="newProduct.serviceDurationMin"
                  type="number"
                  min="1"
                  step="1"
                  :max="Number.MAX_SAFE_INTEGER"
                  size="lg"
                  variant="outline"
                  :disabled="saving"
                />
              </label>
            </div>
          </ProductFormSection>
          <ProductFormSection
            :icon="Layers"
            :title="t('pages.catalog.productForm.portions')"
          >
            <PortionEditor
              v-model="newProduct.portions"
              :enable-en="store.business.enableEn"
              :enable-zh="store.business.enableZh"
              :currency="store.business.currency"
            />
          </ProductFormSection>
          <ProductFormSection
            :icon="ListFilter"
            :title="t('pages.catalog.productForm.priceLists')"
          >
            <div class="overflow-x-auto">
              <div
                v-if="
                  activePriceLists.length === 1 &&
                  store.canAccessPage('priceLists')
                "
                class="mb-4 flex flex-col gap-3 rounded-2xl border border-dashed border-black/10 bg-white p-4 text-xs leading-5 text-black/50 sm:flex-row sm:items-center sm:justify-between"
              >
                <span> បង្កើតបញ្ជីតម្លៃបន្ថែម ដើម្បីកំណត់តម្លៃពិសេសសម្រាប់មុខម្ហូបនេះ។ </span>
                <Button
                  route="/price-lists"
                  variant="outline"
                  class="shrink-0"
                  @click="closeProduct"
                >
                  បង្កើតបញ្ជីតម្លៃ
                </Button>
              </div>
              <List
                class="w-full [--list-gap:0px] rounded-4 border border-outline-gray-1 bg-surface-base"
                :columns="priceColumns"
                :style="{ minWidth: 10 + activePriceLists.length * 11 + 'rem' }"
              >
                <ListHeader
                  class="!h-auto min-h-9 bg-surface-gray-1 py-2 text-ink-gray-7"
                >
                  <ListHeaderCell class="px-2">គោលដៅតម្លៃ</ListHeaderCell>
                  <ListHeaderCell
                    v-for="list in activePriceLists"
                    :key="list.id"
                    class="px-2"
                  >
                    {{ displayPriceListName(list.name) }}
                  </ListHeaderCell>
                </ListHeader>

                <ListRow v-for="row in productPricingRows" :key="row.targetKey">
                  <ListCell role="rowheader" class="px-2 font-medium">{{
                    row.label
                  }}</ListCell>
                  <ListCell
                    v-for="list in activePriceLists"
                    :key="list.id"
                    class="!block px-2 py-2"
                  >
                    <div
                      v-if="list.isNormal"
                      class="rounded-xl bg-white px-3 py-2 font-bold"
                    >
                      {{ money(row.normalPrice) }}
                    </div>
                    <div v-else class="min-w-40">
                      <label
                        class="mb-2 flex cursor-pointer items-center gap-2 text-[11px] font-bold text-black/55"
                      >
                        <Checkbox
                          type="checkbox"
                          class="size-4 accent-black"
                          :model-value="
                            priceOverrideEnabled(list.id, row.targetKey)
                          "
                          @change="togglePriceOverride(list.id, row, $event)"
                        />
                        ប្រើតម្លៃផ្ទាល់ខ្លួន
                      </label>
                      <TextInput
                        size="lg"
                        variant="outline"
                        v-model.number="
                          priceDrafts[priceDraftKey(list.id, row.targetKey)]
                        "
                        type="number"
                        min="0"
                        :step="store.business.currency === 'USD' ? '0.01' : '1'"
                        class="!rounded-xl !px-3 !py-2"
                        :disabled="
                          !priceOverrideEnabled(list.id, row.targetKey)
                        "
                        :placeholder="String(row.normalPrice)"
                      />
                      <small
                        v-if="!priceOverrideEnabled(list.id, row.targetKey)"
                        class="mt-1 block text-[10px] text-black/35"
                        >ប្រើតម្លៃធម្មតា {{ money(row.normalPrice) }}</small
                      >
                    </div>
                  </ListCell>
                </ListRow>
              </List>
            </div>
          </ProductFormSection>
        </TabPanel>
        <TabPanel
          as="section"
          :force-mount="true"
          value="modifiers"
          data-product-tab="modifiers"
          class="data-[state=inactive]:hidden"
        >
          <ProductFormSection
            :icon="SlidersHorizontal"
            :title="t('pages.catalog.productTabs.modifiers')"
            :description="t('pages.catalog.productForm.modifiersHelp')"
          >
            <ModifierGroupEditor
              v-model="newProduct.modifierGroups"
              :enable-en="store.business.enableEn"
              :enable-zh="store.business.enableZh"
              :currency="store.business.currency"
            />
          </ProductFormSection>
        </TabPanel>
        <TabPanel
          as="section"
          :force-mount="true"
          value="pos"
          data-product-tab="pos"
          class="data-[state=inactive]:hidden space-y-4"
        >
          <div class="grid items-start gap-4 sm:grid-cols-2">
            <ProductFormSection
              :icon="ShoppingBag"
              :title="t('pages.catalog.productForm.selling')"
            >
              <div class="space-y-2">
                <Checkbox
                  v-model="newProduct.allowSale"
                  :label="t('pages.catalog.posOptions.allowSale')"
                  :disabled="saving"
                  class="product-option"
                />
                <Checkbox
                  v-model="newProduct.requireSelectEmployee"
                  :label="t('pages.catalog.posOptions.requireSelectEmployee')"
                  :disabled="saving"
                  class="product-option"
                />
                <Checkbox
                  v-model="newProduct.isOpenProduct"
                  :label="t('pages.catalog.posOptions.isOpenProduct')"
                  :disabled="saving"
                  class="product-option"
                />
              </div>
            </ProductFormSection>
            <ProductFormSection
              :icon="BadgePercent"
              :title="t('pages.catalog.productForm.priceAdjustments')"
            >
              <div class="space-y-2">
                <Checkbox
                  v-model="newProduct.allowDiscount"
                  :label="t('pages.catalog.posOptions.allowDiscount')"
                  :disabled="saving"
                  class="product-option"
                />
                <Checkbox
                  v-model="newProduct.allowChangePrice"
                  :label="t('pages.catalog.posOptions.allowChangePrice')"
                  :disabled="saving"
                  class="product-option"
                />
                <Checkbox
                  v-model="newProduct.allowFree"
                  :label="t('pages.catalog.posOptions.allowFree')"
                  :disabled="saving"
                  class="product-option"
                />
                <Checkbox
                  v-model="newProduct.isOpenPrice"
                  :label="t('pages.catalog.posOptions.isOpenPrice')"
                  :disabled="saving"
                  class="product-option"
                />
              </div>
            </ProductFormSection>
            <ProductFormSection
              :icon="Hash"
              :title="t('pages.catalog.productForm.quantity')"
              class="sm:col-span-2"
            >
              <div class="grid gap-2 sm:grid-cols-2">
                <Checkbox
                  v-model="newProduct.allowAppendQuantity"
                  :label="t('pages.catalog.posOptions.allowAppendQuantity')"
                  :disabled="saving"
                  class="product-option"
                />
                <Checkbox
                  v-model="newProduct.isOpenQuantity"
                  :label="t('pages.catalog.posOptions.isOpenQuantity')"
                  :disabled="saving"
                  class="product-option"
                />
              </div>
            </ProductFormSection>
          </div>
          <ProductFormSection
            :icon="PrinterIcon"
            :title="t('pages.catalog.productForm.printing')"
          >
            <div class="space-y-4">
              <Checkbox
                v-model="newProduct.allowSendToKitchen"
                :label="t('pages.catalog.posOptions.allowSendToKitchen')"
                :disabled="saving"
                class="product-option"
              />
              <div class="grid items-start gap-4 sm:grid-cols-2">
                <fieldset
                  v-if="newProduct.allowSendToKitchen"
                  class="min-w-0 rounded-lg border border-outline-gray-2 p-4"
                  :aria-busy="printerOptionsLoading"
                >
                  <legend class="px-1 text-sm font-semibold">
                    {{ t("pages.catalog.posOptions.kitchenPrinters") }}
                  </legend>
                  <p class="mb-4 text-sm text-ink-gray-6">
                    {{ t("pages.catalog.posOptions.chooseKitchenPrinters") }}
                  </p>
                  <LoadingText
                    v-if="printerOptionsLoading"
                    :text="t('common.loading')"
                    role="status"
                  />
                  <Alert
                    v-else-if="printerOptionsError"
                    theme="red"
                    :title="printerOptionsError"
                    :primary-action="{
                      label: t('common.tryAgain'),
                      onClick: loadKitchenPrinters,
                    }"
                  />
                  <Alert
                    v-else-if="!kitchenPrinters.length"
                    theme="amber"
                    :title="t('pages.catalog.posOptions.noKitchenPrinters')"
                  />
                  <div v-else class="grid max-h-64 gap-3 overflow-y-auto">
                    <Checkbox
                      v-for="printer in kitchenPrinters"
                      :key="printer.id"
                      :label="printer.printer_name"
                      :model-value="newProduct.printerIds.includes(printer.id)"
                      :disabled="saving"
                      @update:model-value="
                        (checked) =>
                          toggleKitchenPrinter(printer.id, Boolean(checked))
                      "
                    />
                  </div>
                </fieldset>
                <fieldset
                  class="min-w-0 rounded-lg border border-outline-gray-2 p-4"
                  :aria-busy="printerOptionsLoading"
                >
                  <legend class="px-1 text-sm font-semibold">
                    {{ t("pages.catalog.posOptions.labelPrinters") }}
                  </legend>
                  <p class="mb-4 text-sm text-ink-gray-6">
                    {{ t("pages.catalog.posOptions.labelPrintersHelp") }}
                  </p>
                  <LoadingText
                    v-if="printerOptionsLoading"
                    :text="t('common.loading')"
                    role="status"
                  />
                  <Alert
                    v-else-if="printerOptionsError"
                    theme="red"
                    :title="printerOptionsError"
                    :primary-action="{
                      label: t('common.tryAgain'),
                      onClick: loadKitchenPrinters,
                    }"
                  />
                  <Alert
                    v-else-if="!labelPrinters.length"
                    theme="amber"
                    :description="t('pages.catalog.posOptions.noLabelPrinters')"
                  />
                  <div v-else class="grid max-h-64 gap-3 overflow-y-auto">
                    <Checkbox
                      v-for="printer in labelPrinters"
                      :key="printer.id"
                      :label="printer.printer_name"
                      :description="t('printers.groups.quantity')"
                      :model-value="
                        newProduct.labelPrinterIds.includes(printer.id)
                      "
                      :disabled="saving"
                      @update:model-value="
                        (checked) =>
                          toggleLabelPrinter(printer.id, Boolean(checked))
                      "
                    />
                  </div>
                </fieldset>
              </div>
            </div>
          </ProductFormSection>
        </TabPanel>
      </SettingsTabs>
    </form>

    <template #footer>
      <Alert
        v-if="formError"
        theme="red"
        :title="formError"
        class="mb-2 mt-0"
      />
      <div class="grid w-full min-w-0 gap-3 sm:flex sm:items-center sm:justify-between">
        <div class="grid gap-2 sm:flex" :class="{ 'grid-cols-2': editingProductId }">
          <Button
            variant="ghost"
            size="lg"
            :disabled="formBusy"
            @click="dismissProduct"
          >
            {{ t("common.cancel") }}
          </Button>
          <Button
            v-if="editingProductId"
            variant="subtle"
            size="lg"
            icon-left="lucide-copy"
            :loading="duplicating"
            :disabled="formBusy || store.isReadOnly"
            @click="duplicateProduct"
          >
            {{ t("productDuplicate.duplicate") }}
          </Button>
        </div>
        <div class="grid min-w-0 flex-1 grid-cols-2 gap-2 sm:flex sm:flex-none">
          <Button
            variant="subtle"
            size="lg"
            type="submit"
            form="catalog-product-form"
            name="submitAction"
            value="save-and-new"
            class="min-w-0 w-full sm:w-auto"
            :disabled="formBusy"
          >
            {{
              t(
                saving
                  ? "pages.catalog.productForm.saving"
                  : "pages.catalog.productForm.saveAndNew",
              )
            }}
          </Button>
          <Button
            variant="solid"
            size="lg"
            type="submit"
            form="catalog-product-form"
            name="submitAction"
            value="save"
            class="min-w-0 w-full sm:w-auto"
            :disabled="formBusy"
          >
            {{
              t(
                saving
                  ? "pages.catalog.productForm.saving"
                  : editingProductId
                    ? "pages.catalog.productForm.save"
                    : "pages.catalog.productForm.addTitle",
              )
            }}
          </Button>
        </div>
      </div>
    </template>
  </ModalPanel>
  <ConfirmDialog
    :open="productDelete.open.value"
    :title="t('productFormActions.deleteTitle')"
    :message="t('productFormActions.deleteMessage', { name: productDelete.target.value.name }) + ' ' + t('productBulk.deleteWarning')"
    :busy="productDelete.busy.value"
    :error="productDelete.error.value"
    @close="productDelete.close"
    @confirm="productDelete.submit"
  />
  <ModalPanel
    :open="categoryPickerOpen"
    :title="t('pages.catalog.productCategory.choose')"
    @close="closeCategoryPicker"
  >
    <label class="mb-3 block">
      <span class="sr-only">{{
        t("pages.catalog.productCategory.search")
      }}</span>
      <TextInput
        size="lg"
        variant="outline"
        ref="categorySearchInput"
        v-model="categorySearch"
        type="search"
        :placeholder="t('pages.catalog.productCategory.search')"
      />
    </label>
    <Alert
      v-if="!matchingCategories.length"
      :title="t('pages.catalog.productCategory.noMatches')"
    />
    <div v-else class="space-y-1">
      <Button
        v-for="item in matchingCategories"
        :key="item.id"
        type="button"
        size="lg"
        class="w-full !justify-between text-start"
        :variant="item.id === newProduct.categoryId ? 'solid' : 'ghost'"
        :aria-pressed="item.id === newProduct.categoryId"
        @click="chooseCategory(item.id)"
      >
        <span>{{ categoryLabel(item) }}</span>
        <template #suffix
          ><Check
            v-if="item.id === newProduct.categoryId"
            :size="16"
            aria-hidden="true"
        /></template>
      </Button>
    </div>
  </ModalPanel>
  <ProductDuplicateSettingsDialog v-if="productOpen" :settings="duplicateSettings" />
  <ProductMenuPicker
    v-if="menuPickerOpen"
    :selected-ids="productMenuIds"
    @close="closeMenuPicker"
    @save="applyMenuPicker"
  />
</template>

<script setup lang="ts">
import { List, ListCell, ListHeader, ListHeaderCell, ListRow } from "frappe-ui/list";
import { Alert, Button, Checkbox, Dropdown, LoadingText, Select, TabPanel, TextInput, Textarea } from "frappe-ui";
import { computed, nextTick, reactive, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { BadgePercent, Banknote, Check, ChevronDown, Eye, FolderTree, Hash, Image, Layers, ListFilter, Package, Printer as PrinterIcon, ShoppingBag, SlidersHorizontal } from "lucide-vue-next";
import { inheritedCategoryDefaults } from "../../../../../../shared/categoryDefaults";
import ProductTagPicker from "./ProductTagPicker.vue";
import type { RevenueGroup } from "../../../../../../shared/revenueGroups";
import type { Printer } from "../../../../../../shared/printers";
import { descriptionText } from "../../../../../../shared/descriptionText";
import {
  useAdminStore,
  type Category,
  type MediaImage,
  type Product,
  type ProductModifierGroup,
  type ProductPortion,
  type ProductPriceEntry,
} from "../../../stores/admin";
import { formatCurrency } from "../../../utils/currency";
import ImageUploader from "../../../components/ImageUploader.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import ConfirmDialog from "../../../components/ConfirmDialog.vue";
import ModifierGroupEditor from "./ModifierGroupEditor.vue";
import PortionEditor from "./PortionEditor.vue";
import ProductMenuPicker from "./ProductMenuPicker.vue";
import SettingsTabs from "../../../components/SettingsTabs.vue";
import ProductFormSection from "./ProductFormSection.vue";
import ProductDuplicateSettingsDialog from "./ProductDuplicateSettingsDialog.vue";
import { useProductDuplicateSettings } from "../composables/useProductDuplicateSettings";
import { useProductFormDelete } from "../composables/useProductFormDelete";
import { useProductServiceFields } from "../composables/useProductServiceFields";
import type { ProductType } from "../../../../../../shared/productTypes";
import { buildProductDuplicate, type ProductDuplicateSource } from "../productDuplication";
import type { MenuNode } from "../../../types/menu";

const props = defineProps<{ categories: Category[]; initialMenuId?: string }>();
const emit = defineEmits<{
  close: [];
  saved: [wasEditing: boolean, keepOpen: boolean];
  deleted: [];
}>();
const { t } = useI18n();
const store = useAdminStore();
const saving = ref(false);
const duplicating = ref(false);
const duplicateSettings = useProductDuplicateSettings();
const duplicateActions = computed(() => [
  ...(editingProductId.value ? [
    { label: t("productDuplicate.duplicate"), icon: "lucide-copy", disabled: formBusy.value || store.isReadOnly, onClick: duplicateProduct },
  ] : []),
  { label: t("productDuplicate.settings"), icon: "lucide-settings-2", disabled: formBusy.value, onClick: duplicateSettings.show },
  ...(editingProductId.value ? [
    { label: t("common.delete"), icon: "lucide-trash-2", theme: "red" as const, disabled: formBusy.value || store.isReadOnly, onClick: productDelete.show },
  ] : []),
]);
const formError = ref("");
const editingProductId = ref("");
const productDelete = useProductFormDelete(
  () => ({ id: editingProductId.value, name: newProduct.nameKm || newProduct.nameEn || newProduct.code }),
  () => saving.value || duplicating.value,
  () => { closeProduct(); emit("deleted"); },
);
const formBusy = computed(() => saving.value || duplicating.value || productDelete.open.value);
const storedDescription = ref("");
const productOpen = ref(false);
const productTab = ref("details");
const productTabs = computed(() => [
  { id: "details", label: t("pages.catalog.productTabs.details") },
  { id: "prices", label: t("pages.catalog.productTabs.prices") },
  { id: "modifiers", label: t("pages.catalog.productTabs.modifiers") },
  { id: "presentation", label: t("pages.catalog.productTabs.presentation") },
  { id: "pos", label: t("pages.catalog.productTabs.pos") },
]);
const productMenuIds = ref<string[]>([]);
const localMenuDraft = ref<string[]>();
const menuPickerOpen = ref(false);
const menuButton = ref<InstanceType<typeof Button>>();

function closeMenuPicker() {
  menuPickerOpen.value = false;
  (menuButton.value?.$el as HTMLButtonElement | undefined)?.focus();
}
function applyMenuPicker(ids: string[], localIds: string[]) {
  productMenuIds.value = ids;
  localMenuDraft.value = localIds;
  closeMenuPicker();
}

const newProduct = reactive({
  productType: "standard" as ProductType,
  serviceDurationMin: "" as number | "",
  code: "",
  rating: "" as number | "",
  nameKm: "",
  nameEn: "",
  nameZh: "",
  categoryId: "",
  revenueGroup: "",
  tagIds: [] as string[],
  priceCents: 25000,
  unit: "",
  portions: [] as ProductPortion[],
  modifierGroups: [] as ProductModifierGroup[],
  description: "",
  images: [] as MediaImage[],
  primaryMediaId: "",
  isFeatured: false,
  isAvailable: true,
  isActive: true,
  allowDiscount: true,
  allowChangePrice: true,
  isOpenProduct: false,
  allowFree: true,
  allowAppendQuantity: true,
  isOpenQuantity: false,
  isOpenPrice: false,
  allowSale: true,
  requireSelectEmployee: false,
  allowSendToKitchen: false,
  printerIds: [] as string[],
  labelPrinterIds: [] as string[],
  mediaIds: [] as string[],
  imageUrl: "",
  sortOrder: 0,
});
const originalRevenueGroup = ref("");
const { productTypeOptions, serviceFields } = useProductServiceFields(newProduct);
const revenueGroups = ref<RevenueGroup[]>([]), revenueGroupsLoading = ref(false), revenueGroupsError = ref("");
let revenueGroupsRequest = 0;
const revenueGroupOptions = computed(() => [
  ...(!editingProductId.value && inheritedRevenueGroup.value
    ? [{ value: "", label: t("revenueGroups.useCategoryDefault", { name: inheritedRevenueGroup.value.name }) }]
    : []),
  ...revenueGroups.value
  .filter(group => group.enabled || group.id === originalRevenueGroup.value)
  .map(group => ({value:group.id,label:group.name + (group.enabled?"":" ("+t("revenueGroups.inactive")+")")})),
]);
watch(productOpen, open => {
  if(open) void loadRevenueGroups();
  else { revenueGroupsRequest++; revenueGroupsLoading.value=false; revenueGroupsError.value=""; }
});
async function loadRevenueGroups(){
  const request=++revenueGroupsRequest;
  revenueGroupsLoading.value=true;revenueGroupsError.value="";
  try{
    const result=await store.request("/api/admin/products/revenue-groups");
    if(request===revenueGroupsRequest)revenueGroups.value=result.revenue_groups;
  }catch{
    if(request===revenueGroupsRequest)revenueGroupsError.value=t("revenueGroups.loadFailed");
  }finally{if(request===revenueGroupsRequest)revenueGroupsLoading.value=false;}
}
const kitchenPrinters = ref<Array<Pick<Printer, "id" | "printer_name" | "printer_type" | "group_item_by">>>([]);
const labelPrinters = ref<Array<Pick<Printer,"id"|"printer_name"|"printer_type"|"group_item_by">>>([]);
const printerOptionsLoading = ref(false);
const printerOptionsError = ref("");
let printerOptionsRequest = 0;
watch([productOpen, () => newProduct.allowSendToKitchen], ([open]) => {
  if (open) void loadKitchenPrinters();
  else {
    printerOptionsRequest++;
    printerOptionsLoading.value = false;
    printerOptionsError.value = "";
  }
});
async function loadKitchenPrinters() {
  const request = ++printerOptionsRequest;
  printerOptionsLoading.value = true;
  printerOptionsError.value = "";
  try {
    const result = await store.request("/api/admin/products/printer-options");
    if (request !== printerOptionsRequest) return;
    kitchenPrinters.value = result.printers.filter((printer:Printer)=>printer.printer_type!=="Label Printer");
    labelPrinters.value=result.printers.filter((printer:Printer)=>printer.printer_type==="Label Printer");
    const labels=new Set(labelPrinters.value.map(printer=>printer.id));
    newProduct.labelPrinterIds=newProduct.labelPrinterIds.filter(id=>labels.has(id));
    const available = new Set(kitchenPrinters.value.map(printer => printer.id));
    newProduct.printerIds = newProduct.printerIds.filter(id => available.has(id));
  } catch {
    if (request === printerOptionsRequest) printerOptionsError.value = t("pages.catalog.posOptions.printerLoadFailed");
  } finally {
    if (request === printerOptionsRequest) printerOptionsLoading.value = false;
  }
}
function toggleLabelPrinter(id:string,checked:boolean){
  newProduct.labelPrinterIds=checked?[...new Set([...newProduct.labelPrinterIds,id])]:newProduct.labelPrinterIds.filter(value=>value!==id);
}
function toggleKitchenPrinter(id: string, checked: boolean) {
  newProduct.printerIds = checked ? [...new Set([...newProduct.printerIds,id])]
    : newProduct.printerIds.filter(value => value !== id);
}
const categoryPickerOpen = ref(false);
const categorySearch = ref("");
const categoryButton = ref<InstanceType<typeof Button>>();
const categorySearchInput = ref<InstanceType<typeof TextInput>>();
const selectedCategory = computed(() =>
  props.categories.find(({ id }) => id === newProduct.categoryId),
);
const inheritedDefaults = computed(() => inheritedCategoryDefaults(props.categories, newProduct.categoryId));
const inheritedProductCodeSeries = computed(() => editingProductId.value ? undefined :
  store.catalogProductCodeSeries.find(series => series.id === inheritedDefaults.value.productCodeSeriesId));
const inheritedRevenueGroup = computed(() => editingProductId.value ? undefined : revenueGroups.value.find(group =>
  group.enabled && group.id === inheritedDefaults.value.revenueGroup));
const effectiveRevenueGroup = computed(() => newProduct.revenueGroup || inheritedRevenueGroup.value?.id || "");
const matchingCategories = computed(() => {
  const term = categorySearch.value.trim().toLowerCase();
  if (!term) return props.categories;
  return props.categories.filter(({ name, nameKm, nameEn, nameZh }) =>
    [name, nameKm, nameEn, nameZh].some((value) => value?.toLowerCase().includes(term)),
  );
});

function categoryLabel(item: Category) {
  return [
    ...new Set([
      item.nameKm || item.name,
      store.business.enableEn && item.nameEn,
      store.business.enableZh && item.nameZh,
    ].filter(Boolean)),
  ].join(" / ");
}

async function openCategoryPicker() {
  categorySearch.value = "";
  categoryPickerOpen.value = true;
  await nextTick();
  categorySearchInput.value?.focus();
}

function closeCategoryPicker() {
  categoryPickerOpen.value = false;
  (categoryButton.value?.$el as HTMLButtonElement | undefined)?.focus();
}

function chooseCategory(id: string) {
  newProduct.categoryId = id;
  closeCategoryPicker();
}
type RememberedProductFields = {
  categoryId: string;
  priceCents: number;
  unit: string;
};
const productDefaultsStorageKey = computed(
  () =>
    `angkor_emenu_product_defaults:${store.business.id || store.business.slug || "default"}`,
);

function readRememberedProductFields(): RememberedProductFields | null {
  try {
    const parsed = JSON.parse(
      localStorage.getItem(productDefaultsStorageKey.value) || "null",
    ) as Partial<RememberedProductFields> | null;
    if (!parsed || typeof parsed !== "object") return null;
    const priceCents = Number(parsed.priceCents);
    return {
      categoryId: String(parsed.categoryId || ""),
      priceCents:
        Number.isFinite(priceCents) && priceCents >= 0 ? priceCents : 25000,
      unit: String(parsed.unit || "")
        .trim()
        .slice(0, 40),
    };
  } catch {
    return null;
  }
}

function rememberProductFields() {
  const values: RememberedProductFields = {
    categoryId: newProduct.categoryId,
    priceCents: Number(newProduct.priceCents || 0),
    unit: newProduct.unit.trim().slice(0, 40),
  };
  try {
    localStorage.setItem(
      productDefaultsStorageKey.value,
      JSON.stringify(values),
    );
  } catch {
    // Product creation still succeeds when browser storage is unavailable.
  }
}
const priceColumns = computed(() => ["minmax(10rem,1fr)", ...activePriceLists.value.map(() => "minmax(11rem,1fr)")]);
const priceDrafts = reactive<Record<string, string>>(Object.create(null));
type ProductPricingRow = {
  targetKey: string;
  portionId: string | null;
  label: string;
  normalPrice: number;
};
const activePriceLists = computed(() =>
  store.priceLists.filter((list) => !list.isArchived),
);
const portionPricingRows = computed<ProductPricingRow[]>(() =>
  newProduct.portions.map((portion) => ({
    targetKey: portion.id,
    portionId: portion.id as string | null,
    label: portion.labelKm || "ទំហំគ្មានឈ្មោះ",
    normalPrice: Number(portion.priceCents || 0),
  })),
);
const productPricingRows = computed<ProductPricingRow[]>(() =>
  portionPricingRows.value.length
    ? portionPricingRows.value
    : [
        {
          targetKey: "base",
          portionId: null,
          label: "តម្លៃ",
          normalPrice: Number(newProduct.priceCents || 0),
        },
      ],
);
const productMaxPrice = computed(() =>
  newProduct.portions.length
    ? Math.max(
        ...newProduct.portions.map((portion) =>
          Number(portion.priceCents || 0),
        ),
      )
    : Number(newProduct.priceCents || 0),
);
const priceDraftKey = (priceListId: string, targetKey: string) =>
  `${priceListId}:${targetKey}`;

function priceOverrideEnabled(priceListId: string, targetKey: string) {
  return (
    String(priceDrafts[priceDraftKey(priceListId, targetKey)] ?? "").trim() !==
    ""
  );
}

function togglePriceOverride(
  priceListId: string,
  row: ProductPricingRow,
  event: Event,
) {
  const enabled = (event.target as HTMLInputElement).checked;
  priceDrafts[priceDraftKey(priceListId, row.targetKey)] = enabled
    ? String(row.normalPrice)
    : "";
}

function clearPriceDrafts() {
  Object.keys(priceDrafts).forEach((key) => delete priceDrafts[key]);
}

function loadProductPriceDrafts(productId: string, priceEntries: ProductPriceEntry[]) {
  clearPriceDrafts();
  for (const entry of priceEntries.filter(
    (item) => item.productId === productId,
  )) {
    const targetKey = entry.portionId || "base";
    priceDrafts[priceDraftKey(entry.priceListId, targetKey)] = String(
      entry.priceCents,
    );
  }
}

function productPriceEntries() {
  return activePriceLists.value
    .filter((list) => !list.isNormal)
    .flatMap((list) =>
      productPricingRows.value.map((row) => {
        const raw = String(
          priceDrafts[priceDraftKey(list.id, row.targetKey)] ?? "",
        ).trim();
        return {
          priceListId: list.id,
          portionId: row.portionId,
          priceCents: raw === "" ? null : Number(raw),
        };
      }),
    );
}

const money = (amount: number) =>
  formatCurrency(amount, store.business.currency);
const displayPriceListName = (name: string) =>
  name === "Normal Rate" ? "តម្លៃធម្មតា" : name;

watch(
  () => newProduct.portions.map((portion) => Number(portion.priceCents || 0)),
  (prices) => {
    if (prices.length) newProduct.priceCents = Math.min(...prices);
  },
  { deep: true },
);

function resetProduct(useRememberedFields = false) {
  productTab.value = "details";
  editingProductId.value = "";
  originalRevenueGroup.value = "";
  storedDescription.value = "";
  productMenuIds.value = [];
  localMenuDraft.value = undefined;
  Object.assign(newProduct, {
    code: "",
    productType: "standard",
    serviceDurationMin: "",
    rating: "",
    nameKm: "",
    nameEn: "",
    nameZh: "",
    categoryId: "",
  revenueGroup: "",
    tagIds: [] as string[],
    priceCents: 25000,
    unit: "",
    portions: [],
    modifierGroups: [],
    description: "",
    images: [],
    primaryMediaId: "",
    isFeatured: false,
    isAvailable: true,
    isActive: true,
    allowDiscount: true,
    allowChangePrice: true,
    isOpenProduct: false,
    allowFree: true,
    allowAppendQuantity: true,
    isOpenQuantity: false,
    isOpenPrice: false,
    allowSale: true,
    requireSelectEmployee: false,
    allowSendToKitchen: false,
    printerIds: [] as string[],
  labelPrinterIds: [] as string[],
    mediaIds: [],
    imageUrl: "",
    sortOrder: 0,
  });
  if (useRememberedFields) {
    const remembered = readRememberedProductFields();
    const rememberedCategoryExists = props.categories.some(
      (item) => item.id === remembered?.categoryId,
    );
    newProduct.categoryId = rememberedCategoryExists
      ? remembered!.categoryId
      : props.categories[0]?.id || "";
    if (remembered) {
      newProduct.priceCents = remembered.priceCents;
      newProduct.unit = remembered.unit;
    }
  }
  clearPriceDrafts();
}
function resetNewProduct() {
  resetProduct(true);
  const menuId = props.initialMenuId;
  if (menuId) {
    productMenuIds.value = [menuId];
    localMenuDraft.value = [menuId];
  }
}
function openNewProduct() {
  resetNewProduct();
  formError.value = "";
  productOpen.value = true;
}
function openEditProduct(item: Product, priceEntries: ProductPriceEntry[]) {
  productTab.value = "details";
  editingProductId.value = item.id;
  originalRevenueGroup.value = item.revenueGroup ?? "general";
  storedDescription.value = item.description || "";
  productMenuIds.value = [...(item.menuIds ?? [])];
  localMenuDraft.value = undefined;
  const images = item.images?.length
    ? item.images
    : item.primaryMediaId && item.imageUrl
      ? [{ id: item.primaryMediaId, url: item.imageUrl, isPrimary: true }]
      : [];
  Object.assign(newProduct, {
    code: item.code || "",
    productType: item.productType ?? "standard",
    serviceDurationMin: item.serviceDurationMin ?? "",
    rating: item.rating ?? "",
    nameKm: item.nameKm || item.name,
    nameEn: item.nameEn || "",
    nameZh: item.nameZh || "",
    categoryId: item.categoryId,
    revenueGroup: item.revenueGroup ?? "general",
    tagIds: [...(item.tagIds ?? [])],
    priceCents: item.priceCents,
    unit: item.unit || "",
    portions: (item.portions || []).map((portion) => ({ ...portion })),
    modifierGroups: (item.modifierGroups || []).map((group) => ({
      ...group,
      options: group.options.map((option) => ({ ...option })),
    })),
    description: descriptionText(storedDescription.value),
    images: [...images],
    primaryMediaId:
      item.primaryMediaId || images.find((image) => image.isPrimary)?.id || "",
    isFeatured: Boolean(item.isFeatured),
    isAvailable: item.isAvailable !== 0 && item.isAvailable !== false,
    isActive: item.isActive !== 0 && item.isActive !== false,
    allowDiscount: item.allowDiscount !== 0 && item.allowDiscount !== false,
    allowChangePrice: item.allowChangePrice !== 0 && item.allowChangePrice !== false,
    isOpenProduct: Boolean(item.isOpenProduct),
    allowFree: item.allowFree !== 0 && item.allowFree !== false,
    allowAppendQuantity: item.allowAppendQuantity !== 0 && item.allowAppendQuantity !== false,
    isOpenQuantity: Boolean(item.isOpenQuantity),
    isOpenPrice: Boolean(item.isOpenPrice),
    allowSale: item.allowSale !== false && item.allowSale !== 0,
    requireSelectEmployee: Boolean(item.requireSelectEmployee),
    allowSendToKitchen: Boolean(item.allowSendToKitchen),
    printerIds: [...(item.printerIds ?? [])],
    labelPrinterIds: [...(item.labelPrinterIds ?? [])],
    mediaIds: images.map((image) => image.id),
    imageUrl: item.imageUrl || "",
    sortOrder: Number(item.sortOrder ?? 0),
  });
  loadProductPriceDrafts(item.id, priceEntries);
  formError.value = "";
  productOpen.value = true;
}

function closeProduct() {
  productOpen.value = false;
  duplicateSettings.open.value = false;
  categoryPickerOpen.value = false;
  menuPickerOpen.value = false;
  formError.value = "";
  resetProduct();
}
function dismissProduct() {
  closeProduct();
  emit("close");
}
async function duplicateMenus(): Promise<string[]> {
  if (!duplicateSettings.copyFields.value.includes("menuIds")) return [];
  if (localMenuDraft.value !== undefined) return [...localMenuDraft.value];
  if (!productMenuIds.value.length) return [];
  const result = await store.request("/api/admin/menus");
  const localIds = new Set((result.menus as MenuNode[])
    .filter(menu => menu.source === "local" && menu.parentId)
    .map(menu => menu.id));
  return productMenuIds.value.filter(id => localIds.has(id));
}
function duplicateSource(menuIds: string[]): ProductDuplicateSource {
  return {
    draft: { ...newProduct, revenueGroup: effectiveRevenueGroup.value },
    priceDrafts: { ...priceDrafts },
    menuIds,
    description: newProduct.description === descriptionText(storedDescription.value)
      ? storedDescription.value : newProduct.description,
  };
}
function applyDuplicate(source: ProductDuplicateSource) {
  const duplicate = buildProductDuplicate(source, duplicateSettings.copyFields.value);
  resetProduct();
  Object.assign(newProduct, duplicate.draft);
  Object.assign(priceDrafts, duplicate.priceDrafts);
  productMenuIds.value = [...duplicate.menuIds];
  localMenuDraft.value = [...duplicate.menuIds];
  storedDescription.value = duplicate.description;
  formError.value = "";
}
async function duplicateProduct() {
  if (formBusy.value || !editingProductId.value || store.isReadOnly) return;
  duplicating.value = true;
  formError.value = "";
  try {
    applyDuplicate(duplicateSource(await duplicateMenus()));
  } catch (error) {
    formError.value = error instanceof Error ? error.message : t("productDuplicate.failed");
  } finally {
    duplicating.value = false;
  }
}
async function openDuplicateProduct(item: Product, priceEntries: ProductPriceEntry[]) {
  if (saving.value || duplicating.value || store.isReadOnly) return;
  openEditProduct(item, priceEntries);
  await duplicateProduct();
}
async function submitProduct(event: SubmitEvent) {
  if (formBusy.value || duplicateSettings.open.value || categoryPickerOpen.value || menuPickerOpen.value) return;
  const form = event.currentTarget as HTMLFormElement;
  if (!form.checkValidity()) {
    const invalidControl = form.querySelector<
      HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement
    >("input:invalid, select:invalid, textarea:invalid");
    const invalidTab = invalidControl?.closest<HTMLElement>("[data-product-tab]")
      ?.dataset.productTab;
    if (invalidTab) productTab.value = invalidTab;
    await nextTick();
    invalidControl?.reportValidity();
    return;
  }

  if (!newProduct.categoryId) {
    productTab.value = "details";
    formError.value = t("pages.catalog.productCategory.required");
    await nextTick();
    (categoryButton.value?.$el as HTMLButtonElement | undefined)?.focus();
    return;
  }

  const submitter = event.submitter as HTMLButtonElement | null;
  await saveProduct(submitter?.value === "save-and-new");
}

async function saveProduct(saveAndNew = false) {
  const service = serviceFields();
  if ("error" in service) {
    productTab.value = "prices";
    formError.value = t("productService.invalid");
    return;
  }
  if(revenueGroupsLoading.value || revenueGroupsError.value || !revenueGroups.value.some(group =>
    group.id===effectiveRevenueGroup.value && (group.enabled || group.id===originalRevenueGroup.value))){
    productTab.value="details";
    formError.value=revenueGroupsLoading.value?t("common.loading"):revenueGroupsError.value || t("revenueGroups.required");
    return;
  }
  if (newProduct.allowSendToKitchen && (printerOptionsLoading.value || printerOptionsError.value || !newProduct.printerIds.length)) {
    productTab.value = "pos";
    formError.value = printerOptionsLoading.value ? t("common.loading") :
      printerOptionsError.value || t("pages.catalog.posOptions.chooseKitchenPrinters");
    return;
  }
  const rating =
    newProduct.rating === "" || newProduct.rating == null
      ? null
      : Number(newProduct.rating);
  if (
    rating != null &&
    (!Number.isFinite(rating) || rating < 0 || rating > 5)
  ) {
    productTab.value = "presentation";
    formError.value = t("pages.catalog.invalidProductRating");
    return;
  }
  if (newProduct.images.length > 0 && !newProduct.primaryMediaId) {
    productTab.value = "presentation";
    formError.value = "សូមជ្រើសរើសរូបថតមួយជារូបចម្បង។";
    return;
  }
  const missingPortionLabel = newProduct.portions.some(
    (portion) =>
      !portion.labelKm.trim() ||
      !Number.isFinite(Number(portion.priceCents)) ||
      Number(portion.priceCents) < 0,
  );
  if (missingPortionLabel) {
    productTab.value = "prices";
    formError.value = "ទំហំទាំងអស់ត្រូវមានឈ្មោះជាភាសាខ្មែរ និងតម្លៃត្រឹមត្រូវ។";
    return;
  }
  const invalidModifierGroup = newProduct.modifierGroups.some(
    (group) =>
      !group.labelKm.trim() ||
      !group.options.length ||
      group.options.some(
        (option) =>
          !option.labelKm.trim() ||
          (option.priceCents != null && !Number.isFinite(Number(option.priceCents))),
      ),
  );
  if (invalidModifierGroup) {
    productTab.value = "modifiers";
    formError.value = "គ្រប់ក្រុម និងជម្រើសបន្ថែមត្រូវមានឈ្មោះជាភាសាខ្មែរ។";
    return;
  }
  const priceEntries = productPriceEntries();
  if (
    priceEntries.some(
      (entry) =>
        entry.priceCents != null &&
        (!Number.isFinite(entry.priceCents) || entry.priceCents < 0),
    )
  ) {
    productTab.value = "prices";
    formError.value = "តម្លៃក្នុងបញ្ជីត្រូវតែស្មើសូន្យ ឬធំជាងសូន្យ។";
    return;
  }
  saving.value = true;
  formError.value = "";
  const wasEditing = Boolean(editingProductId.value);
  try {
    const copiedMenus = saveAndNew ? await duplicateMenus() : [];
    const primary = newProduct.images.find(
      (image) => image.id === newProduct.primaryMediaId,
    );
    const payload = {
      ...newProduct,
      ...service,
      printerIds: newProduct.allowSendToKitchen ? [...newProduct.printerIds] : [],
      labelPrinterIds: [...newProduct.labelPrinterIds],
      description: newProduct.description === descriptionText(storedDescription.value)
        ? storedDescription.value
        : newProduct.description,
      menuIds: localMenuDraft.value,
      rating,
      name: newProduct.nameKm,
      maxPrice: productMaxPrice.value,
      mediaIds: newProduct.images.map((image) => image.id),
      imageUrl: primary?.url || "",
      priceEntries,
    };
    if (editingProductId.value)
      await store.updateProduct(editingProductId.value, payload);
    else {
      const savedProduct = await store.addProduct(payload);
      newProduct.code = savedProduct.code || "";
      newProduct.revenueGroup = savedProduct.revenueGroup || effectiveRevenueGroup.value;
      originalRevenueGroup.value = newProduct.revenueGroup;
      editingProductId.value = savedProduct.id;
      rememberProductFields();
    }
    storedDescription.value = payload.description;
    if (saveAndNew) applyDuplicate(duplicateSource(copiedMenus));
    emit("saved", wasEditing, true);
  } catch (error) {
    formError.value =
      error instanceof Error ? error.message : "មិនអាចរក្សាទុកមុខម្ហូបបានទេ";
  } finally {
    saving.value = false;
  }
}

defineExpose({ productOpen, openNewProduct, openEditProduct, openDuplicateProduct });
</script>

<style scoped>
.product-editor :deep(.product-editor-tabs > div:first-child) {
  position: sticky;
  top: 0;
  z-index: 10;
  margin-bottom: 1rem;
  background: var(--surface-white, #fff);
}
.product-editor :deep([role="tabpanel"]) {
  padding: 0.25rem 0.25rem 1rem;
}
.product-editor :deep(.product-option) {
  display: flex;
  width: 100%;
  min-height: 2.75rem;
  justify-content: center;
  border: 1px solid var(--outline-gray-1, #ededed);
  border-radius: 0.5rem;
  padding: 0.625rem 0.75rem;
  background: var(--surface-gray-1, #fafafa);
}
.product-editor :deep(.product-option > div:first-child) {
  align-items: flex-start;
}
.product-editor :deep(.product-option input) {
  flex-shrink: 0;
  margin-top: 0.2rem;
}
.product-editor :deep(.product-option label) {
  line-height: 1.5;
}
</style>
