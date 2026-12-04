<template>
  <PageHeader :title="t('nav.documentSeries')">
    <ResponsiveActionButton
      icon="lucide-plus"
      :label="t('documentSeries.add')"
      variant="solid"
      size="lg"
      :disabled="store.isReadOnly"
      @click="edit()"
    />
  </PageHeader>
  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText v-if="loading" class="p-6" :text="t('common.loading')" />
    <Alert
      v-else-if="error"
      class="m-4"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <div v-else-if="!rows.length" class="p-10 text-center">
      <p>{{ t("documentSeries.empty") }}</p>
      <Button :disabled="store.isReadOnly" @click="edit()">{{
        t("documentSeries.add")
      }}</Button>
    </div>
    <div v-else class="overflow-x-auto">
      <ResponsiveListView
        :rows="rows"
        :columns="columns"
        row-key="id"
        class="min-w-[1000px] p-2"
        :options="{ selectable: false, rowHeight: 86, getRowRoute: () => null }"
      >
        <template #cell="{ column, row }">
          <div v-if="column.key === 'name'" class="min-w-0">
            <span class="block truncate font-semibold" :title="row.name">{{
              row.name
            }}</span>
            <span class="mt-1 block text-sm text-ink-gray-5">{{
              t("documentSeries.tables." + row.table_name)
            }}</span>
          </div>
          <div v-else-if="column.key === 'template'" class="min-w-0">
            <code class="block truncate" :title="row.template">{{
              row.template
            }}</code>
            <span class="mt-1 block text-sm text-ink-gray-5">{{
              t("documentSeries.digitsValue", { count: row.digits })
            }}</span>
          </div>
          <span v-else-if="column.key === 'reset'">{{
            t("documentSeries.resets." + row.reset)
          }}</span>
          <div v-else-if="column.key === 'current'">
            <span class="block font-mono">{{ row.current }}</span>
            <span
              v-if="row.current_period"
              class="mt-1 block text-sm text-ink-gray-5"
              >{{ row.current_period }}</span
            >
          </div>
          <code
            v-else-if="column.key === 'next_number'"
            class="block truncate"
            :title="row.next_number"
            >{{ row.next_number || "—" }}</code
          >
          <Dropdown v-else :options="actions(row)" align="end">
            <template #trigger
              ><Button
                variant="ghost"
                icon="lucide-ellipsis"
                :disabled="store.isReadOnly"
                :aria-label="t('common.actionsFor', { name: row.name })"
            /></template>
          </Dropdown>
        </template>
      </ResponsiveListView>
    </div>
    <p
      v-if="!loading && !error"
      class="m-0 border-t border-outline-gray-1 px-5 py-4 text-sm text-ink-gray-6"
    >
      {{ t("documentSeries.counterHelp") }}
    </p>
  </section>

  <ModalPanel
    :open="Boolean(draft)"
    :title="t(draft?.id ? 'documentSeries.edit' : 'documentSeries.add')"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form
      v-if="draft"
      id="document-series-form"
      class="space-y-5"
      @submit.prevent="save"
    >
      <label class="block"
        ><span class="label">{{ t("documentSeries.name") }}</span>
        <TextInput
          v-model="draft.name"
          size="lg"
          variant="outline"
          required
          maxlength="120"
          :disabled="saving"
        />
      </label>
      <Select
        v-model="draft.table_name"
        size="lg"
        variant="outline"
        :label="t('documentSeries.table')"
        required
        :options="
          seriesTables.map((value) => ({
            value,
            label: t('documentSeries.tables.' + value),
          }))
        "
        :disabled="
          saving || Boolean(draft.assigned_profiles) || Boolean(draft.assigned_categories) || draft.current > 0
        "
      />
      <label class="block"
        ><span class="label">{{ t("documentSeries.template") }}</span>
        <TextInput
          v-model="draft.template"
          size="lg"
          variant="outline"
          required
          maxlength="80"
          spellcheck="false"
          :disabled="saving"
        />
        <p
          class="mb-0 mt-2 text-sm text-ink-gray-5"
          v-text="t('documentSeries.tokens')"
        />
      </label>
      <div class="grid gap-4 sm:grid-cols-2">
        <Select
          v-model="draft.reset"
          size="lg"
          variant="outline"
          :label="t('documentSeries.reset')"
          required
          :disabled="saving"
          :options="
            seriesResets.map((value) => ({
              value,
              label: t('documentSeries.resets.' + value),
            }))
          "
        />
        <label
          ><span class="label">{{ t("documentSeries.digits") }}</span>
          <TextInput
            v-model="draft.digits"
            type="number"
            min="1"
            max="12"
            step="1"
            size="lg"
            variant="outline"
            required
            :disabled="saving"
          />
        </label>
      </div>
      <p
        v-if="draft.template.trim() && !validSeriesTemplate(draft.template)"
        role="alert"
        class="text-sm text-red-600"
      >
        {{ t("documentSeries.invalidTemplate") }}
      </p>
      <p class="text-sm text-ink-gray-6">{{ t(draft.table_name === "products" ? "documentSeries.productTemplateHelp" : "documentSeries.resetHelp") }}</p>
      <div class="rounded-lg bg-surface-gray-2 p-4">
        <span class="text-sm text-ink-gray-6">{{
          t("documentSeries.preview")
        }}</span>
        <output class="mt-1 block break-all font-mono text-lg">{{
          draftPreview
        }}</output>
      </div>
      <Alert v-if="saveError" theme="red" :title="saveError" />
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
          form="document-series-form"
          :loading="saving"
          :disabled="saving || !validDraft || store.isReadOnly"
          >{{ t("common.save") }}</Button
        >
      </div></template
    >
  </ModalPanel>

  <ModalPanel
    :open="Boolean(resetTarget)"
    :title="t('documentSeries.resetCurrent')"
    :close-on-backdrop="!saving"
    @close="closeReset"
  >
    <form
      v-if="resetTarget"
      id="reset-series-form"
      class="space-y-4"
      @submit.prevent="resetCounter"
    >
      <p class="mb-0 font-semibold">{{ resetTarget.name }}</p>
      <p class="text-sm text-ink-gray-6">
        {{
          t(resetTarget.table_name === "products" ? "documentSeries.productResetHelp" : "documentSeries.resetSafety", {
            highest:
              resetTarget.previous_highest ?? resetTarget.minimum_current ?? 0,
          })
        }}
      </p>
      <label class="block"
        ><span class="label">{{ t("documentSeries.current") }}</span>
        <TextInput
          v-model="resetValue"
          type="number"
          min="0"
          max="999999999999"
          step="1"
          required
          size="lg"
          variant="outline"
          :disabled="saving"
        />
      </label>
      <Alert
        v-if="resetWillRepeat"
        theme="amber"
        :title="t('documentSeries.duplicateWarningTitle')"
        :description="t('documentSeries.duplicateWarning')"
      />
      <div class="rounded-lg bg-surface-gray-2 p-4">
        <span class="text-sm text-ink-gray-6">{{
          t("documentSeries.next")
        }}</span>
        <output class="mt-1 block break-all font-mono text-lg">{{
          resetPreview
        }}</output>
      </div>
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button size="lg" :disabled="saving" @click="closeReset">{{
          t("common.cancel")
        }}</Button>
        <Button
          variant="solid"
          size="lg"
          type="submit"
          form="reset-series-form"
          :loading="saving"
          :disabled="saving || !validReset || store.isReadOnly"
          >{{ t("documentSeries.setCurrent") }}</Button
        >
      </div></template
    >
  </ModalPanel>
  <ConfirmDialog
    :open="Boolean(deleteTarget)"
    :title="t('documentSeries.delete')"
    :message="t('documentSeries.deleteHelp', { name: deleteTarget?.name })"
    :busy="saving"
    :error="saveError"
    @close="deleteTarget = null"
    @confirm="remove"
  />
</template>
<script setup lang="ts">
import ResponsiveActionButton from "../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../composables/useWorkspacePageActions";
import { computed, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import {
  Alert,
  Button,
  Dropdown,
  LoadingText,
  Select,
  TextInput,
  toast,
} from "frappe-ui";
import ResponsiveListView from "../components/ResponsiveListView.vue";
import {
  managedSeriesPreview,
  seriesTables,
  seriesResets,
  validSeriesTemplate,
  type ManagedDocumentSeries,
} from "../../../../shared/managedDocumentSeries";
import PageHeader from "../components/PageHeader.vue";
import ModalPanel from "../components/ModalPanel.vue";
import ConfirmDialog from "../components/ConfirmDialog.vue";
import { ControlRequestError, useAdminStore } from "../stores/admin";
const { t } = useI18n(),
  store = useAdminStore();
const endpoint = "/api/admin/pos/document-series";
const rows = ref<ManagedDocumentSeries[]>([]),
  date = ref(new Date().toISOString().slice(0, 10));
const loading = ref(true),
  error = ref(""),
  saving = ref(false),
  saveError = ref("");
type Draft = Omit<ManagedDocumentSeries, "digits"> & {
  digits: number | string;
};
const draft = ref<Draft | null>(null),
  resetTarget = ref<ManagedDocumentSeries | null>(null),
  deleteTarget = ref<ManagedDocumentSeries | null>(null),
  resetValue = ref<number | string>(0);
const columns = computed(() => [
  {
    key: "name",
    label: t("documentSeries.name"),
    width: "minmax(210px,1.3fr)",
  },
  {
    key: "template",
    label: t("documentSeries.template"),
    width: "minmax(170px,1fr)",
  },
  { key: "reset", label: t("documentSeries.reset"), width: "110px" },
  { key: "current", label: t("documentSeries.current"), width: "110px" },
  {
    key: "next_number",
    label: t("documentSeries.next"),
    width: "minmax(200px,1.2fr)",
  },
  { key: "actions", label: "", width: "50px", align: "end" },
]);
const validDraft = computed(() =>
  Boolean(
    draft.value?.name.trim() &&
    validSeriesTemplate(draft.value.template) &&
    Number.isInteger(Number(draft.value.digits)) &&
    Number(draft.value.digits) >= 1 &&
    Number(draft.value.digits) <= 12,
  ),
);
const draftPreview = computed(() =>
  draft.value &&
  validSeriesTemplate(draft.value.template) &&
  Number(draft.value.digits) >= 1 &&
  Number(draft.value.digits) <= 12
    ? managedSeriesPreview(
        { ...draft.value, digits: Number(draft.value.digits) },
        date.value,
        draft.value.current + 1,
      )
    : "—",
);
const validReset = computed(() =>
  Boolean(
    resetTarget.value &&
    String(resetValue.value).trim() !== "" &&
    Number.isSafeInteger(Number(resetValue.value)) &&
    Number(resetValue.value) >= 0 &&
    Number(resetValue.value) <= 999999999999,
  ),
);
const resetWillRepeat = computed(() =>
  Boolean(
    resetTarget.value && resetTarget.value.table_name !== "products" &&
    validReset.value &&
    Number(resetValue.value) <
      (resetTarget.value.previous_highest ??
        resetTarget.value.minimum_current ??
        0),
  ),
);
const productResetPreview = ref("—");
let resetPreviewRequest = 0;
watch([resetTarget, resetValue], async () => {
  const request = ++resetPreviewRequest;
  productResetPreview.value = "—";
  if (resetTarget.value?.table_name !== "products" || !validReset.value) return;
  try {
    const result = await store.request(endpoint + "/" + encodeURIComponent(resetTarget.value.id) + "?preview_current=" + Number(resetValue.value));
    if (request === resetPreviewRequest) productResetPreview.value = result.next_number || "—";
  } catch { /* Saving still validates against the current counter. */ }
});
const resetPreview = computed(() =>
  resetTarget.value?.table_name === "products" ? productResetPreview.value : resetTarget.value && validReset.value
    ? managedSeriesPreview(
        resetTarget.value,
        date.value,
        Number(resetValue.value) + 1,
      )
    : "—",
);
function message(cause: unknown) {
  return cause instanceof ControlRequestError && cause.serverMessage
    ? cause.serverMessage
    : cause instanceof Error
      ? cause.message
      : String(cause);
}
async function load() {
  loading.value = true;
  error.value = "";
  try {
    const data = await store.request(endpoint);
    rows.value = data.document_series;
    date.value = data.local_date;
  } catch (cause) {
    error.value = message(cause);
  } finally {
    loading.value = false;
  }
}
function edit(row?: ManagedDocumentSeries) {
  if (store.isReadOnly) return;
  saveError.value = "";
  draft.value = row
    ? { ...row }
    : {
        id: "",
        business_id: store.business.id,
        name: "",
        table_name: "sales",
        template: "INV-{YYYYMM}-",
        reset: "monthly",
        digits: 6,
        current: 0,
        current_period: "",
        revision: 1,
        counter_epoch: 1,
      };
}
function close() {
  if (!saving.value) draft.value = null;
}
function closeReset() {
  if (!saving.value) resetTarget.value = null;
}
function actions(row: ManagedDocumentSeries) {
  return [
    {
      label: t("common.edit"),
      icon: "lucide-pencil",
      onClick: () => edit(row),
    },
    {
      label: t("documentSeries.resetCurrent"),
      icon: "lucide-rotate-ccw",
      onClick: () => {
        saveError.value = "";
        resetTarget.value = { ...row };
        resetValue.value = row.current;
      },
    },
    {
      label: t("common.delete"),
      icon: "lucide-trash-2",
      theme: "red" as const,
      onClick: () => {
        saveError.value = "";
        deleteTarget.value = row;
      },
    },
  ];
}
async function save() {
  if (!draft.value || !validDraft.value || saving.value || store.isReadOnly)
    return;
  saving.value = true;
  saveError.value = "";
  try {
    const { id, name, table_name, template, reset, digits, revision } =
      draft.value;
    await store.request(endpoint + (id ? "/" + encodeURIComponent(id) : ""), {
      method: id ? "PATCH" : "POST",
      body: JSON.stringify({
        name,
        table_name,
        template,
        reset,
        digits: Number(digits),
        ...(id ? { revision } : {}),
      }),
    });
    draft.value = null;
    toast.success(t("documentSeries.saved"));
    await load();
  } catch (cause) {
    saveError.value = message(cause);
  } finally {
    saving.value = false;
  }
}
async function resetCounter() {
  if (
    !resetTarget.value ||
    !validReset.value ||
    saving.value ||
    store.isReadOnly
  )
    return;
  saving.value = true;
  saveError.value = "";
  try {
    const row = resetTarget.value;
    await store.request(
      endpoint + "/" + encodeURIComponent(row.id) + "/reset",
      {
        method: "POST",
        body: JSON.stringify({
          revision: row.revision,
          expected_current: row.current,
          current: Number(resetValue.value),
        }),
      },
    );
    resetTarget.value = null;
    toast.success(t("documentSeries.counterSaved"));
    await load();
  } catch (cause) {
    saveError.value = message(cause);
  } finally {
    saving.value = false;
  }
}
async function remove() {
  if (!deleteTarget.value || saving.value || store.isReadOnly) return;
  saving.value = true;
  saveError.value = "";
  try {
    await store.request(
      endpoint + "/" + encodeURIComponent(deleteTarget.value.id),
      { method: "DELETE" },
    );
    deleteTarget.value = null;
    toast.success(t("documentSeries.deleted"));
    await load();
  } catch (cause) {
    saveError.value = message(cause);
  } finally {
    saving.value = false;
  }
}
onMounted(load);
useWorkspacePageActions("documentSeries", { "new-document-series": () => edit() }, () => !loading.value);
</script>
