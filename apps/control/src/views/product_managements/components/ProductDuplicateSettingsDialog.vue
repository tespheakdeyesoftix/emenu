<template>
  <ModalPanel
    :open="settings.open.value"
    :title="t('productDuplicate.settings')"
    size="large"
    fit-viewport
    @close="settings.open.value = false"
  >
    <p class="mb-4 text-sm text-ink-gray-6">{{ t("productDuplicate.help") }}</p>
    <div class="mb-4 flex flex-wrap gap-2">
      <Button variant="subtle" @click="settings.setAll(true)">{{
        t("productDuplicate.copyAll")
      }}</Button
      ><Button variant="ghost" @click="settings.setAll(false)">{{
        t("productDuplicate.clearAll")
      }}</Button>
    </div>
    <div class="space-y-5">
      <section
        v-for="group in settings.groups.value"
        :key="group.id"
        class="rounded-xl border border-outline-gray-2 p-4"
      >
        <h3 class="mb-3 text-sm font-semibold">
          {{ t("pages.catalog.productTabs." + group.id) }}
        </h3>
        <div class="grid gap-3 sm:grid-cols-2">
          <div
            v-for="field in group.fields"
            :key="field.key"
            class="flex min-w-0 items-center justify-between gap-3"
          >
            <span class="text-sm">{{ t(field.label) }}</span
            ><Select
              :model-value="
                settings.draftFields.value.includes(field.key)
                  ? 'copy'
                  : 'clear'
              "
              :options="choices"
              :aria-label="t(field.label)"
              class="w-28 shrink-0"
              variant="outline"
              @update:model-value="
                settings.toggle(field.key, $event === 'copy')
              "
            />
          </div>
        </div>
      </section>
    </div>
    <Alert
      v-if="settings.storageError.value"
      class="mt-4"
      theme="red"
      :description="t('productDuplicate.storageError')"
    />
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button @click="settings.open.value = false">{{
          t("common.cancel")
        }}</Button
        ><Button variant="solid" @click="settings.save">{{
          t("common.save")
        }}</Button>
      </div></template
    >
  </ModalPanel>
</template>
<script setup lang="ts">
import { computed } from "vue";
import { Alert, Button, Select } from "frappe-ui";
import { useI18n } from "vue-i18n";
import ModalPanel from "../../../components/ModalPanel.vue";
import type { useProductDuplicateSettings } from "../composables/useProductDuplicateSettings";
defineProps<{ settings: ReturnType<typeof useProductDuplicateSettings> }>();
const { t } = useI18n();
const choices = computed(() => [
  { value: "copy", label: t("productDuplicate.copy") },
  { value: "clear", label: t("productDuplicate.clear") },
]);
</script>
