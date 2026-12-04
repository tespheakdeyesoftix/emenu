<template>
  <PageHeader :title="t('tags.title')">
    <ResponsiveActionButton
      icon="lucide-plus"
      :label="t('tags.add')"
      variant="solid"
      size="lg"
      :disabled="loading || store.isReadOnly"
      @click="edit()"
    />
  </PageHeader>
  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText v-if="loading" :text="t('common.loading')" class="p-6" />
    <Alert
      v-else-if="error"
      theme="red"
      :title="error"
      class="m-4"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <p v-else-if="!tags.length" class="m-0 p-6 text-sm text-ink-gray-5">
      {{ t("tags.empty") }}
    </p>
    <div v-else class="overflow-x-auto p-2">
      <ResponsiveListView
        :columns="columns"
        :rows="tags"
        row-key="id"
        :options="{ selectable: false, rowHeight: 64, getRowRoute: () => null }"
        class="!w-full !min-w-[460px]"
      >
        <template #cell="{ column, row }">
          <DocumentTagChip v-if="column.key === 'name'" :tag="row" />
          <Badge
            v-else-if="column.key === 'enabled'"
            :theme="row.enabled ? 'green' : 'gray'"
            :label="t(row.enabled ? 'tags.active' : 'tags.inactive')"
          />
          <div v-else class="flex w-full justify-end gap-1">
            <Button
              variant="subtle"
              icon-left="lucide-pencil"
              :disabled="store.isReadOnly"
              :aria-label="t('tags.editFor', { name: row.name })"
              :label="t('common.edit')"
              @click.stop="edit(row)"
            />
            <Button
              variant="ghost"
              icon="lucide-trash-2"
              :disabled="store.isReadOnly"
              :aria-label="t('tags.deleteFor', { name: row.name })"
              @click.stop="askRemove(row)"
            />
          </div>
        </template>
      </ResponsiveListView>
    </div>
  </section>
  <ModalPanel
    :open="Boolean(draft)"
    :title="t(draft?.id ? 'tags.edit' : 'tags.add')"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form v-if="draft" id="tag-form" class="space-y-5" @submit.prevent="save">
      <TextInput
        v-model.trim="draft.name"
        :label="t('tags.name')"
        size="lg"
        variant="outline"
        required
        maxlength="80"
        :disabled="saving"
      />
      <ColorField
        v-model="draft.color"
        :label="t('tags.color')"
        :disabled="saving"
      />
      <Checkbox
        v-model="draft.enabled"
        :label="t('tags.active')"
        :disabled="saving"
      />
      <div class="flex items-center gap-3">
        <span class="text-sm text-ink-gray-5">{{ t("tags.preview") }}</span
        ><DocumentTagChip :tag="draft" />
      </div>
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button
          size="lg"
          :label="t('common.cancel')"
          :disabled="saving"
          @click="close"
        />
        <Button
          size="lg"
          variant="solid"
          type="submit"
          form="tag-form"
          :label="t('common.save')"
          :loading="saving"
          :disabled="saving || store.isReadOnly || !draft?.name.trim()"
        /></div
    ></template>
  </ModalPanel>
  <ConfirmDialog
    :open="Boolean(removeTarget)"
    :title="t('tags.delete')"
    :message="t('tags.deleteMessage', { name: removeTarget?.name })"
    :busy="removing"
    :error="removeError"
    @close="removeTarget = null"
    @confirm="remove"
  />
</template>
<script setup lang="ts">
import ResponsiveActionButton from "../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../composables/useWorkspacePageActions";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import {
  Alert,
  Badge,
  Button,
  Checkbox,
  LoadingText,
  TextInput,
} from "frappe-ui";
import ResponsiveListView from "../components/ResponsiveListView.vue";
import PageHeader from "../components/PageHeader.vue";
import ModalPanel from "../components/ModalPanel.vue";
import ConfirmDialog from "../components/ConfirmDialog.vue";
import ColorField from "../components/ColorField.vue";
import DocumentTagChip from "../components/DocumentTagChip.vue";
import { useTagManager } from "../composables/useTagManager";
const { t } = useI18n();
const {
  tags,
  loading,
  error,
  load,
  draft,
  removeTarget,
  saving,
  removing,
  saveError,
  removeError,
  edit,
  close,
  save,
  askRemove,
  remove,
  store,
} = useTagManager();
const columns = computed(() => [
  { key: "name", label: t("tags.name"), width: "minmax(180px,2fr)" },
  {
    key: "enabled",
    label: t("pages.orders.status"),
    width: "minmax(80px,1fr)",
  },
  { key: "actions", label: "", width: "140px", align: "end" },
]);
useWorkspacePageActions("tags", { "new-tag": () => edit() }, () => !loading.value);
</script>
