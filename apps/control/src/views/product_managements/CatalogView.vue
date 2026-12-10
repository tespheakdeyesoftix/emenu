<template>
  <div>
    <PageHeader :title="t('pages.catalog.title')">
      <div class="flex flex-wrap items-center gap-2">
        <MenuActionPopover v-slot="{ close }" :label="t('common.moreActions')">
          <div class="p-2">
            <p class="label !mb-2">តម្រៀបបញ្ជីមុខម្ហូប</p>
            <div class="space-y-2">
              <Select
                size="lg"
                variant="outline"
                v-model="sortBy"
                aria-label="តម្រៀបមុខម្ហូបតាម"
                :options="[...catalogSortOptions.map(option => ({ label: option.label, value: option.value }))]"
              />
              <Select
                size="lg"
                variant="outline"
                v-model="sortDirection"
                aria-label="ទិសតម្រៀប"
                :options="[
                  { label: 'ឡើង (A–Z / ចាស់–ថ្មី)', value: 'asc' },
                  { label: 'ចុះ (Z–A / ថ្មី–ចាស់)', value: 'desc' },
                ]"
              />
            </div>
          </div>
          <template v-if="!store.isReadOnly">
            <Divider class="my-1" />
            <ResponsiveActionButton
              icon="lucide-folder-plus"
              :label="t('pages.catalog.categoryManager.manage')"
              variant="ghost"
              type="button"
              @click="close(); openCategoryManager()"
            />
            <ResponsiveActionButton
              icon="lucide-folder-plus"
              :label="t('pages.catalog.categoryManager.add')"
              class="hidden lg:inline-flex"
              variant="ghost"
              type="button"
              @click="close(); openNewCategory()"
            />
            <Button variant="ghost" type="button" @click="close(); openSortCategories()">
              <template #prefix><ArrowUpDown :size="16" aria-hidden="true" /></template>{{ t("pages.catalog.categoryManager.reorder") }}
            </Button>
            <Button variant="ghost" type="button" @click="close(); openSortProducts()">
              <template #prefix><ListOrdered :size="16" aria-hidden="true" /></template>{{ t("menus.orderProducts") }}
            </Button>
            <Button variant="ghost" type="button" @click="close(); openBulkEdit()">
              <template #prefix><PencilLine :size="16" aria-hidden="true" /></template>{{ t("pages.catalog.bulkEdit.title") }}
            </Button>
            <Button variant="ghost" v-if="canStartBulkDelete" type="button" class="text-red-700" @click="close(); bulkDeleteSelecting = true">
              <template #prefix><Trash2 :size="16" aria-hidden="true" /></template>{{ t("bulkProductDelete.action") }}
            </Button>
          </template>
        </MenuActionPopover>
        <PageCreateActions
          v-if="!store.isReadOnly"
          :actions="[
            { label: t('menus.addProduct'), onClick: openNewProduct },
            { label: t('pages.catalog.categoryManager.add'), icon: 'lucide-folder-plus', mobileOnly: true, onClick: () => openNewCategory() },
          ]"
        />
      </div>
    </PageHeader>
    <div
      class="sticky top-[var(--workspace-header-height,72px)] z-10 -mx-5 mb-4 border-y border-black/[.06] bg-[#f4f5f0]/95 px-5 py-3 shadow-[0_10px_30px_rgba(24,32,28,.06)] backdrop-blur-xl xl:hidden"
    >
      <div class="relative">
        <TextInput size="lg" variant="outline"
          v-model="query"
          type="search"
          placeholder="ស្វែងរកមុខម្ហូប..."
          aria-label="ស្វែងរកមុខម្ហូប">
          <template #prefix>
            <Search :size="17" aria-hidden="true" />
          </template>
        </TextInput>
      </div>
      <div class="mt-2.5 flex items-center gap-2">
        <span class="mr-auto whitespace-nowrap text-xs font-bold text-black/40">
          {{ store.catalogPagination.total }} មុខ
        </span>
        <Button
          type="button"
          size="lg"
          :variant="hasActiveFilter ? 'solid' : 'outline'"
          class="relative min-w-11 max-w-[8.5rem] !px-2.5"
          :aria-label="`តម្រង៖ ${activeFilterLabel}`"
          @click="mobileFiltersOpen = true"
        >
          <template #prefix><SlidersHorizontal :size="17" class="shrink-0" aria-hidden="true" /></template>
          <span class="hidden truncate min-[370px]:inline">{{
            activeFilterLabel
          }}</span>
          <span
            v-if="hasActiveFilter"
            class="absolute -right-1 -top-1 size-2.5 rounded-full border-2 border-[#f4f5f0] bg-mint"
          />
        </Button>
      </div>
    </div>

    <div class="card mb-5 hidden flex-wrap items-center gap-3 p-3 xl:flex">
      <div class="relative w-full sm:w-72">
        <TextInput size="lg" variant="outline"
          v-model="query"
          placeholder="ស្វែងរកជាភាសាខ្មែរ អង់គ្លេស ឬចិន...">
          <template #prefix>
            <Search :size="15" aria-hidden="true" />
          </template>
        </TextInput>
      </div>
      <Select
        size="lg"
        variant="outline"
        v-model="category"
        class="!w-auto max-w-64"
        :aria-label="t('pages.catalog.categoryFilterLabel')"
        @update:model-value="quickFilter = 'all'"
        :options="[
          { label: 'គ្រប់ប្រភេទ', value: '' },
          ...categoryRows.map(({ item, depth }) => ({ label: ['  '.repeat(depth), item.nameKm || item.name, ' / ', item.nameEn].join(''), value: item.id })),
        ]"
      />
      <Select size="lg" variant="outline" v-model="revenueGroup"
        class="!w-auto max-w-64" :aria-label="t('revenueGroups.label')"
        :options="revenueGroupOptions" />
      <ProductTagPicker v-model="tagIds" filter-mode :show-label="false" />
      <span class="px-3 text-sm font-bold text-black/35"
        >{{ store.catalogPagination.total }} មុខ</span
      >

    </div>

    <div class="grid items-start gap-5 xl:grid-cols-[300px_minmax(0,1fr)]">
      <aside class="card hidden min-w-0 p-3 xl:block">
        <div class="mb-3 flex items-center justify-between px-2">
          <div>
            <h2 class="display m-0 text-lg font-extrabold">ប្រភេទ</h2>
            <p class="m-0 text-[11px] font-bold text-black/35">
              ភាសាខ្មែរ · EN · 中文
            </p>
          </div>
          <Button variant="ghost"
            v-if="!store.isReadOnly"
            type="button"
            class="grid size-8 place-items-center rounded-full bg-cream"
            :aria-label="t('pages.catalog.categoryManager.add')"
            @click="openNewCategory()"
          >
            <template #icon><Plus :size="15" /></template>
          </Button>
        </div>
        <div class="mb-3 space-y-1">
          <Button
            v-for="{ value, count, label, icon } in catalogQuickFilters"
            :key="value"
            size="lg"
            :variant="isQuickFilterActive(value) ? 'solid' : 'ghost'"
            class="w-full !justify-start text-start [&>span.truncate]:mr-auto"
            :aria-pressed="isQuickFilterActive(value)"
            @click="setQuickFilter(value)"
          >
            <template v-if="icon" #prefix><component :is="icon" :size="17" aria-hidden="true" /></template>
            {{ t(label) }}
            <template #suffix><Badge :label="store.catalogCounts[count]" /></template>
          </Button>
        </div>
        <CatalogCategoryFilters
          :categories="orderedCategories"
          :expanded-ids="[...expandedCategoryIds]"
          :counts="categoryFilterCounts"
          :selected-id="category"
          :enable-en="store.business.enableEn"
          :enable-zh="store.business.enableZh"
          :editable="!store.isReadOnly"
          @select="showCategory"
          @update:expanded-ids="setExpandedCategories"
          @edit="openEditCategory"
          @add-subcategory="openNewCategory"
          @delete="requestDeleteCategory"
        />
      </aside>

      <section
        class="relative min-w-0 space-y-3 transition-opacity"
        :class="catalogBusy ? 'pointer-events-none opacity-55' : ''"
      >
        <CatalogProductPager :pagination="store.catalogPagination" :disabled="catalogBusy" @page="loadPage" />
        <BulkProductDeleteActions
          v-if="!store.isReadOnly"
          hide-trigger
          v-model:selecting="bulkDeleteSelecting"
          v-model:selected-ids="bulkDeleteIds"
          :page-product-ids="filtered.map(({ id }) => id)"
          :scope-key="JSON.stringify(catalogFilters)"
          :fetch-matches="() => store.fetchMatchingCatalogProductIds(catalogFilters)"
          :disabled="catalogBusy || !!catalogError"
          @saved="refreshAfterProductDelete"
        />
        <div
          v-if="catalogBusy"
          class="card grid min-h-80 place-items-center"
        >
          <span
            class="inline-flex items-center gap-2 rounded-full bg-white px-4 py-2 text-xs font-bold shadow-lg"
          >
            <Spinner class="!size-[15px]" />កំពុងផ្ទុក…
          </span>
        </div>
        <Alert v-if="catalogError" theme="red" :title="catalogError" />
        <article
          v-for="product in filtered"
          :key="product.id"
          class="card flex items-start gap-3 p-3 sm:items-center sm:gap-4 sm:p-4"
        >
          <FallbackImage
            :src="product.imageUrl || product.images?.[0]?.url"
            alt=""
            loading="lazy"
            decoding="async"
            class="size-16 shrink-0 rounded-xl bg-cream object-cover sm:size-24 sm:rounded-2xl"
          >
            <template #fallback>
              <span
                class="grid size-16 shrink-0 place-items-center rounded-xl bg-cream text-black/25 sm:size-24 sm:rounded-2xl"
              >
                <PackageOpen :size="24" aria-hidden="true" />
              </span>
            </template>
          </FallbackImage>
          <div class="min-w-0 flex-1">
            <div class="mb-1 flex min-w-0 items-start gap-2">
              <label v-if="bulkDeleteSelecting && !store.isReadOnly" class="grid size-6 shrink-0 place-items-center">
                <Checkbox
                  :model-value="bulkDeleteIds.includes(product.id)"
                  class="shrink-0"
                  :aria-label="t('bulkProductDelete.selectProduct', { name: product.nameKm || product.name })"
                  @update:model-value="bulkDeleteIds = setIdSelected(bulkDeleteIds, product.id, Boolean($event))"
                />
              </label>
              <h3
                class="m-0 min-w-0 font-bold leading-snug [overflow-wrap:anywhere]"
              >
                {{ product.nameKm || product.name }}
              </h3>
              <Badge v-if="product.isFeatured" theme="green" class="shrink-0">ពិសេស</Badge>
            </div>
            <p
              v-if="store.business.enableEn"
              class="m-0 text-xs font-medium text-black/55 [overflow-wrap:anywhere]"
            >
              EN: {{ product.nameEn || product.nameKm || product.name }}
            </p>
            <p
              v-if="store.business.enableZh"
              class="mb-2 mt-0 text-xs text-black/55 [overflow-wrap:anywhere]"
            >
              中文: {{ product.nameZh || product.nameKm || product.name }}
            </p>
            <div
              class="flex flex-wrap items-center gap-x-2 gap-y-1 text-[11px] font-bold text-black/35"
            >
              <span>{{ categoryName(product.categoryId) }}</span
              ><template v-if="product.code"
                ><span>·</span><span>{{ product.code }}</span></template
              >
              ><span>·</span
              ><span
                >{{
                  product.images?.length || (product.imageUrl ? 1 : 0)
                }}
                រូបថត</span
              >
              <template v-if="productTimestamp(product)">
                <span>·</span>
                <span
                  class="inline-flex items-center gap-1"
                  :title="absoluteProductTime(product)"
                >
                  <Clock3 :size="11" />{{ productTimeAgo(product) }}
                </span>
              </template>
            </div>
            <div v-if="product.tags?.length" class="mt-2 flex flex-wrap gap-1.5">
              <DocumentTagChip v-for="tag in product.tags" :key="tag.id" :tag="tag" />
            </div>
            <div
              class="mt-2 flex flex-wrap items-center gap-x-3 gap-y-1 sm:hidden"
            >
              <strong class="display text-sm font-extrabold">
                {{ money(product.priceCents) }}
                <small v-if="product.unit" class="font-medium text-black/40">
                  / {{ product.unit }}
                </small>
              </strong>
              <span
                class="text-[11px] font-bold"
                :class="
                  product.isAvailable !== 0 && product.isAvailable !== false
                    ? 'text-emerald-600'
                    : 'text-black/35'
                "
              >
                {{
                  product.isAvailable !== 0 && product.isAvailable !== false
                    ? "● បានផ្សាយ"
                    : "○ បានលាក់"
                }}
              </span>
            </div>
          </div>
          <div class="hidden text-right sm:block">
            <div class="display text-lg font-extrabold">
              {{ money(product.priceCents) }}
              <small v-if="product.unit" class="font-medium text-black/40">
                / {{ product.unit }}
              </small>
            </div>
            <span
              class="text-xs font-bold"
              :class="
                product.isAvailable !== 0 && product.isAvailable !== false
                  ? 'text-emerald-600'
                  : 'text-black/35'
              "
            >
              {{
                product.isAvailable !== 0 && product.isAvailable !== false
                  ? "● បានផ្សាយ"
                  : "○ បានលាក់"
              }}
            </span>
          </div>
          <MenuActionPopover
            v-if="!store.isReadOnly && !bulkDeleteSelecting"
            v-slot="{ close }"
            compact
            :label="t('common.actionsFor', { name: product.nameKm || product.name })"
          >
            <Button variant="ghost" type="button" @click="close(); openEditProduct(product)">
              <template #prefix><Pencil :size="16" aria-hidden="true" /></template>{{ t("common.edit") }}
            </Button>
            <Button variant="ghost" type="button" class="text-red-700" @click="close(); requestDeleteProduct(product)">
              <template #prefix><Trash2 :size="16" aria-hidden="true" /></template>{{ t("common.delete") }}
            </Button>
          </MenuActionPopover>
        </article>
        <div
          v-if="!catalogBusy && !filtered.length"
          class="card py-16 text-center"
        >
          <PackageOpen class="mx-auto text-black/20" :size="44" />
          <h3>រកមិនឃើញមុខម្ហូប</h3>
          <p class="text-sm text-black/40">
            សូមសាកល្បងពាក្យស្វែងរក ឬប្រភេទផ្សេង។
          </p>
        </div>
        <CatalogProductPager :pagination="store.catalogPagination" :disabled="catalogBusy" @page="loadPage" />
      </section>
    </div>

    <ModalPanel
      :open="mobileFiltersOpen"
      title="តម្រង និងតម្រៀបមុខម្ហូប"
      @close="mobileFiltersOpen = false"
    >
      <div class="space-y-2">
        <p class="label !mb-2">តម្រៀបបញ្ជីមុខម្ហូប</p>
        <Select
          size="lg"
          variant="outline"
          v-model="sortBy"
          aria-label="តម្រៀបមុខម្ហូបតាម"
          :options="[...catalogSortOptions.map(option => ({ label: option.label, value: option.value }))]"
        />
        <Select
          size="lg"
          variant="outline"
          v-model="sortDirection"
          aria-label="ទិសតម្រៀប"
          :options="[
            { label: 'ឡើង (A–Z / ចាស់–ថ្មី)', value: 'asc' },
            { label: 'ចុះ (Z–A / ថ្មី–ចាស់)', value: 'desc' },
          ]"
        />
      </div>

      <div class="mt-7">
        <Select size="lg" variant="outline" v-model="revenueGroup"
          :label="t('revenueGroups.label')" :options="revenueGroupOptions" />
      </div>
      <ProductTagPicker v-model="tagIds" filter-mode class="mt-7" />
      <div class="mt-7 space-y-2">
        <p class="label !mb-2">ស្ថានភាពមុខម្ហូប</p>
        <Button
          v-for="{ value, count, label, icon } in catalogQuickFilters"
          :key="value"
          size="lg"
          :variant="isQuickFilterActive(value) ? 'solid' : 'subtle'"
          class="min-h-11 w-full !justify-start text-start [&>span.truncate]:mr-auto"
          :aria-pressed="isQuickFilterActive(value)"
          @click="applyMobileQuickFilter(value)"
        >
          <template #prefix><component :is="icon || PackageOpen" :size="17" aria-hidden="true" /></template>
          {{ t(label) }}
          <template #suffix>
            <Badge :label="store.catalogCounts[count]" />
            <Check v-if="isQuickFilterActive(value)" :size="16" aria-hidden="true" />
          </template>
        </Button>
      </div>

      <div class="mt-7 space-y-2">
        <div class="mb-2 flex min-h-11 items-center justify-between gap-3">
          <p class="label !mb-0">ប្រភេទមុខម្ហូប</p>
          <Button
            type="button"
            size="lg" variant="ghost"
            @click="openCategoryManagerFromFilters"
          >
            {{ t("pages.catalog.categoryManager.manageShort") }}
          </Button>
        </div>
        <CatalogCategoryFilters
          :categories="orderedCategories"
          :expanded-ids="[...expandedCategoryIds]"
          :counts="categoryFilterCounts"
          :selected-id="category"
          :enable-en="store.business.enableEn"
          :enable-zh="store.business.enableZh"
          @select="applyMobileCategoryFilter"
          @update:expanded-ids="setExpandedCategories"
        />
      </div>

      <template v-if="hasActiveFilter" #footer>
        <Button variant="subtle" size="lg"
          type="button"
          class="min-h-11 w-full"
          @click="clearMobileFilter"
        >
          សម្អាតតម្រង
        </Button>
      </template>
    </ModalPanel>

    <ManageCategoriesDialog
      :open="categoryManagerOpen"
      :categories="store.categories"
      :counts="store.catalogCounts.byCategory"
      :enable-en="store.business.enableEn"
      :enable-zh="store.business.enableZh"
      :saving-category-id="categoryVisibilitySavingId"
      :error="categoryManagerError"
      @close="closeCategoryManager"
      @add="openNewCategory"
      @edit="openEditCategory"
      @reorder="openSortCategories"
      @toggle="toggleCategoryVisibility"
    />

    <ModalPanel
      :open="categoryOpen"
      :close-on-backdrop="false"
      mobile-fullscreen
      :title="editingCategoryId ? 'កែសម្រួលប្រភេទ' : t(subcategoryParentId ? 'pages.catalog.categoryManager.addSubcategory' : 'pages.catalog.categoryManager.add')"
      @close="!saving && closeCategory()"
    >
      <form
        id="catalog-category-form"
        class="space-y-4"
        @submit.prevent="saveCategory"
      >
        <label
          ><span class="label">ឈ្មោះប្រភេទ · ខ្មែរ</span
          ><TextInput size="lg" variant="outline"
            v-model="newCategory.nameKm"
            required
            lang="km"
            placeholder="ឧ. ប៊ឺហ្គឺ"
        /></label>
        <label v-if="store.business.enableEn"
          ><span class="label">ឈ្មោះប្រភេទ · អង់គ្លេស </span
          ><TextInput size="lg" variant="outline"
            v-model="newCategory.nameEn"
            placeholder="e.g. Burgers"
          /><small class="mt-1 block text-xs text-black/40"
            >ទុកទទេ ដើម្បីប្រើឈ្មោះខ្មែរ។</small
          ></label
        >
        <label v-if="store.business.enableZh"
          ><span class="label">ឈ្មោះប្រភេទ · ចិន </span
          ><TextInput size="lg" variant="outline"
            v-model="newCategory.nameZh"
            lang="zh"
            placeholder="例如：汉堡"
          /><small class="mt-1 block text-xs text-black/40"
            >ទុកទទេ ដើម្បីប្រើឈ្មោះខ្មែរ។</small
          ></label
        >
        <label
          ><span class="label">ប្រភេទមេ </span
          ><Select
            size="lg"
            variant="outline"
            v-model="newCategory.parentId"
            :disabled="!!subcategoryParentId"
            :options="[
              { label: 'ប្រភេទកម្រិតលើ', value: '' },
              ...availableParentCategories.map(item => ({ label: [item.nameKm || item.name, ' ', (store.business.enableEn && item.nameEn ? [' / ', item.nameEn].join('') : '')].join(''), value: item.id })),
            ]"
          /></label
        >
        <div>
          <Select
            v-model="newCategory.defaultRevenueGroup"
            size="lg"
            variant="outline"
            :label="t('revenueGroups.categoryDefault')"
            :options="categoryRevenueGroupOptions"
            :disabled="saving"
          />
          <p class="mt-1 text-xs text-ink-gray-5">{{ t('revenueGroups.categoryDefaultHelp') }}</p>
        </div>
        <div>
          <Select v-model="newCategory.productCodeSeriesId" size="lg" variant="outline"
            :label="t('productCodes.categorySeries')" :options="categoryProductSeriesOptions" :disabled="saving" />
          <Button type="button" size="sm" variant="ghost" class="mt-2" :disabled="saving || store.isReadOnly" @click="createProductSeriesOpen = true"><template #prefix><Plus :size="14" aria-hidden="true" /></template>{{ t('productCodes.create') }}</Button>
          <p class="mt-1 text-xs text-ink-gray-5">{{ t('productCodes.categoryHelp') }}</p>
        </div>
        <label
          ><span class="label">លំដាប់បង្ហាញ</span
          ><TextInput size="lg" variant="outline"
            v-model.number="newCategory.sortOrder"
            type="number"
            min="0"
            step="1"
        /></label>
        <ImageUploader
          v-model="newCategory.images"
          v-model:primary-id="newCategory.imageMediaId"
          label="រូបថតប្រភេទ "
          :max="1"
        />
        <label
          class="flex items-center gap-3 rounded-2xl bg-cream p-4 text-sm font-bold"
        >
          <Checkbox
            v-model="newCategory.isActive"
            type="checkbox"
            class="size-4 accent-black"
          />
          <span>
            បង្ហាញប្រភេទនេះលើម៉ឺនុយ QR
            <small class="mt-1 block font-medium text-black/45">
              ការបិទជម្រើសនេះនឹងលាក់ប្រភេទរង និងមុខម្ហូបរបស់វាផងដែរ។
            </small>
          </span>
        </label>
        <section
          v-if="editingCategoryId"
          class="rounded-2xl border border-red-200 bg-red-50 p-4"
        >
          <h3 class="m-0 text-sm font-extrabold text-red-950">
            {{ t("pages.catalog.categoryManager.deleteSection") }}
          </h3>
          <p class="mb-3 mt-1 text-xs leading-5 text-red-900/65">
            {{ categoryDeleteHelp }}
          </p>
          <Button
            type="button"
            size="lg" theme="red" variant="solid" class="w-full"
            :disabled="!canDeleteEditingCategory || saving || deletingCategory"
            @click="editingCategory && requestDeleteCategory(editingCategory)"
          >
            <template #prefix><Trash2 :size="16" /></template>
            {{ t("pages.catalog.categoryManager.deleteAction") }}
          </Button>
        </section>
        <Alert v-if="formError" theme="red" :title="formError" />
      </form>

      <template #footer>
        <Button variant="solid" size="lg"
          type="submit"
          form="catalog-category-form"
          class="w-full"
          :disabled="saving"
        >
          {{
            saving
              ? "កំពុងរក្សាទុក…"
              : editingCategoryId
                ? "រក្សាទុកប្រភេទ"
                : "បង្កើតប្រភេទ"
          }}
        </Button>
      </template>
    </ModalPanel>

    <CreateProductCodeSeriesDialog :open="categoryOpen && createProductSeriesOpen" :category-name="newCategory.nameEn || newCategory.nameKm" @close="createProductSeriesOpen = false" @created="selectCreatedProductSeries" />

    <ProductEditorDialog
      ref="productEditor"
      :categories="store.categories"
      :initial-menu-id="route.query.assignToMenu === '1' ? menuReturnId || undefined : undefined"
      @close="returnToMenu"
      @saved="handleProductSaved"
      @deleted="handleProductDeleted"
    />

    <BulkEditProductsDialog
      ref="bulkEditDialog"
      :open="bulkEditOpen"
      :products="bulkEditProducts"
      :categories="store.categories"
      :enable-en="store.business.enableEn"
      :enable-zh="store.business.enableZh"
      :loading="bulkEditLoading"
      :saving="bulkEditSaving"
      :error="bulkEditError"
      :load-error="bulkEditLoadError"
      @retry="loadBulkEditProducts"
      @close="closeBulkEdit"
      @save="saveBulkEdit"
      @dirty-change="bulkEditDirty = $event"
    />

    <SortCategoriesDialog
      :open="sortCategoriesOpen"
      :categories="store.categories"
      :saving="sortSaving"
      :error="sortError"
      @close="closeSortDialogs"
      @save="saveCategoryOrder"
    />
    <SortProductsDialog
      :open="sortProductsOpen"
      :categories="store.categories"
      :products="sortableProducts"
      :saving="sortSaving"
      :error="sortError"
      @close="closeSortDialogs"
      @save="saveProductOrder"
    />
    <ConfirmDialog
      :open="Boolean(categoryToDelete)"
      :title="t('pages.catalog.categoryManager.deleteConfirmTitle')"
      :message="
        t('pages.catalog.categoryManager.deleteConfirmMessage', {
          name: categoryToDelete?.nameKm || categoryToDelete?.name || '',
        })
      "
      :confirm-label="t('pages.catalog.categoryManager.deleteAction')"
      :busy="deletingCategory"
      :error="categoryDeleteError"
      @close="closeDeleteCategory"
      @confirm="confirmDeleteCategory"
    />
    <ConfirmDialog
      :open="Boolean(productToDelete)"
      title="លុបមុខម្ហូបនេះមែនទេ?"
      :message="`លុប ${productToDelete?.nameKm || productToDelete?.name || 'មុខម្ហូបនេះ'} ជាអចិន្ត្រៃយ៍មែនទេ? វានឹងបាត់ពីម៉ឺនុយ QR សាធារណៈ។`"
      confirm-label="លុបមុខម្ហូប"
      :busy="deletingProduct"
      :error="deleteError"
      @close="closeDeleteProduct"
      @confirm="confirmDeleteProduct"
    />
  </div>
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../../composables/useWorkspacePageActions";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import { setIdSelected } from "../../utils/selection";
import { Divider, Alert, Badge, Button, Checkbox, Select, TextInput, Spinner } from "frappe-ui";
import {
  computed,
  onBeforeUnmount,
  onMounted,
  reactive,
  ref,
  watch,
} from "vue";
import { onBeforeRouteLeave, useRoute, useRouter } from "vue-router";
import { useI18n } from "vue-i18n";
import { Plus, Search, Trash2, PackageOpen, Pencil, ArrowUpDown, ListOrdered, Sparkles, ImageOff, Eye, EyeOff, Check, SlidersHorizontal, PencilLine, Clock3 } from "lucide-vue-next";
import { inheritedCategoryDefaults } from "../../../../../shared/categoryDefaults";
import CatalogProductPager from "./components/CatalogProductPager.vue";
import { adminCatalogPageSize } from "../../../../../shared/catalogPaging";
import ProductTagPicker from "./components/ProductTagPicker.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import MenuActionPopover from "../../components/MenuActionPopover.vue";
import CreateProductCodeSeriesDialog from "./components/CreateProductCodeSeriesDialog.vue";
import DocumentTagChip from "../../components/DocumentTagChip.vue";
import ProductEditorDialog from "./components/ProductEditorDialog.vue";
import FallbackImage from "../../../../../shared/FallbackImage.vue";
import ImageUploader from "../../components/ImageUploader.vue";
import SortCategoriesDialog from "./components/SortCategoriesDialog.vue";
import ManageCategoriesDialog from "./components/ManageCategoriesDialog.vue";
import CatalogCategoryFilters from "./components/CatalogCategoryFilters.vue";
import SortProductsDialog from "./components/SortProductsDialog.vue";
import BulkEditProductsDialog from "./components/BulkEditProductsDialog.vue";
import BulkProductDeleteActions from "./components/BulkProductDeleteActions.vue";
import ConfirmDialog from "../../components/ConfirmDialog.vue";
import {
  useAdminStore,
  type Category,
  type CatalogSort,
  type CatalogSortDirection,
  type MediaImage,
  type BulkProductInfoUpdate,
  type Product,
  type SortOrderItem,
} from "../../stores/admin";
import { formatCurrency } from "../../utils/currency";

const store = useAdminStore();
store.catalogLoading = true;
const route = useRoute();
const router = useRouter();
const menuReturnId = computed(() =>
  store.canAccessPage("menus") &&
  typeof route.query.addProductFromMenu === "string"
    ? route.query.addProductFromMenu
    : null,
);
const menuReturnRoute = computed(() => {
  const menuId = menuReturnId.value;
  return menuId === null
    ? null
    : { name: "menus", query: menuId ? { menuId } : {} };
});
const { locale, t } = useI18n();
const relativeNow = ref(Date.now());
let relativeTimeTimer = 0;
const query = ref("");
const category = ref("");
const revenueGroup = ref("");
const tagIds = ref<string[]>([]);
watch(() => store.business.id, () => { tagIds.value = []; });
const revenueGroupOptions = computed(() => [
  { label: t("revenueGroups.all"), value: "" },
  ...store.catalogRevenueGroups.map(group => ({
    label: group.name + (group.enabled ? "" : " (" + t("revenueGroups.inactive") + ")"),
    value: group.id,
  })),
]);
const expandedCategoryIds = reactive(new Set<string>());
const sortBy = ref<CatalogSort>("sort-order");
const sortDirection = ref<CatalogSortDirection>("asc");
const catalogSortStorageKey = computed(
  () =>
    `angkor_emenu_catalog_sort:${store.business.id || store.business.slug || "default"}`,
);
const catalogSortValues = new Set<CatalogSort>([
  "sort-order",
  "name-km",
  "name-en",
  "name-zh",
  "created-at",
  "updated-at",
]);

function isAvailableCatalogSort(value: unknown): value is CatalogSort {
  if (!catalogSortValues.has(value as CatalogSort)) return false;
  if (value === "name-en") return Boolean(store.business.enableEn);
  if (value === "name-zh") return Boolean(store.business.enableZh);
  return true;
}

function restoreCatalogSort() {
  try {
    const saved = JSON.parse(
      localStorage.getItem(catalogSortStorageKey.value) || "null",
    ) as { sortBy?: unknown; sortDirection?: unknown } | null;
    sortBy.value = isAvailableCatalogSort(saved?.sortBy)
      ? saved.sortBy
      : "sort-order";
    sortDirection.value =
      saved?.sortDirection === "asc" || saved?.sortDirection === "desc"
        ? saved.sortDirection
        : "asc";
  } catch {
    sortBy.value = "sort-order";
    sortDirection.value = "asc";
  }
}

function persistCatalogSort() {
  try {
    localStorage.setItem(
      catalogSortStorageKey.value,
      JSON.stringify({
        sortBy: sortBy.value,
        sortDirection: sortDirection.value,
      }),
    );
  } catch {
    // Sorting still works when browser storage is unavailable.
  }
}
restoreCatalogSort();
type CatalogQuickFilter =
  "all" | "published" | "unpublished" | "featured" | "missing-photos";
const quickFilter = ref<CatalogQuickFilter>("all");
const catalogQuickFilters = [
  { value: "all", count: "all", label: "menus.allProducts", icon: undefined },
  { value: "published", count: "published", label: "menus.publishedProducts", icon: Eye },
  { value: "unpublished", count: "unpublished", label: "menus.unpublishedProduct", icon: EyeOff },
  { value: "featured", count: "featured", label: "menus.featuredProducts", icon: Sparkles },
  { value: "missing-photos", count: "missingPhotos", label: "menus.missingPhotos", icon: ImageOff },
] as const;

function isQuickFilterActive(filter: CatalogQuickFilter) {
  return quickFilter.value === filter && (filter !== "all" || (!category.value && !revenueGroup.value && !tagIds.value.length));
}
const mobileFiltersOpen = ref(false);
const categoryManagerOpen = ref(false);
const categoryManagerError = ref("");
const categoryVisibilitySavingId = ref("");
const categoryOpen = ref(false);
const productEditor = ref<InstanceType<typeof ProductEditorDialog>>();
const bulkEditDialog = ref<InstanceType<typeof BulkEditProductsDialog>>();
const bulkEditOpen = ref(false);
const bulkEditLoading = ref(false);
const bulkEditSaving = ref(false);
const bulkEditError = ref("");
const bulkEditLoadError = ref("");
let bulkEditRequestId = 0;
const bulkEditProducts = ref<Product[]>([]);
const bulkEditDirty = ref(false);
const bulkDeleteSelecting = ref(false);
const bulkDeleteIds = ref<string[]>([]);
const sortCategoriesOpen = ref(false);
const sortProductsOpen = ref(false);
const saving = ref(false);
const sortSaving = ref(false);
const formError = ref("");
const sortError = ref("");
const editingCategoryId = ref("");
const subcategoryParentId = ref("");
const categoryToDelete = ref<Category | null>(null);
const deletingCategory = ref(false);
const categoryDeleteError = ref("");
const productToDelete = ref<Product | null>(null);
const deletingProduct = ref(false);
const deleteError = ref("");
const catalogError = ref("");
const sortableProducts = ref<Product[]>([]);
const newCategory = reactive({
  nameKm: "",
  nameEn: "",
  nameZh: "",
  parentId: "",
  defaultRevenueGroup: "",
  productCodeSeriesId: "",
  imageMediaId: "",
  images: [] as MediaImage[],
  sortOrder: 0,
  isActive: true,
});
const createProductSeriesOpen = ref(false);
function selectCreatedProductSeries(id: string) {
  newCategory.productCodeSeriesId = id;
  createProductSeriesOpen.value = false;
}
const parentDefaults = computed(() => inheritedCategoryDefaults(store.categories, newCategory.parentId));
const categoryProductSeriesOptions = computed(() => {
  const inherited = store.catalogProductCodeSeries.find(series => series.id === parentDefaults.value.productCodeSeriesId);
  return [
    { value: "", label: inherited ? t("productCodes.inheritSeries", { name: inherited.name }) : t("productCodes.noSeries") },
    ...store.catalogProductCodeSeries.map(series => ({ value: series.id, label: series.name })),
  ];
});
const categoryRevenueGroupOptions = computed(() => [
  { value: "", label: parentDefaults.value.revenueGroup
    ? t("revenueGroups.useCategoryDefault", { name: store.catalogRevenueGroups.find(group => group.id === parentDefaults.value.revenueGroup)?.name || "" })
    : t("revenueGroups.noDefault") },
  ...store.catalogRevenueGroups
    .filter(group => group.enabled || group.id === store.categories.find(category => category.id === editingCategoryId.value)?.defaultRevenueGroup)
    .map(group => ({ value: group.id, label: group.name + (group.enabled ? "" : " (" + t("revenueGroups.inactive") + ")") })),
]);
const searchPending = ref(false);
const catalogBusy = computed(() => searchPending.value || store.catalogLoading);
const filtered = computed(() => catalogBusy.value ? [] : store.products);
const canStartBulkDelete = computed(
  () => !bulkDeleteSelecting.value && filtered.value.length > 0 && !catalogError.value,
);
const catalogSortOptions = computed<{ value: CatalogSort; label: string }[]>(
  () => [
    { value: "sort-order", label: "លំដាប់ (sort_order)" },
    { value: "name-km", label: "ឈ្មោះមុខម្ហូប · ខ្មែរ" },
    ...(store.business.enableEn
      ? [{ value: "name-en" as const, label: "ឈ្មោះមុខម្ហូប · English" }]
      : []),
    ...(store.business.enableZh
      ? [{ value: "name-zh" as const, label: "ឈ្មោះមុខម្ហូប · 中文" }]
      : []),
    { value: "created-at", label: "កាលបរិច្ឆេទបង្កើត" },
    { value: "updated-at", label: "កែប្រែចុងក្រោយ" },
  ],
);
const currentPage = computed(() => store.catalogPagination.page);
const totalPages = computed(() =>
  Math.max(
    1,
    Math.ceil(store.catalogPagination.total / store.catalogPagination.pageSize),
  ),
);
const hasActiveFilter = computed(
  () => Boolean(category.value) || Boolean(revenueGroup.value) || Boolean(tagIds.value.length) || quickFilter.value !== "all",
);
const activeFilterLabel = computed(() => {
  const labels: Record<CatalogQuickFilter, string> = {
    all: "តម្រង",
    published: "បានផ្សាយ",
    unpublished: "មិនបានផ្សាយ",
    featured: "មុខម្ហូបពិសេស",
    "missing-photos": "គ្មានរូបថត",
  };
  const parts: string[] = [];
  if (category.value) {
    const selected = store.categories.find(item => item.id === category.value);
    parts.push(selected?.nameKm || selected?.name || "ប្រភេទ");
  }
  if (quickFilter.value !== "all") parts.push(labels[quickFilter.value]);
  if (revenueGroup.value) parts.push(store.catalogRevenueGroups.find(group => group.id === revenueGroup.value)?.name || t("revenueGroups.label"));
  if (tagIds.value.length) parts.push(t("tags.selectedCount", { count: tagIds.value.length }));
  return parts.join(" · ") || labels.all;
});
const editingCategory = computed(() => store.categories.find(({ id }) => id === editingCategoryId.value));
const availableParentCategories = computed(() => {
  const parents = store.topCategories.filter(({ id }) => id !== editingCategoryId.value);
  const currentParentId = subcategoryParentId.value || editingCategory.value?.parentId;
  const nestedParent = store.categories.find(({ id, parentId }) => id === currentParentId && parentId);
  return nestedParent ? [...parents, nestedParent] : parents;
});
const editingCategoryProductCount = computed(() =>
  editingCategoryId.value
    ? Number(store.catalogCounts.byCategory[editingCategoryId.value] || 0)
    : 0,
);
const editingCategoryChildCount = computed(() =>
  editingCategoryId.value
    ? store.categories.filter(
        (item) => item.parentId === editingCategoryId.value,
      ).length
    : 0,
);
const canDeleteEditingCategory = computed(
  () =>
    Boolean(editingCategoryId.value) &&
    editingCategoryProductCount.value === 0 &&
    editingCategoryChildCount.value === 0,
);
const categoryDeleteHelp = computed(() => {
  if (canDeleteEditingCategory.value)
    return t("pages.catalog.categoryManager.deleteReady");
  if (
    editingCategoryProductCount.value > 0 &&
    editingCategoryChildCount.value > 0
  )
    return t("pages.catalog.categoryManager.deleteBlockedBoth", {
      products: editingCategoryProductCount.value,
      children: editingCategoryChildCount.value,
    });
  if (editingCategoryProductCount.value > 0)
    return t("pages.catalog.categoryManager.deleteBlockedProducts", {
      count: editingCategoryProductCount.value,
    });
  return t("pages.catalog.categoryManager.deleteBlockedChildren", {
    count: editingCategoryChildCount.value,
  });
});
const categoryName = (id: string) =>
  store.categories.find((x) => x.id === id)?.nameKm || "មិនទាន់ដាក់ប្រភេទ";
const categoryRows = computed(() => {
  const childrenByParent = new Map<string, Category[]>();
  for (const item of store.categories) {
    if (!item.parentId) continue;
    const siblings = childrenByParent.get(item.parentId) ?? [];
    siblings.push(item);
    childrenByParent.set(item.parentId, siblings);
  }
  for (const siblings of childrenByParent.values()) {
    siblings.sort(
      (a, b) =>
        Number(a.sortOrder ?? 0) - Number(b.sortOrder ?? 0) ||
        (a.nameKm || a.name).localeCompare(b.nameKm || b.name),
    );
  }

  const rows: { item: Category; depth: number }[] = [];
  function append(items: Category[], depth: number) {
    for (const item of items) {
      rows.push({ item, depth });
      append(childrenByParent.get(item.id) ?? [], depth + 1);
    }
  }
  append(store.topCategories, 0);
  return rows;
});
const orderedCategories = computed(() => categoryRows.value.map(({ item }) => item));
const categoryFilterCounts = computed(() => {
  const counts = { ...store.catalogCounts.byCategory };
  const rows = categoryRows.value;
  // Visit descendants before their parents so each subtotal is added once.
  for (let index = rows.length - 1; index >= 0; index--) {
    const { item } = rows[index];
    if (!item.parentId) continue;
    counts[item.parentId] = (counts[item.parentId] || 0) + (counts[item.id] || 0);
  }
  return counts;
});
const money = (amount: number) =>
  formatCurrency(amount, store.business.currency);
const relativeTimeFormatter = computed(
  () =>
    new Intl.RelativeTimeFormat(locale.value === "km" ? "km-KH" : "en", {
      numeric: "auto",
    }),
);

function productTimestamp(product: Product) {
  return product.createdAt || product.updatedAt || "";
}

function parseProductTimestamp(product: Product) {
  const value = productTimestamp(product);
  if (!value) return null;
  const normalized = /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(value)
    ? `${value.replace(" ", "T")}Z`
    : value;
  const date = new Date(normalized);
  return Number.isNaN(date.getTime()) ? null : date;
}

function productTimeAgo(product: Product) {
  const date = parseProductTimestamp(product);
  if (!date) return "";
  const seconds = (date.getTime() - relativeNow.value) / 1000;
  const absoluteSeconds = Math.abs(seconds);
  let value: number;
  let unit: Intl.RelativeTimeFormatUnit;
  if (absoluteSeconds < 60) {
    value = Math.round(seconds);
    unit = "second";
  } else if (absoluteSeconds < 3600) {
    value = Math.round(seconds / 60);
    unit = "minute";
  } else if (absoluteSeconds < 86400) {
    value = Math.round(seconds / 3600);
    unit = "hour";
  } else if (absoluteSeconds < 2_592_000) {
    value = Math.round(seconds / 86400);
    unit = "day";
  } else if (absoluteSeconds < 31_536_000) {
    value = Math.round(seconds / 2_592_000);
    unit = "month";
  } else {
    value = Math.round(seconds / 31_536_000);
    unit = "year";
  }
  return relativeTimeFormatter.value.format(value, unit);
}

function absoluteProductTime(product: Product) {
  const date = parseProductTimestamp(product);
  if (!date) return "";
  return new Intl.DateTimeFormat(locale.value === "km" ? "km-KH" : "en", {
    dateStyle: "medium",
    timeStyle: "short",
  }).format(date);
}

function setQuickFilter(filter: CatalogQuickFilter) {
  category.value = "";
  quickFilter.value = filter;
  if (filter === "all") { revenueGroup.value = ""; tagIds.value = []; }
}

function showCategory(categoryId: string) {
  category.value = categoryId;
  quickFilter.value = "all";
}

function setExpandedCategories(ids: string[]) {
  expandedCategoryIds.clear();
  for (const id of ids) expandedCategoryIds.add(id);
}

function applyMobileQuickFilter(filter: CatalogQuickFilter) {
  setQuickFilter(filter);
  mobileFiltersOpen.value = false;
}

function applyMobileCategoryFilter(categoryId: string) {
  showCategory(categoryId);
  mobileFiltersOpen.value = false;
}

function clearMobileFilter() {
  setQuickFilter("all");
  mobileFiltersOpen.value = false;
}

function openCategoryManager() {
  categoryManagerError.value = "";
  categoryManagerOpen.value = true;
}

function openCategoryManagerFromFilters() {
  mobileFiltersOpen.value = false;
  openCategoryManager();
}

function closeCategoryManager() {
  if (categoryVisibilitySavingId.value) return;
  categoryManagerOpen.value = false;
  categoryManagerError.value = "";
}

async function toggleCategoryVisibility(item: Category, isActive: boolean) {
  if (categoryVisibilitySavingId.value) return;
  categoryVisibilitySavingId.value = item.id;
  categoryManagerError.value = "";
  try {
    await store.updateCategory(item.id, {
      ...item,
      nameKm: item.nameKm || item.name,
      nameEn: item.nameEn || item.nameKm || item.name,
      nameZh: item.nameZh || item.nameKm || item.name,
      parentId: item.parentId || "",
      imageMediaId: item.imageMediaId || "",
      sortOrder: Number(item.sortOrder ?? 0),
      isActive,
    });
    await loadPage(currentPage.value);
  } catch (error) {
    categoryManagerError.value =
      error instanceof Error
        ? error.message
        : t("pages.catalog.categoryManager.visibilityError");
  } finally {
    categoryVisibilitySavingId.value = "";
  }
}

function openBulkEdit() {
  bulkEditOpen.value = true;
  bulkEditError.value = "";
  bulkEditProducts.value = [];
  void loadBulkEditProducts();
}
async function loadBulkEditProducts() {
  const requestId = ++bulkEditRequestId;
  bulkEditLoading.value = true;
  bulkEditLoadError.value = "";
  try {
    const products = await store.fetchAllProducts();
    if (requestId === bulkEditRequestId) bulkEditProducts.value = products;
  } catch (error) {
    if (requestId === bulkEditRequestId) bulkEditLoadError.value =
      error instanceof Error ? error.message : t("pages.catalog.bulkEdit.loadFailed");
  } finally {
    if (requestId === bulkEditRequestId) bulkEditLoading.value = false;
  }
}

function closeBulkEdit() {
  if (bulkEditSaving.value) return;
  bulkEditOpen.value = false;
  bulkEditRequestId++;
  bulkEditLoading.value = false;
  bulkEditLoadError.value = "";
  bulkEditError.value = "";
  bulkEditProducts.value = [];
  bulkEditDirty.value = false;
}

async function saveBulkEdit(items: BulkProductInfoUpdate[]) {
  bulkEditSaving.value = true;
  bulkEditError.value = "";
  try {
    await store.bulkUpdateProductInfo(items);
    bulkEditOpen.value = false;
    bulkEditProducts.value = [];
    bulkEditDirty.value = false;
    await loadPage(currentPage.value);
  } catch (error) {
    bulkEditError.value =
      error instanceof Error
        ? error.message
        : "មិនអាចរក្សាទុកការកែសម្រួលបានទេ។";
  } finally {
    bulkEditSaving.value = false;
  }
}

onBeforeRouteLeave(() => {
  if (!bulkEditOpen.value || bulkEditSaving.value || !bulkEditDirty.value)
    return true;
  return bulkEditDialog.value?.confirmDiscard() ?? false;
});

const catalogFilters = computed(() => ({
  query: query.value,
  categoryId: category.value,
  revenueGroup: revenueGroup.value,
  tagIds: tagIds.value,
  filter: quickFilter.value,
}));

async function loadPage(page = 1) {
  window.clearTimeout(searchTimer);
  searchPending.value = false;
  catalogError.value = "";
  try {
    await store.loadCatalogProducts({
      page,
      pageSize: adminCatalogPageSize,
      ...catalogFilters.value,
      sortBy: sortBy.value,
      sortDirection: sortDirection.value,
    });
  } catch (error) {
    catalogError.value =
      error instanceof Error ? error.message : "មិនអាចផ្ទុកមុខម្ហូបបានទេ។";
  }
}

let searchTimer = 0;
let catalogMounted = false;
watch(query, () => {
  if (!catalogMounted) return;
  searchPending.value = true;
  window.clearTimeout(searchTimer);
  searchTimer = window.setTimeout(() => void loadPage(1), 300);
});
watch([category, revenueGroup, tagIds, quickFilter, sortBy, sortDirection], () => {
  if (catalogMounted) void loadPage(1);
});
watch([sortBy, sortDirection], persistCatalogSort, { flush: "sync" });
onMounted(() => {
  catalogMounted = true;
  relativeTimeTimer = window.setInterval(() => {
    relativeNow.value = Date.now();
  }, 60_000);
  void loadPage(1).then(() => {
    if (catalogMounted && menuReturnRoute.value && !productEditor.value?.productOpen)
      openNewProduct();
  });
});
onBeforeUnmount(() => {
  catalogMounted = false;
  window.clearTimeout(searchTimer);
  window.clearInterval(relativeTimeTimer);
});

watch(
  () => route.query.filter,
  (filter) => {
    if (filter === "missing-photos" || filter === "published" || filter === "unpublished") setQuickFilter(filter);
    else if (quickFilter.value !== "all") quickFilter.value = "all";
  },
  { immediate: true },
);

function resetCategory() {
  createProductSeriesOpen.value = false;
  editingCategoryId.value = "";
  subcategoryParentId.value = "";
  Object.assign(newCategory, {
    nameKm: "",
    nameEn: "",
    nameZh: "",
    parentId: "",
    defaultRevenueGroup: "",
    productCodeSeriesId: "",
    imageMediaId: "",
    images: [],
    sortOrder: 0,
    isActive: true,
  });
}
function openNewProduct() {
  if (!store.isReadOnly) productEditor.value?.openNewProduct();
}
function openEditProduct(item: Product) {
  if (!store.isReadOnly) productEditor.value?.openEditProduct(item, store.priceEntries);
}
function returnToMenu() {
  if (menuReturnRoute.value) void router.replace(menuReturnRoute.value);
}
function handleProductSaved(wasEditing: boolean, keepOpen: boolean) {
  if (menuReturnRoute.value && !keepOpen) returnToMenu();
  else void loadPage(wasEditing ? currentPage.value : 1);
}
function handleProductDeleted() {
  if (menuReturnRoute.value) returnToMenu();
  else void refreshAfterProductDelete();
}

function openNewCategory(parent?: Category) {
  if (store.isReadOnly || saving.value) return;
  resetCategory();
  subcategoryParentId.value = parent?.id ?? "";
  newCategory.parentId = subcategoryParentId.value;
  formError.value = "";
  categoryOpen.value = true;
}
function openEditCategory(item: Category) {
  if (store.isReadOnly || saving.value) return;
  subcategoryParentId.value = "";
  editingCategoryId.value = item.id;
  Object.assign(newCategory, {
    nameKm: item.nameKm || item.name,
    nameEn: item.nameEn || "",
    nameZh: item.nameZh || "",
    parentId: item.parentId || "",
    defaultRevenueGroup: item.defaultRevenueGroup || "",
    productCodeSeriesId: item.productCodeSeriesId || "",
    imageMediaId: item.imageMediaId || "",
    sortOrder: Number(item.sortOrder ?? 0),
    isActive: item.isActive !== 0 && item.isActive !== false,
    images:
      item.imageMediaId && item.imageUrl
        ? [{ id: item.imageMediaId, url: item.imageUrl }]
        : [],
  });
  formError.value = "";
  categoryOpen.value = true;
}
function requestDeleteCategory(item: Category) {
  if (store.isReadOnly || saving.value || deletingCategory.value ||
      store.catalogCounts.byCategory[item.id] > 0 ||
      store.categories.some(({ parentId }) => parentId === item.id)) return;
  categoryToDelete.value = item;
  categoryDeleteError.value = "";
}

function closeDeleteCategory() {
  if (deletingCategory.value) return;
  categoryToDelete.value = null;
  categoryDeleteError.value = "";
}

async function confirmDeleteCategory() {
  if (!categoryToDelete.value || deletingCategory.value || store.isReadOnly) return;
  deletingCategory.value = true;
  categoryDeleteError.value = "";
  const categoryId = categoryToDelete.value.id;
  try {
    await store.remove("categories", categoryId);
    if (category.value === categoryId) category.value = "";
    expandedCategoryIds.delete(categoryId);
    categoryToDelete.value = null;
    if (editingCategoryId.value === categoryId) closeCategory();
    await loadPage(currentPage.value);
  } catch (error) {
    categoryDeleteError.value =
      error instanceof Error
        ? error.message
        : t("pages.catalog.categoryManager.deleteError");
  } finally {
    deletingCategory.value = false;
  }
}

function requestDeleteProduct(item: Product) {
  productToDelete.value = item;
  deleteError.value = "";
}

function closeDeleteProduct() {
  if (deletingProduct.value) return;
  productToDelete.value = null;
  deleteError.value = "";
}

async function confirmDeleteProduct() {
  if (!productToDelete.value || deletingProduct.value) return;
  deletingProduct.value = true;
  deleteError.value = "";
  try {
    await store.remove("products", productToDelete.value.id);
    productToDelete.value = null;
    await refreshAfterProductDelete();
  } catch (error) {
    deleteError.value =
      error instanceof Error ? error.message : "មិនអាចលុបមុខម្ហូបបានទេ";
  } finally {
    deletingProduct.value = false;
  }
}

async function refreshAfterProductDelete() {
  await loadPage(currentPage.value);
  if (currentPage.value > totalPages.value)
    await loadPage(totalPages.value);
}
function closeCategory() {
  categoryOpen.value = false;
  formError.value = "";
  resetCategory();
}
function openSortCategories() {
  sortError.value = "";
  sortCategoriesOpen.value = true;
}
async function openSortProducts() {
  sortError.value = "";
  sortSaving.value = true;
  try {
    sortableProducts.value = await store.fetchAllProducts();
    sortProductsOpen.value = true;
  } catch (error) {
    catalogError.value =
      error instanceof Error
        ? error.message
        : "មិនអាចផ្ទុកមុខម្ហូបសម្រាប់រៀបលំដាប់បានទេ។";
  } finally {
    sortSaving.value = false;
  }
}
function closeSortDialogs() {
  if (sortSaving.value) return;
  sortCategoriesOpen.value = false;
  sortProductsOpen.value = false;
  sortError.value = "";
  sortableProducts.value = [];
}
async function saveCategoryOrder(items: SortOrderItem[]) {
  sortSaving.value = true;
  sortError.value = "";
  try {
    await store.reorderCategories(items);
    sortCategoriesOpen.value = false;
    sortProductsOpen.value = false;
  } catch (error) {
    sortError.value =
      error instanceof Error
        ? error.message
        : "មិនអាចរក្សាទុកលំដាប់ប្រភេទបានទេ";
  } finally {
    sortSaving.value = false;
  }
}
async function saveProductOrder(categoryId: string, items: SortOrderItem[]) {
  sortSaving.value = true;
  sortError.value = "";
  try {
    await store.reorderProducts(categoryId, items);
    sortCategoriesOpen.value = false;
    sortProductsOpen.value = false;
    sortableProducts.value = [];
    await loadPage(currentPage.value);
  } catch (error) {
    sortError.value =
      error instanceof Error
        ? error.message
        : "មិនអាចរក្សាទុកលំដាប់មុខម្ហូបបានទេ";
  } finally {
    sortSaving.value = false;
  }
}
async function saveCategory() {
  if (saving.value || store.isReadOnly) return;
  saving.value = true;
  formError.value = "";
  try {
    const payload = {
      ...newCategory,
      name: newCategory.nameKm,
      nameEn: newCategory.nameEn.trim() || newCategory.nameKm.trim(),
      nameZh: newCategory.nameZh.trim() || newCategory.nameKm.trim(),
      imageUrl: newCategory.images[0]?.url || "",
    };
    if (editingCategoryId.value)
      await store.updateCategory(editingCategoryId.value, payload);
    else {
      await store.addCategory(payload);
      if (subcategoryParentId.value) expandedCategoryIds.add(subcategoryParentId.value);
    }
    closeCategory();
    await loadPage(currentPage.value);
  } catch (error) {
    formError.value =
      error instanceof Error ? error.message : "មិនអាចរក្សាទុកប្រភេទបានទេ";
  } finally {
    saving.value = false;
  }
}
useWorkspacePageActions("catalog", {
  "new-product": openNewProduct,
  "new-category": () => openNewCategory(),
  "bulk-edit-products": openBulkEdit,
  "sort-categories": openSortCategories,
  "sort-products": openSortProducts,
}, () => !store.loading && !store.catalogLoading);
</script>
