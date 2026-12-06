<template>
  <PageHeader :title="t('nav.printers')">
    <PageCreateActions
      :actions="[{ label: t('printers.add'), disabled: store.isReadOnly, onClick: () => edit() }]"
    />
  </PageHeader>

  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText v-if="loading" :text="t('common.loading')" role="status" class="p-6" />
    <Alert v-else-if="error" theme="red" :title="error" class="m-4"
      :primary-action="{ label: t('common.tryAgain'), onClick: () => load(page) }" />
    <div v-else-if="!printers.length" class="flex flex-col items-center gap-3 px-6 py-12 text-center">
      <PrinterIcon :size="32" class="text-ink-gray-4" aria-hidden="true" />
      <p class="text-base-semibold text-ink-gray-8">{{ t("printers.empty") }}</p>
      <ResponsiveActionButton v-if="!store.isReadOnly" variant="subtle" icon="lucide-plus" :label="t('printers.add')" @click="edit()" />
    </div>
    <div v-else class="overflow-x-auto">
      <ResponsiveListView :columns="columns" :rows="printers" row-key="id"
        :options="{ selectable: false, rowHeight: 64, getRowRoute: () => null }" class="!w-full !min-w-[820px] p-2">
        <template #cell="{ column, row }">
          <div v-if="column.key === 'printer_name'" class="flex min-w-0 items-center gap-3">
            <PrinterIcon :size="18" class="shrink-0 text-ink-gray-5" aria-hidden="true" />
            <span class="min-w-0 truncate font-medium" :title="row.printer_name">{{ row.printer_name }}</span>
          </div>
          <span v-else-if="column.key === 'printer_type'">{{ typeLabel(row.printer_type) }}</span>
          <span v-else-if="column.key === 'group_item_by'">{{ groupLabel(row.group_item_by) }}</span>
          <div v-else class="flex w-full items-center justify-end gap-2 p-1">
            <Button v-if="canAssignProducts(row.printer_type)" variant="ghost" icon-left="lucide-list-plus" :disabled="store.isReadOnly"
              :aria-label="t('printers.assignment.title', { name: row.printer_name })" @click.stop="openAssignment(row)">
              {{ t("printers.assignment.assign") }}
            </Button>
            <Dropdown :options="actions(row)" align="end">
              <template #trigger>
                <Button variant="ghost" size="md" icon="lucide-ellipsis" :disabled="store.isReadOnly"
                  :aria-label="t('common.actionsFor', { name: row.printer_name })" @click.stop />
              </template>
            </Dropdown>
          </div>
        </template>
      </ResponsiveListView>
    </div>
    <div v-if="!error && (page > 1 || hasMore)" class="flex items-center justify-between gap-3 border-t border-outline-gray-1 p-4">
      <Button :disabled="loading || page === 1" @click="load(page - 1)">{{ t("pages.orders.previous") }}</Button>
      <span class="text-sm text-ink-gray-6">{{ t("pages.orders.page", { page }) }}</span>
      <Button :disabled="loading || !hasMore" @click="load(page + 1)">{{ t("pages.orders.next") }}</Button>
    </div>
  </section>

  <ModalPanel :open="Boolean(draft)" :title="t(draft?.id ? 'printers.edit' : 'printers.add')"
    :close-on-backdrop="!saving" @close="close">
    <form v-if="draft" id="printer-form" class="grid gap-5" @submit.prevent="save">
      <label>
        <span class="label">{{ t("printers.name") }}</span>
        <TextInput v-model="draft.printer_name" size="lg" variant="outline" required maxlength="120"
          :disabled="saving" :placeholder="t('printers.namePlaceholder')" />
      </label>
      <Select v-model="draft.printer_type" size="lg" variant="outline" required
        :label="t('printers.type')" :disabled="saving"
        :options="printerTypes.map(value => ({ label: typeLabel(value), value }))" />
      <Select v-model="draft.group_item_by" size="lg" variant="outline" required
        :label="t('printers.groupBy')" :disabled="saving || draft.printer_type === 'Label Printer'"
        :placeholder="t('printers.chooseGrouping')"
        :options="printerGroupingForType(draft.printer_type).map(value => ({ label: groupLabel(value), value }))" />
      <p v-if="draft.printer_type === 'KOT Printer'" class="-mt-3 text-sm text-ink-gray-6">{{ t("printers.kotGroupingRequired") }}</p>
      <p v-if="draft.printer_type === 'Label Printer'" class="-mt-3 text-sm text-ink-gray-6">{{ t("printers.labelGroupingRequired") }}</p>
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button size="lg" :disabled="saving" @click="close">{{ t("common.cancel") }}</Button>
        <Button variant="solid" size="lg" type="submit" form="printer-form" :loading="saving"
          :disabled="saving || store.isReadOnly || !validDraft">
          {{ t("common.save") }}
        </Button>
      </div>
    </template>
  </ModalPanel>

  <PrinterProductAssignmentDialog v-if="assignmentTarget" :printer="assignmentTarget"
    @close="assignmentTarget = null" @assigned="assignmentTarget = null; load(page)" />

  <ConfirmDialog :open="Boolean(removeTarget)" :title="t('printers.delete')"
    :message="t('printers.deleteMessage', { name: removeTarget?.printer_name })" :busy="removing" :error="removeError"
    @close="removeTarget = null" @confirm="remove" />
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../composables/useWorkspacePageActions";
import { Alert, Button, Dropdown, LoadingText, Select, TextInput, toast } from "frappe-ui";
import ResponsiveListView from "../components/ResponsiveListView.vue";
import { Printer as PrinterIcon } from "lucide-vue-next";
import { computed, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { canAssignProducts, printerGroupingForType, printerTypes, type Printer, type PrinterGrouping, type PrinterType } from "../../../../shared/printers";
import ConfirmDialog from "../components/ConfirmDialog.vue";
import ModalPanel from "../components/ModalPanel.vue";
import PrinterProductAssignmentDialog from "../components/PrinterProductAssignmentDialog.vue";
import PageHeader from "../components/PageHeader.vue";
import PageCreateActions from "../components/PageCreateActions.vue";
import { ControlRequestError, useAdminStore } from "../stores/admin";

const { t, locale } = useI18n();
const store = useAdminStore();
const endpoint = "/api/admin/pos/printers";
const printers = ref<Printer[]>([]);
const loading = ref(true);
const error = ref("");
const page = ref(1);
const hasMore = ref(false);
type PrinterDraft = Pick<Printer, "id" | "printer_name" | "printer_type"> & { group_item_by: PrinterGrouping | "" };
const draft = ref<PrinterDraft | null>(null);
const validDraft = computed(() => Boolean(draft.value?.printer_name.trim() &&
  printerGroupingForType(draft.value.printer_type).includes(draft.value.group_item_by as PrinterGrouping)));
watch(() => draft.value?.printer_type, (type) => {
  if (type === "Label Printer" && draft.value) draft.value.group_item_by = "Quantity";
  if (type === "KOT Printer" && draft.value?.group_item_by === "None") draft.value.group_item_by = "";
});
const saving = ref(false);
const saveError = ref("");
const removeTarget = ref<Printer | null>(null);
const assignmentTarget = ref<Printer | null>(null);
function openAssignment(printer: Printer) {
  if (!store.isReadOnly && canAssignProducts(printer.printer_type)) assignmentTarget.value = printer;
}
const removing = ref(false);
const removeError = ref("");
const columns = computed(() => [
  { key: "printer_name", label: t("printers.name"), width: "minmax(220px,2fr)" },
  { key: "printer_type", label: t("printers.type"), width: "minmax(170px,1fr)" },
  { key: "group_item_by", label: t("printers.groupBy"), width: "minmax(150px,1fr)" },
  { key: "actions", label: "", width: "210px", align: "end" },
]);
function typeLabel(type: PrinterType) {
  return t(type === "Label Printer" ? "printers.types.label" : type === "KOT Printer" ? "printers.types.kot" : "printers.types.receipt");
}
function groupLabel(group: PrinterGrouping) {
  return t("printers.groups." + group.toLowerCase().replaceAll(" ", "_"));
}
function message(cause: unknown) {
  return cause instanceof ControlRequestError && cause.serverMessage && locale.value === "en"
    ? cause.serverMessage : cause instanceof Error ? cause.message : t("printers.failed");
}
async function load(nextPage = 1) {
  loading.value = true;
  error.value = "";
  try {
    const result = await store.request(`${endpoint}?page=${nextPage}`);
    printers.value = result.printers;
    page.value = result.page;
    hasMore.value = result.has_more;
  } catch (cause) { error.value = message(cause); }
  finally { loading.value = false; }
}
function edit(printer?: Printer) {
  if (store.isReadOnly) return;
  draft.value = printer ? { id: printer.id, printer_name: printer.printer_name, printer_type: printer.printer_type, group_item_by: printer.group_item_by }
    : { id: "", printer_name: "", printer_type: "Receipt Printer", group_item_by: "Order" };
  saveError.value = "";
}
function actions(printer: Printer) {
  return [
    { label: t("common.edit"), icon: "lucide-pencil", onClick: () => edit(printer) },
    { label: t("common.delete"), icon: "lucide-trash-2", theme: "red" as const, onClick: () => {
      if (store.isReadOnly) return;
      removeError.value = "";
      removeTarget.value = printer;
    } },
  ];
}
function close() { if (!saving.value) draft.value = null; }
async function save() {
  if (!draft.value || saving.value || store.isReadOnly || !validDraft.value) return;
  saving.value = true;
  saveError.value = "";
  try {
    const { id, printer_name, printer_type, group_item_by } = draft.value;
    await store.request(id ? endpoint + "/" + encodeURIComponent(id) : endpoint,
      { method: id ? "PATCH" : "POST", body: JSON.stringify({ printer_name: printer_name.trim(), printer_type, group_item_by }) });
    draft.value = null;
    toast.success(t("printers.saved"));
    await load(id ? page.value : 1);
  } catch (cause) { saveError.value = message(cause); }
  finally { saving.value = false; }
}
async function remove() {
  if (!removeTarget.value || removing.value || store.isReadOnly) return;
  removing.value = true;
  removeError.value = "";
  try {
    await store.request(endpoint + "/" + encodeURIComponent(removeTarget.value.id), { method: "DELETE" });
    removeTarget.value = null;
    toast.success(t("printers.deleted"));
    await load(printers.value.length === 1 && page.value > 1 ? page.value - 1 : page.value);
  } catch (cause) { removeError.value = message(cause); }
  finally { removing.value = false; }
}
onMounted(() => load());
useWorkspacePageActions("printers", { "new-printer": () => edit() }, () => !loading.value);
</script>
