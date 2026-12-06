<template>
  <PageHeader :title="t('nav.deliveryCompanies')">
    <PageCreateActions
      :actions="[{ label: t('deliveryCompanies.add'), disabled: loading || store.isReadOnly, onClick: () => edit() }]"
    />
  </PageHeader>
  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText
      v-if="loading"
      :text="t('common.loading')"
      role="status"
      class="p-6"
    />
    <Alert
      v-else-if="loadError"
      theme="red"
      :description="loadError"
      class="m-4"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <div
      v-else-if="!companies.length"
      class="flex flex-col items-center gap-3 px-6 py-12 text-center"
    >
      <Truck :size="32" class="text-ink-gray-4" aria-hidden="true" />
      <p class="mb-0 font-semibold">{{ t("deliveryCompanies.empty") }}</p>
      <p class="mb-0 max-w-lg text-sm text-ink-gray-6">
        {{ t("deliveryCompanies.help") }}
      </p>
      <ResponsiveActionButton
        :disabled="store.isReadOnly" icon="lucide-plus" :label="t('deliveryCompanies.add')" @click="edit()" />
    </div>
    <template v-else>
      <p
        class="mb-0 border-b border-outline-gray-1 px-5 py-4 text-sm text-ink-gray-6"
      >
        {{ t("deliveryCompanies.help") }}
      </p>
      <div class="overflow-x-auto">
        <ResponsiveListView
          :columns="columns"
          :rows="companies"
          row-key="id"
          :options="{
            selectable: false,
            rowHeight: 76,
            getRowRoute: () => null,
          }"
          class="!w-full !min-w-[600px] p-2"
        >
          <template #cell="{ column, row }">
            <div
              v-if="column.key === 'name'"
              class="flex min-w-0 items-center gap-3"
            >
              <div
                class="grid size-12 shrink-0 place-items-center overflow-hidden rounded-lg border border-outline-gray-1 bg-surface-gray-2"
              >
                <FallbackImage
                  v-if="row.logo_url"
                  :src="row.logo_url"
                  :alt="row.name"
                  class="size-full object-contain"
                >
                  <template #fallback
                    ><Truck :size="22" class="text-ink-gray-5"
                  /></template>
                </FallbackImage>
                <Truck v-else :size="22" class="text-ink-gray-5" />
              </div>
              <span class="truncate font-medium" :title="row.name">{{
                row.name
              }}</span>
            </div>
            <Badge
              v-else-if="column.key === 'enabled'"
              :theme="row.enabled ? 'green' : 'gray'"
              :label="
                t(
                  row.enabled
                    ? 'deliveryCompanies.active'
                    : 'deliveryCompanies.inactive',
                )
              "
            />
            <div v-else class="flex w-full justify-end gap-2">
              <Button
                variant="subtle"
                icon-left="lucide-pencil"
                :disabled="store.isReadOnly"
                :aria-label="t('deliveryCompanies.editFor', { name: row.name })"
                @click.stop="edit(row)"
                >{{ t("common.edit") }}</Button
              >
              <Dropdown
                :options="[
                  {
                    label: t('common.delete'),
                    icon: 'lucide-trash-2',
                    theme: 'red',
                    onClick: () => askRemove(row),
                  },
                ]"
                align="end"
              >
                <template #trigger
                  ><Button
                    variant="ghost"
                    icon="lucide-ellipsis"
                    :disabled="store.isReadOnly"
                    :aria-label="t('common.actionsFor', { name: row.name })"
                    @click.stop
                /></template>
              </Dropdown>
            </div>
          </template>
        </ResponsiveListView>
      </div>
    </template>
  </section>
  <ModalPanel
    :open="Boolean(draft)"
    :title="t(draft?.id ? 'deliveryCompanies.edit' : 'deliveryCompanies.add')"
    :close-on-backdrop="!busy"
    @close="close"
  >
    <form
      v-if="draft"
      id="delivery-company-form"
      class="space-y-5"
      @submit.prevent="save"
    >
      <TextInput
        v-model="draft.name"
        :label="t('deliveryCompanies.name')"
        size="lg"
        variant="outline"
        required
        maxlength="120"
        :disabled="busy"
      />
      <div>
        <span class="label">{{ t("deliveryCompanies.logo") }}</span>
        <div class="flex flex-wrap items-center gap-4">
          <div
            class="grid size-24 place-items-center overflow-hidden rounded-xl border border-outline-gray-2 bg-surface-gray-2"
          >
            <FallbackImage
              v-if="draft.logo_url"
              :src="draft.logo_url"
              :alt="draft.name || t('deliveryCompanies.logo')"
              class="size-full object-contain"
            >
              <template #fallback
                ><Truck :size="30" class="text-ink-gray-5"
              /></template>
            </FallbackImage>
            <Truck v-else :size="30" class="text-ink-gray-5" />
          </div>
          <div class="space-y-2">
            <ImageUploadButton
              :label="t('deliveryCompanies.uploadLogo')"
              :loading="uploading"
              :disabled="saving"
              @select="upload"
            />
            <Button
              v-if="draft.logo_media_id"
              variant="ghost"
              :disabled="busy"
              @click="
                draft.logo_media_id = null;
                draft.logo_url = null;
              "
              >{{ t("deliveryCompanies.removeLogo") }}</Button
            >
            <p class="m-0 text-sm text-ink-gray-5">
              {{ t("deliveryCompanies.logoHelp") }}
            </p>
          </div>
        </div>
      </div>
      <Checkbox
        v-model="draft.enabled"
        :label="t('deliveryCompanies.active')"
        :disabled="busy"
      />
      <p class="m-0 text-sm text-ink-gray-6">
        {{ t("deliveryCompanies.activeHelp") }}
      </p>
      <Alert v-if="saveError" theme="red" :description="saveError" />
    </form>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button size="lg" :disabled="busy" @click="close">{{
          t("common.cancel")
        }}</Button>
        <Button
          variant="solid"
          size="lg"
          type="submit"
          form="delivery-company-form"
          :loading="saving"
          :disabled="busy || !draft?.name.trim() || store.isReadOnly"
          >{{ t("common.save") }}</Button
        >
      </div></template
    >
  </ModalPanel>
  <ConfirmDialog
    :open="Boolean(removeTarget)"
    :title="t('deliveryCompanies.delete')"
    :message="
      t('deliveryCompanies.deleteMessage', { name: removeTarget?.name })
    "
    :busy="removing"
    :error="removeError"
    @close="removeTarget = null"
    @confirm="remove"
  />
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../composables/useWorkspacePageActions";
import {
  Alert,
  Badge,
  Button,
  Checkbox,
  Dropdown,
  LoadingText,
  TextInput,
  toast,
} from "frappe-ui";
import ResponsiveListView from "../components/ResponsiveListView.vue";
import { Truck } from "lucide-vue-next";
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import type { DeliveryCompanyView } from "../../../../shared/deliveryCompanies";
import FallbackImage from "../../../../shared/FallbackImage.vue";
import { ControlRequestError, useAdminStore } from "../stores/admin";
import PageHeader from "../components/PageHeader.vue";
import PageCreateActions from "../components/PageCreateActions.vue";
import ModalPanel from "../components/ModalPanel.vue";
import ConfirmDialog from "../components/ConfirmDialog.vue";
import ImageUploadButton from "../components/ImageUploadButton.vue";
const { t } = useI18n(),
  store = useAdminStore();
const endpoint = "/api/admin/pos/delivery-companies";
const companies = ref<DeliveryCompanyView[]>([]),
  revision = ref("");
const loading = ref(true),
  saving = ref(false),
  uploading = ref(false),
  removing = ref(false);
const loadError = ref(""),
  saveError = ref(""),
  removeError = ref("");
const draft = ref<DeliveryCompanyView | null>(null),
  removeTarget = ref<DeliveryCompanyView | null>(null);
const busy = computed(() => saving.value || uploading.value);
const columns = computed(() => [
  {
    key: "name",
    label: t("deliveryCompanies.name"),
    width: "minmax(260px,2fr)",
  },
  {
    key: "enabled",
    label: t("pages.orders.status"),
    width: "minmax(120px,1fr)",
  },
  { key: "actions", label: "", width: "150px", align: "end" },
]);
function message(error: unknown) {
  return error instanceof ControlRequestError && error.serverMessage
    ? error.serverMessage
    : error instanceof Error
      ? error.message
      : t("deliveryCompanies.failed");
}
function accept(result: {
  delivery_companies: DeliveryCompanyView[];
  revision: string;
}) {
  companies.value = result.delivery_companies;
  revision.value = result.revision;
}
async function load() {
  loading.value = true;
  loadError.value = "";
  try {
    accept(await store.request(endpoint));
  } catch (error) {
    loadError.value = message(error);
  } finally {
    loading.value = false;
  }
}
function edit(company?: DeliveryCompanyView) {
  if (store.isReadOnly) return;
  saveError.value = "";
  draft.value = company
    ? { ...company }
    : { id: "", name: "", logo_media_id: null, logo_url: null, enabled: true };
}
function close() {
  if (!busy.value) draft.value = null;
}
async function upload(event: Event) {
  const input = event.target as HTMLInputElement,
    file = input.files?.[0];
  if (!file || !draft.value || busy.value || store.isReadOnly) return;
  uploading.value = true;
  saveError.value = "";
  try {
    const image = await store.uploadMedia(file);
    draft.value.logo_media_id = image.id;
    draft.value.logo_url = image.url;
  } catch (error) {
    saveError.value = message(error);
  } finally {
    uploading.value = false;
    input.value = "";
  }
}
async function save() {
  if (!draft.value?.name.trim() || busy.value || store.isReadOnly) return;
  saving.value = true;
  saveError.value = "";
  try {
    const { id, name, logo_media_id, enabled } = draft.value;
    accept(
      await store.request(endpoint + (id ? "/" + id : ""), {
        method: id ? "PATCH" : "POST",
        body: JSON.stringify({
          revision: revision.value,
          name,
          logo_media_id,
          enabled,
        }),
      }),
    );
    draft.value = null;
    toast.success(t("deliveryCompanies.saved"));
  } catch (error) {
    saveError.value = message(error);
  } finally {
    saving.value = false;
  }
}
function askRemove(company: DeliveryCompanyView) {
  removeError.value = "";
  removeTarget.value = company;
}
async function remove() {
  if (!removeTarget.value || removing.value || store.isReadOnly) return;
  removing.value = true;
  removeError.value = "";
  try {
    accept(
      await store.request(endpoint + "/" + removeTarget.value.id, {
        method: "DELETE",
        body: JSON.stringify({ revision: revision.value }),
      }),
    );
    removeTarget.value = null;
    toast.success(t("deliveryCompanies.deleted"));
  } catch (error) {
    removeError.value = message(error);
  } finally {
    removing.value = false;
  }
}
onMounted(load);
useWorkspacePageActions("deliveryCompanies", { "new-delivery-company": () => edit() }, () => !loading.value);
</script>
