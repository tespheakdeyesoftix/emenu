<template>
  <PageHeader :title="t('nav.revenueGroups')">
    <ResponsiveActionButton
      icon="lucide-plus"
      :label="t('revenueGroups.add')"
      variant="solid"
      size="lg"
      :disabled="loading || store.isReadOnly"
      @click="edit()"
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
    <template v-else>
      <div class="overflow-x-auto">
        <ResponsiveListView
          :columns="columns"
          :rows="groups"
          row-key="id"
          :options="{
            selectable: false,
            rowHeight: 64,
            getRowRoute: () => null,
          }"
          class="!w-full !min-w-[540px] p-2"
        >
          <template #cell="{ column, row }">
            <span
              v-if="column.key === 'name'"
              class="truncate font-medium"
              :title="row.name"
              >{{ row.name }}</span
            >
            <Badge
              v-else-if="column.key === 'enabled'"
              :theme="row.enabled ? 'green' : 'gray'"
              :label="
                t(
                  row.enabled
                    ? 'revenueGroups.active'
                    : 'revenueGroups.inactive',
                )
              "
            />
            <div v-else class="flex w-full justify-end gap-2">
              <Button
                variant="subtle"
                icon-left="lucide-pencil"
                :disabled="store.isReadOnly"
                :aria-label="t('revenueGroups.editFor', { name: row.name })"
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
    :title="t(draft?.id ? 'revenueGroups.edit' : 'revenueGroups.add')"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form
      v-if="draft"
      id="revenue-group-form"
      class="space-y-5"
      @submit.prevent="save"
    >
      <TextInput
        v-model="draft.name"
        :label="t('revenueGroups.name')"
        size="lg"
        variant="outline"
        required
        maxlength="100"
        :disabled="saving"
      />
      <Checkbox
        v-model="draft.enabled"
        :label="t('revenueGroups.active')"
        :disabled="saving"
      />
      <p class="m-0 text-sm text-ink-gray-6">
        {{ t("revenueGroups.activeHelp") }}
      </p>
      <Alert v-if="saveError" theme="red" :description="saveError" />
    </form>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button size="lg" :disabled="saving" @click="close">{{
          t("common.cancel")
        }}</Button>
        <Button
          variant="solid"
          size="lg"
          type="submit"
          form="revenue-group-form"
          :loading="saving"
          :disabled="saving || !draft?.name.trim() || store.isReadOnly"
          >{{ t("common.save") }}</Button
        >
      </div></template
    >
  </ModalPanel>
  <ConfirmDialog
    :open="Boolean(removeTarget)"
    :title="t('revenueGroups.delete')"
    :message="t('revenueGroups.deleteMessage', { name: removeTarget?.name })"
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
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import type { RevenueGroup } from "../../../../shared/revenueGroups";
import { ControlRequestError, useAdminStore } from "../stores/admin";
import PageHeader from "../components/PageHeader.vue";
import ModalPanel from "../components/ModalPanel.vue";
import ConfirmDialog from "../components/ConfirmDialog.vue";
const { t } = useI18n(),
  store = useAdminStore(),
  endpoint = "/api/admin/pos/revenue-groups";
const groups = ref<RevenueGroup[]>([]),
  revision = ref(""),
  loading = ref(true),
  saving = ref(false),
  removing = ref(false);
const loadError = ref(""),
  saveError = ref(""),
  removeError = ref("");
const draft = ref<RevenueGroup | null>(null),
  removeTarget = ref<RevenueGroup | null>(null);
const columns = computed(() => [
  { key: "name", label: t("revenueGroups.name"), width: "minmax(220px,2fr)" },
  {
    key: "enabled",
    label: t("pages.orders.status"),
    width: "minmax(100px,1fr)",
  },
  { key: "actions", label: "", width: "150px", align: "end" },
]);
function message(error: unknown) {
  return error instanceof ControlRequestError && error.serverMessage
    ? error.serverMessage
    : error instanceof Error
      ? error.message
      : t("revenueGroups.failed");
}
function accept(result: { revenue_groups: RevenueGroup[]; revision: string }) {
  groups.value = result.revenue_groups;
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
function edit(group?: RevenueGroup) {
  if (store.isReadOnly) return;
  saveError.value = "";
  draft.value = group ? { ...group } : { id: "", name: "", enabled: true };
}
function close() {
  if (!saving.value) draft.value = null;
}
async function refreshAfterConflict(error: unknown) {
  if (error instanceof ControlRequestError && error.status === 409)
    await load();
}
async function save() {
  if (!draft.value?.name.trim() || saving.value || store.isReadOnly) return;
  saving.value = true;
  saveError.value = "";
  try {
    const { id, name, enabled } = draft.value;
    accept(
      await store.request(endpoint + (id ? "/" + id : ""), {
        method: id ? "PATCH" : "POST",
        body: JSON.stringify({ name, enabled, revision: revision.value }),
      }),
    );
    draft.value = null;
    toast.success(t("revenueGroups.saved"));
  } catch (error) {
    saveError.value = message(error);
    await refreshAfterConflict(error);
  } finally {
    saving.value = false;
  }
}
function askRemove(group: RevenueGroup) {
  removeError.value = "";
  removeTarget.value = group;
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
    toast.success(t("revenueGroups.deleted"));
  } catch (error) {
    removeError.value = message(error);
    await refreshAfterConflict(error);
  } finally {
    removing.value = false;
  }
}
onMounted(load);
useWorkspacePageActions("revenueGroups", { "new-revenue-group": () => edit() }, () => !loading.value);
</script>
