<template>
  <ModalPanel :open="open" :title="t('productCodes.create')" :close-on-backdrop="!saving" mobile-fullscreen @close="!saving && $emit('close')">
    <form id="category-product-series-form" class="space-y-4" @submit.prevent="submit">
      <TextInput v-model="draft.name" :label="t('documentSeries.name')" size="lg" variant="outline" required maxlength="120" :disabled="saving" />
      <TextInput v-model="draft.template" :label="t('documentSeries.template')" size="lg" variant="outline" required maxlength="80" placeholder="D" :disabled="saving" />
      <p class="text-sm text-ink-gray-6">{{ t('documentSeries.productTemplateHelp') }}</p>
      <div class="grid gap-4 sm:grid-cols-2">
        <TextInput v-model="draft.digits" :label="t('documentSeries.digits')" type="number" min="1" max="12" step="1" required size="lg" variant="outline" :disabled="saving" />
        <Select v-model="draft.reset" :label="t('documentSeries.reset')" :options="seriesResets.map(value => ({ value, label: t('documentSeries.resets.' + value) }))" size="lg" variant="outline" required :disabled="saving" />
      </div>
      <p v-if="draft.template.trim() && !validTemplate" role="alert" class="text-sm text-ink-red-4">{{ t('productCodes.invalidTemplate') }}</p>
      <div class="rounded-lg bg-surface-gray-2 p-4">
        <span class="text-sm text-ink-gray-6">{{ t('documentSeries.preview') }}</span>
        <output class="mt-1 block break-all font-mono text-lg" aria-live="polite">{{ preview }}</output>
      </div>
      <p class="text-sm text-ink-gray-6">{{ t('productCodes.createHelp') }}</p>
      <Alert v-if="error" theme="red" :title="error" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button size="lg" :disabled="saving" @click="$emit('close')">{{ t('common.cancel') }}</Button>
        <Button size="lg" variant="solid" type="submit" form="category-product-series-form" :loading="saving" :disabled="!valid || saving || store.isReadOnly">{{ t('productCodes.createAndSelect') }}</Button>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { toRef } from "vue";
import { useI18n } from "vue-i18n";
import { Alert, Button, Select, TextInput } from "frappe-ui";
import { seriesResets } from "../../../../../../shared/managedDocumentSeries";
import ModalPanel from "../../../components/ModalPanel.vue";
import { useAdminStore } from "../../../stores/admin";
import { useCreateProductCodeSeries } from "../composables/useCreateProductCodeSeries";
const props = defineProps<{ open: boolean; categoryName: string }>();
const emit = defineEmits<{ close: []; created: [id: string] }>();
const { t } = useI18n(), store = useAdminStore();
const { draft, saving, error, valid, validTemplate, preview, save } = useCreateProductCodeSeries(toRef(props, "open"), toRef(props, "categoryName"));
async function submit() {
  const result = await save();
  if (result) emit("created", result.id);
}
</script>
