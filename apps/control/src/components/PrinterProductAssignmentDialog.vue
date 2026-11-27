<template>
  <ModalPanel :open="true" size="large" mobile-fullscreen :title="t('printers.assignment.title', { name: printer.printer_name })"
    :close-on-backdrop="!saving" @close="close">
    <p class="mb-4 text-sm text-ink-gray-6">{{ t("printers.assignment.help") }}</p>
    <SettingsTabs v-model="mode" :tabs="tabs" :label="t('printers.assignment.method')">
      <TabPanel value="products" class="space-y-4">
        <div class="grid gap-3 sm:grid-cols-2">
          <TextInput v-model="query" type="search" size="lg" variant="outline" maxlength="120" :disabled="saving"
            :aria-label="t('printers.assignment.search')" :placeholder="t('printers.assignment.search')" />
          <Select v-model="categoryId" size="lg" variant="outline" :disabled="saving"
            :aria-label="t('printers.assignment.filterCategory')" :options="categoryOptions" />
        </div>
        <div class="flex flex-wrap items-center justify-between gap-2">
          <span class="text-sm text-ink-gray-6">{{ t("printers.assignment.matching", { count: total }) }}</span>
          <Button variant="ghost" :disabled="loading || saving || !products.length" @click="selectPage">{{ t("printers.assignment.selectPage") }}</Button>
        </div>
        <LoadingText v-if="loading" :text="t('common.loading')" role="status" />
        <Alert v-else-if="loadError" theme="red" :title="loadError"
          :primary-action="{ label: t('common.tryAgain'), onClick: () => loadProducts(page) }" />
        <p v-else-if="!products.length" class="py-6 text-center text-sm text-ink-gray-6">{{ t("printers.assignment.noProducts") }}</p>
        <div v-else class="grid max-h-64 grid-cols-1 gap-2 overflow-y-auto overscroll-contain sm:grid-cols-2">
          <div v-for="product in products" :key="product.id" class="flex min-w-0 items-center gap-3 rounded-lg border border-outline-gray-2 p-3">
            <Checkbox class="min-w-0 flex-1" :label="product.name" :description="[product.code, product.category_name].filter(Boolean).join(' · ')"
              :model-value="productIds.includes(product.id)" :disabled="saving"
              @update:model-value="checked => toggleProduct(product.id, Boolean(checked))" />
            <Badge v-if="product.assigned" theme="green" :label="t('printers.assignment.alreadyAssigned')" />
          </div>
        </div>
        <div v-if="page > 1 || hasMore" class="flex items-center justify-between gap-2">
          <Button :disabled="loading || saving || page === 1" @click="loadProducts(page - 1)">{{ t("pages.orders.previous") }}</Button>
          <span class="text-sm text-ink-gray-6">{{ t("pages.orders.page", { page }) }}</span>
          <Button :disabled="loading || saving || !hasMore" @click="loadProducts(page + 1)">{{ t("pages.orders.next") }}</Button>
        </div>
      </TabPanel>
      <TabPanel value="categories" class="space-y-3">
        <LoadingText v-if="loading" :text="t('common.loading')" role="status" />
        <Alert v-else-if="loadError" theme="red" :title="loadError"
          :primary-action="{ label: t('common.tryAgain'), onClick: () => loadProducts(page) }" />
        <p v-else-if="!categories.length" class="py-6 text-sm text-ink-gray-6">{{ t("printers.assignment.noCategories") }}</p>
        <PosCatalogPicker v-else v-model="categoryIds" :items="categories" :label="t('printers.assignment.categories')"
          :help="t('printers.assignment.categoryHelp')" :disabled="saving" />
      </TabPanel>
    </SettingsTabs>
    <Alert v-if="saveError" theme="red" :title="saveError" class="mt-4" />
    <template #footer>
      <div class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div class="flex flex-wrap items-center gap-2">
          <span class="text-sm font-medium">{{ t("printers.assignment.selected", { count: selectedCount }) }}</span>
          <Button variant="ghost" :disabled="saving || !(mode === 'products' ? productIds.length : categoryIds.length)" @click="clearSelection">{{ t("printers.assignment.clear") }}</Button>
        </div>
        <div class="flex justify-end gap-2">
          <Button size="lg" :disabled="saving" @click="close">{{ t("common.cancel") }}</Button>
          <Button size="lg" variant="solid" :loading="saving" :disabled="loading || !!loadError || saving || store.isReadOnly || !selectedCount"
            @click="assign">{{ t("printers.assignment.assign") }}</Button>
        </div>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Badge, Button, Checkbox, LoadingText, Select, TabPanel, TextInput, toast } from "frappe-ui";
import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type { Printer } from "../../../../shared/printers";
import { ControlRequestError, useAdminStore } from "../stores/admin";
import ModalPanel from "./ModalPanel.vue";
import PosCatalogPicker from "./PosCatalogPicker.vue";
import SettingsTabs from "./SettingsTabs.vue";

type Category = { id: string; name: string; parent_id: string | null; product_count: number };
type Product = { id: string; name: string; code: string | null; category_id: string; category_name: string; assigned: boolean };
const props = defineProps<{ printer: Printer }>();
const emit = defineEmits<{ close: []; assigned: [] }>();
const { t, locale } = useI18n();
const store = useAdminStore();
const endpoint = `/api/admin/pos/printers/${encodeURIComponent(props.printer.id)}/products`;
const mode = ref("products");
const tabs = computed(() => [
  { id: "products", label: t("printers.assignment.products") },
  { id: "categories", label: t("printers.assignment.categories") },
]);
const categories = ref<Category[]>([]);
const products = ref<Product[]>([]);
const productIds = ref<string[]>([]);
const categoryIds = ref<string[]>([]);
const query = ref("");
const categoryId = ref("");
const page = ref(1);
const total = ref(0);
const hasMore = ref(false);
const loading = ref(true);
const loadError = ref("");
const saving = ref(false);
const saveError = ref("");
let generation = 0;
let searchTimer = 0;
const categoryOptions = computed(() => {
  const options = [{ label: t("printers.assignment.allCategories"), value: "" }];
  const visited = new Set<string>();
  function append(parent: string | null, depth: number) {
    for (const category of categories.value.filter(category => category.parent_id === parent)) {
      if (visited.has(category.id)) continue;
      visited.add(category.id);
      options.push({ label: "— ".repeat(depth) + category.name, value: category.id });
      append(category.id, depth + 1);
    }
  }
  append(null, 0);
  for (const category of categories.value) if (!visited.has(category.id)) options.push({ label: category.name, value: category.id });
  return options;
});
const selectedCount = computed(() => {
  if (mode.value === "products") return productIds.value.length;
  const selected = new Set(categoryIds.value);
  const pending = [...selected];
  while (pending.length) {
    const parent = pending.pop();
    for (const category of categories.value) if (category.parent_id === parent && !selected.has(category.id)) {
      selected.add(category.id);
      pending.push(category.id);
    }
  }
  return categories.value.reduce((count, category) => count + (selected.has(category.id) ? Number(category.product_count) : 0), 0);
});
function message(cause: unknown) {
  return cause instanceof ControlRequestError && cause.serverMessage && locale.value === "en"
    ? cause.serverMessage : cause instanceof Error ? cause.message : t("printers.assignment.failed");
}
async function loadProducts(nextPage = 1) {
  const current = ++generation;
  loading.value = true;
  loadError.value = "";
  try {
    const params = new URLSearchParams({ page: String(nextPage), page_size: "50" });
    if (categoryId.value) params.set("category_id", categoryId.value);
    if (query.value.trim()) params.set("query", query.value.trim());
    const result = await store.request(`${endpoint}?${params}`);
    if (current !== generation) return;
    categories.value = result.categories;
    products.value = result.products;
    page.value = result.page;
    total.value = result.total;
    hasMore.value = result.has_more;
  } catch (cause) { if (current === generation) loadError.value = message(cause); }
  finally { if (current === generation) loading.value = false; }
}
function toggleProduct(id: string, checked: boolean) {
  productIds.value = checked ? [...new Set([...productIds.value,id])] : productIds.value.filter(value => value !== id);
}
function selectPage() { productIds.value = [...new Set([...productIds.value,...products.value.map(product => product.id)])]; }
function clearSelection() {
  if (mode.value === "products") productIds.value = [];
  else categoryIds.value = [];
}
function close() { if (!saving.value) emit("close"); }
async function assign() {
  if (saving.value || loading.value || store.isReadOnly || !selectedCount.value) return;
  saving.value = true;
  saveError.value = "";
  try {
    const result = await store.request(endpoint, { method: "POST", body: JSON.stringify(mode.value === "categories"
      ? { category_ids: categoryIds.value } : { product_ids: productIds.value }) });
    toast.success(t("printers.assignment.saved", { count: result.matched, added: result.added, existing: result.already_assigned }));
    emit("assigned");
  } catch (cause) { saveError.value = message(cause); }
  finally { saving.value = false; }
}
watch(query, () => { window.clearTimeout(searchTimer); searchTimer = window.setTimeout(() => void loadProducts(), 250); });
watch(categoryId, () => { window.clearTimeout(searchTimer); void loadProducts(); });
onMounted(() => loadProducts());
onBeforeUnmount(() => { generation++; window.clearTimeout(searchTimer); });
</script>
