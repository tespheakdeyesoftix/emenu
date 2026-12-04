<template>
  <PageHeader :title="t('nav.posSaleTypes')">
    <ResponsiveActionButton
      icon="lucide-plus"
      :label="t('saleTypes.add')"
      size="lg"
      :disabled="loading || saving || store.isReadOnly || types.length >= 50"
      @click="
        newName = '';
        newRequireTable = false;
        adding = true;
      "
    />
    <Button
      size="lg"
      variant="solid"
      :loading="saving"
      :disabled="loading || saving || store.isReadOnly || !dirty || !valid"
      type="submit"
      form="sale-types-form"
      >{{ t("common.save") }}</Button
    >
  </PageHeader>
  <section class="card p-5">
    <LoadingText v-if="loading" :text="t('common.loading')" role="status" />
    <Alert
      v-else-if="loadError"
      theme="red"
      :title="loadError"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <form v-else id="sale-types-form" @submit.prevent="save">
      <p class="mb-4 text-sm text-ink-gray-6">{{ t("saleTypes.help") }}</p>
      <fieldset :disabled="saving || store.isReadOnly" class="grid gap-3">
        <div
          v-for="(type, index) in types"
          :key="type.code"
          class="flex flex-wrap items-center gap-4 rounded-lg border border-outline-gray-2 p-4"
        >
          <div class="min-w-0 flex-1 basis-52">
            <TextInput
              v-model="type.name"
              size="lg"
              variant="outline"
              required
              maxlength="80"
              :aria-label="t('saleTypes.nameFor', { code: type.code })"
            />
            <p class="mb-0 mt-1 text-sm text-ink-gray-5">
              <code>{{ type.code }}</code>
            </p>
          </div>
          <Checkbox
            v-model="type.require_table"
            :label="t('saleTypes.requireTable')"
            :aria-label="t('saleTypes.requireTableFor', { name: type.name })"
          />
          <Checkbox
            v-model="type.enabled"
            :label="t('saleTypes.enabled')"
            :aria-label="t('saleTypes.enableFor', { name: type.name })"
          />
          <div class="flex items-center gap-1">
            <Button
              variant="ghost"
              icon="lucide-arrow-up"
              :aria-label="t('menus.moveUp', { name: type.name })"
              :disabled="index === 0"
              @click="move(index, -1)"
            />
            <Button
              variant="ghost"
              icon="lucide-arrow-down"
              :aria-label="t('menus.moveDown', { name: type.name })"
              :disabled="index === types.length - 1"
              @click="move(index, 1)"
            />
          </div>
        </div>
      </fieldset>
      <p class="mt-4 text-sm text-ink-gray-6">
        {{ t("saleTypes.defaultHelp") }}
      </p>
      <Button v-if="dirty" variant="ghost" :disabled="saving" @click="load">{{
        t("saleTypes.discard")
      }}</Button>
      <Alert v-if="saveError" theme="red" class="mt-4" :title="saveError" />
    </form>
  </section>
  <ModalPanel
    :open="adding"
    :title="t('saleTypes.add')"
    @close="adding = false"
  >
    <form id="new-sale-type" @submit.prevent="addType">
      <TextInput
        v-model="newName"
        size="lg"
        variant="outline"
        required
        maxlength="80"
        :label="t('selling.name')"
      />
      <Checkbox
        v-model="newRequireTable"
        class="mt-4"
        :label="t('saleTypes.requireTable')"
      />
    </form>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button @click="adding = false">{{ t("common.cancel") }}</Button>
        <Button
          variant="solid"
          type="submit"
          form="new-sale-type"
          :disabled="!newName.trim()"
          >{{ t("common.add") }}</Button
        >
      </div></template
    >
  </ModalPanel>
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../composables/useWorkspacePageActions";
import {
  Alert,
  Button,
  Checkbox,
  LoadingText,
  TextInput,
  toast,
} from "frappe-ui";
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import type { SaleType } from "../../../../shared/saleTypes";
import { ControlRequestError, useAdminStore } from "../stores/admin";
import PageHeader from "../components/PageHeader.vue";
import ModalPanel from "../components/ModalPanel.vue";
const { t, locale } = useI18n();
const store = useAdminStore();
const types = ref<SaleType[]>([]),
  revision = ref(""),
  original = ref("");
const loading = ref(true),
  saving = ref(false),
  loadError = ref(""),
  saveError = ref("");
const adding = ref(false),
  newName = ref(""),
  newRequireTable = ref(false);
const dirty = computed(() => JSON.stringify(types.value) !== original.value);
const valid = computed(
  () =>
    types.value.some((type) => type.enabled) &&
    types.value.every((type) => type.name.trim()),
);
const endpoint = "/api/admin/pos/sale-types";
function message(error: unknown) {
  return error instanceof ControlRequestError &&
    locale.value === "en" &&
    error.serverMessage
    ? error.serverMessage
    : error instanceof Error
      ? error.message
      : t("selling.saveFailed");
}
function accept(result: { sale_types: SaleType[]; revision: string }) {
  types.value = result.sale_types;
  revision.value = result.revision;
  original.value = JSON.stringify(types.value);
}
async function load() {
  loading.value = true;
  loadError.value = "";
  saveError.value = "";
  try {
    accept(await store.request(endpoint));
  } catch (error) {
    loadError.value = message(error);
  } finally {
    loading.value = false;
  }
}
function move(index: number, change: number) {
  const target = index + change;
  if (saving.value || target < 0 || target >= types.value.length) return;
  [types.value[index], types.value[target]] = [
    types.value[target],
    types.value[index],
  ];
  types.value.forEach((type, index) => (type.sort_order = index));
}
function addType() {
  if (store.isReadOnly || !newName.value.trim() || types.value.length >= 50)
    return;
  const base = newName.value
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 34);
  const prefix = /^[a-z]/.test(base)
    ? base
    : "type_" + crypto.randomUUID().slice(0, 8);
  let code = prefix,
    index = 2;
  while (types.value.some((type) => type.code === code))
    code = prefix + "_" + index++;
  types.value.push({
    code,
    name: newName.value.trim(),
    enabled: true,
    require_table: newRequireTable.value,
    sort_order: types.value.length,
  });
  adding.value = false;
}
async function save() {
  if (saving.value || store.isReadOnly || !valid.value || !dirty.value) return;
  saving.value = true;
  saveError.value = "";
  try {
    accept(
      await store.request(endpoint, {
        method: "PUT",
        body: JSON.stringify({
          revision: revision.value,
          sale_types: types.value,
        }),
      }),
    );
    toast.success(t("saleTypes.saved"));
  } catch (error) {
    saveError.value = message(error);
  } finally {
    saving.value = false;
  }
}
onMounted(load);
useWorkspacePageActions("posSaleTypes", { "new-sale-type": () => {
  if (saving.value || types.value.length >= 50) return false;
  newName.value = "";
  newRequireTable.value = false;
  adding.value = true;
} }, () => !loading.value);
</script>
