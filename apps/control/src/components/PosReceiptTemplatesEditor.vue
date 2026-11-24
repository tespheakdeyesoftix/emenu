<template>
  <section class="space-y-3">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h3 class="text-base font-semibold">{{ t("receiptDesign.title") }}</h3>
      <div class="flex flex-wrap items-center gap-2">
        <Button type="button" @click="showFields = true">{{
          t("receiptDesign.fields")
        }}</Button>
        <Dropdown
          v-if="editable && profileId && loaded"
          :options="presetOptions"
          align="end"
        >
          <template #trigger
            ><Button
              type="button"
              :disabled="templates.length >= 24"
              icon-right="lucide-chevron-down"
            >
              {{ t("selling.receipts.addTemplate") }}
            </Button></template
          >
        </Dropdown>
      </div>
    </div>
    <p v-if="!loaded && !loadError" role="status">{{ t("common.loading") }}</p>
    <div v-if="loadError" role="alert" class="text-sm text-red-700">
      {{ loadError }}
      <Button type="button" @click="load">{{ t("common.tryAgain") }}</Button>
    </div>
    <article
      v-for="template in templates"
      :key="template.id"
      class="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-outline-gray-2 px-4 py-3"
    >
      <div class="min-w-0">
        <h4 class="break-words font-semibold">{{ template.name }}</h4>
        <p class="text-sm text-ink-gray-6">
          {{ typeLabel(template.type) }} ·
          {{ t(template.enabled ? "selling.active" : "selling.inactive") }}
          <span v-if="template.is_default">
            · {{ t("receiptDesign.default") }}</span
          >
        </p>
      </div>
      <div class="flex gap-2">
        <Button
          type="button"
          variant="outline"
          @click="open(template, false)"
          >{{ t("selling.receipts.preview") }}</Button
        >
        <Button v-if="editable" type="button" @click="open(template, true)">{{
          t("receiptDesign.editYaml")
        }}</Button>
        <Button
          v-if="editable"
          type="button"
          :disabled="templates.length >= 24"
          @click="create(template.type, template)"
          >{{ t("receiptDesign.clone") }}</Button
        >
      </div>
    </article>
  </section>

  <ModalPanel
    v-if="draft"
    :open="true"
    :title="editing ? t('receiptDesign.edit') : draft.name"
    size="large"
    :fullscreen="fullscreen"
    :close-on-backdrop="false"
    @close="close"
  >
    <div class="space-y-3">
      <div class="flex flex-wrap items-end justify-between gap-3">
        <label v-if="editing" class="min-w-0 grow">
          <span class="label">{{ t("selling.receipts.templateName") }}</span>
          <TextInput v-model="draft.name" :maxlength="100" />
        </label>
        <label v-for="field in copyFields" :key="field.key">
          <span class="label">{{ t(field.label) }}</span>
          <select
            v-model.number="draft[field.key]"
            class="rounded-md border border-outline-gray-2 px-2 py-1"
          >
            <option
              v-for="n in posReceiptLimits.copies.max"
              :key="n"
              :value="n"
            >
              {{ n }}
            </option>
          </select>
        </label>
        <label v-if="editing" class="flex items-center gap-2 py-1 text-sm">
          <Checkbox
            :model-value="draft.enabled"
            @update:model-value="setActive(Boolean($event))"
          />{{ t("selling.active") }}
        </label>
        <label v-if="editing" class="flex items-center gap-2 py-1 text-sm">
          <Checkbox v-model="draft.is_default" :disabled="!draft.enabled" />{{
            t("receiptDesign.default")
          }}
        </label>
        <Button type="button" @click="showFields = true">{{
          t("receiptDesign.fields")
        }}</Button>
        <Button type="button" @click="fullscreen = !fullscreen">
          {{
            t(fullscreen ? "receiptDesign.restore" : "receiptDesign.fullscreen")
          }}
        </Button>
      </div>
      <div
        class="grid items-start gap-4"
        :class="editing && 'md:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]'"
      >
        <div v-if="editing" class="min-w-0 space-y-2">
          <div
            class="flex flex-wrap items-center gap-3 rounded-md border border-outline-gray-2 p-3 text-sm"
          >
            <img
              v-if="draftLogoUrl"
              :src="draftLogoUrl"
              alt=""
              class="h-10 max-w-20 object-contain"
            />
            <div class="grow">
              <p class="font-semibold">{{ t("receiptDesign.printLogo") }}</p>
              <p class="text-xs text-ink-gray-6">
                {{ t("receiptDesign.printLogoHint") }}
              </p>
            </div>
            <ImageUploadButton
              type="button"
              :loading="uploading"
              :disabled="saving"
              :label="t('receiptDesign.uploadLogo')"
              @select="uploadLogo"
            />
            <Button
              v-if="draftLogoUrl"
              type="button"
              :disabled="uploading || saving"
              @click="removeLogo"
              >{{ t("receiptDesign.removeLogo") }}</Button
            >
          </div>
          <ReceiptFormatOptions v-model="draft.yaml" />
          <ReceiptTableHeaderOptions v-model="draft.yaml" />
          <ReceiptYamlEditor
            v-model="draft.yaml"
            :filename="draft.type + '.yaml'"
          />
          <details class="text-sm">
            <summary class="cursor-pointer font-medium">
              {{ t("receiptDesign.guide") }}
            </summary>
            <p class="my-2">{{ t("receiptDesign.help") }}</p>
            <a
              :href="guideUrl"
              target="_blank"
              rel="noopener"
              class="inline-block font-medium underline"
              >{{ t("receiptDesign.completeGuide") }}</a
            >
            <p class="my-2">{{ t("receiptDesign.headerHelp") }}</p>
            <pre
              class="overflow-x-auto rounded-md bg-surface-gray-2 p-2 text-xs"
            >
  - items:
      - { field: product.product_name, label: Item, width: 100 }
    header: { underline: true, background: "#000000", color: "#ffffff" }</pre>
          </details>
        </div>
        <div class="min-w-0 space-y-2">
          <h4 class="text-sm font-semibold">{{ t("receiptDesign.sample") }}</h4>
          <ReceiptDesignPreview
            v-if="parsed.layout"
            :layout="parsed.layout"
            :print-logo-url="draftLogoUrl"
          />
          <p
            v-else
            role="alert"
            class="whitespace-pre-wrap text-sm text-red-700"
          >
            {{ parsed.error }}
          </p>
        </div>
      </div>
      <p v-if="saveError" role="alert" class="text-sm text-red-700">
        {{ saveError }}
      </p>
    </div>
    <template #footer>
      <Button type="button" :disabled="saving" @click="close">{{
        t(editing ? "common.cancel" : "common.close")
      }}</Button>
      <Button
        v-if="editing"
        type="button"
        variant="solid"
        :disabled="saving || uploading || !parsed.layout || !draft.name.trim()"
        @click="save"
      >
        {{ t("common.save") }}
      </Button>
    </template>
  </ModalPanel>
  <ReceiptFieldReference v-if="showFields" @close="showFields = false" />
</template>

<script setup lang="ts">
import { computed, defineAsyncComponent, ref, watch } from "vue";
import { Button, Checkbox, Dropdown, TextInput, toast } from "frappe-ui";
import { useI18n } from "vue-i18n";
import {
  compileDesign,
  receiptCopies,
  designTypes,
  type Design,
  type DesignSet,
  type DesignType,
} from "../../receiptDesign";
import { starterDesigns, starterYaml } from "../../receiptStarters";
import { posReceiptLimits } from "../../../../shared/posReceipts";
import ImageUploadButton from "./ImageUploadButton.vue";
import { useAdminStore } from "../stores/admin";
import ModalPanel from "./ModalPanel.vue";
import ReceiptDesignPreview from "./ReceiptDesignPreview.vue";
import ReceiptFieldReference from "./ReceiptFieldReference.vue";
import ReceiptFormatOptions from "./ReceiptFormatOptions.vue";
import ReceiptTableHeaderOptions from "./ReceiptTableHeaderOptions.vue";
const ReceiptYamlEditor = defineAsyncComponent(
  () => import("./ReceiptYamlEditor.vue"),
);
const props = defineProps<{ profileId?: string }>();
const { t } = useI18n();
const guideUrl = import.meta.env.BASE_URL + "receipt-template-guide.html";
const store = useAdminStore();
const typeLabel = (type: DesignType) => t("receiptDesign." + type);
const path = computed(
  () =>
    "/api/admin/pos/profiles/" +
    encodeURIComponent(props.profileId ?? "") +
    "/receipt-designs",
);
const templates = ref<Design[]>([]);
const revision = ref(0);
const loaded = ref(false);
const editable = ref(false);
const loadError = ref("");
const saveError = ref("");
const saving = ref(false);
const editing = ref(false);
const fullscreen = ref(false);
const draft = ref<Design>();
const copyFields = computed(() => {
  if (!editing.value) return [];
  return draft.value?.type === "pos_receipt"
    ? ([
        {
          key: "request_bill_copies",
          label: "receiptDesign.requestBillCopies",
        },
        { key: "close_sale_copies", label: "receiptDesign.closeSaleCopies" },
      ] as const)
    : ([{ key: "print_copies", label: "selling.printCopies" }] as const);
});
const savedLogoUrl = ref<string | null>(null);
const draftLogoUrl = ref<string | null>(null);
const logoMediaId = ref<string | null>();
const uploading = ref(false);
const showFields = ref(false);
const presetOptions = computed(() =>
  designTypes.map((type) => ({
    label: typeLabel(type),
    onClick: () => create(type),
  })),
);
let generation = 0;
async function load() {
  const current = ++generation;
  loaded.value = false;
  editable.value = false;
  loadError.value = "";
  draft.value = undefined;
  templates.value = [];
  try {
    const result: DesignSet = props.profileId
      ? await store.request(path.value)
      : { revision: 0, templates: starterDesigns(), can_edit: false };
    if (current !== generation) return;
    templates.value = result.templates;
    savedLogoUrl.value = result.assets?.print_logo_url ?? null;
    revision.value = result.revision;
    editable.value = result.can_edit === true && !store.isReadOnly;
    loaded.value = true;
  } catch (cause) {
    if (current === generation)
      loadError.value =
        cause instanceof Error ? cause.message : t("selling.loadFailed");
  }
}
watch(() => props.profileId, load, { immediate: true });
function open(template: Design, edit: boolean) {
  editing.value = edit && editable.value;
  saveError.value = "";
  fullscreen.value = false;
  draft.value = { ...template, ...receiptCopies(template.type, template) };
  draftLogoUrl.value = savedLogoUrl.value;
  logoMediaId.value = undefined;
  uploading.value = false;
}
async function uploadLogo(event: Event) {
  const input = event.target as HTMLInputElement;
  const file = input.files?.[0];
  if (!file || !editing.value || uploading.value || saving.value) return;
  const current = draft.value;
  uploading.value = true;
  saveError.value = "";
  try {
    const image = await store.uploadMedia(file, "print");
    if (current === draft.value) {
      draftLogoUrl.value = image.url;
      logoMediaId.value = image.id;
    }
  } catch (cause) {
    if (current === draft.value)
      saveError.value =
        cause instanceof Error ? cause.message : t("selling.loadFailed");
  } finally {
    if (current === draft.value) uploading.value = false;
    input.value = "";
  }
}
function removeLogo() {
  draftLogoUrl.value = null;
  logoMediaId.value = null;
}
function close() {
  if (!saving.value) draft.value = undefined;
}
function setActive(active: boolean) {
  if (!draft.value) return;
  draft.value.enabled = active;
  if (!active) draft.value.is_default = false;
}
function create(type: DesignType, original?: Design) {
  if (!editable.value || templates.value.length >= 24) return;
  open(
    {
      id: crypto.randomUUID(),
      type,
      name: original
        ? t("receiptDesign.copyOf", { name: original.name }).slice(0, 100)
        : typeLabel(type),
      enabled: false,
      is_default: false,
      ...receiptCopies(type, original),
      yaml: original?.yaml ?? starterYaml(type),
    },
    true,
  );
}
const parsed = computed(() => {
  if (!draft.value) return {};
  try {
    return { layout: compileDesign(draft.value.yaml, draft.value.type) };
  } catch (cause) {
    return { error: cause instanceof Error ? cause.message : String(cause) };
  }
});
async function save() {
  if (
    !editable.value ||
    !props.profileId ||
    !draft.value ||
    !parsed.value.layout ||
    saving.value ||
    uploading.value
  )
    return;
  const changed = {
    ...draft.value,
    ...receiptCopies(draft.value.type, draft.value),
    name: draft.value.name.trim(),
  };
  const next = templates.value.map((template) => {
    if (template.id === changed.id) return changed;
    return changed.is_default && changed.type === template.type
      ? { ...template, is_default: false }
      : template;
  });
  if (!next.some((template) => template.id === changed.id)) next.push(changed);
  saving.value = true;
  saveError.value = "";
  try {
    const result = await store.request(path.value, {
      method: "PUT",
      body: JSON.stringify({
        revision: revision.value,
        templates: next,
        print_logo_media_id: logoMediaId.value,
      }),
    });
    templates.value = next;
    revision.value = result.revision;
    savedLogoUrl.value = draftLogoUrl.value;
    logoMediaId.value = undefined;
    toast.success(t("receiptDesign.saved"));
  } catch (cause) {
    saveError.value =
      cause instanceof Error ? cause.message : t("selling.loadFailed");
  } finally {
    saving.value = false;
  }
}
</script>
