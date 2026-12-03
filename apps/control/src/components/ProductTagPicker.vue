<template>
  <div class="space-y-2">
    <span class="label">{{ t("tags.title") }}</span>
    <div class="flex flex-wrap items-center gap-2">
      <DocumentTagChip
        v-for="tag in selected"
        :key="tag.id"
        :tag="tag"
        removable
        :disabled="disabled"
        @remove="toggle(tag, false)"
      />
      <Popover align="start">
        <template #trigger>
          <Button
            variant="outline"
            icon-left="lucide-plus"
            type="button"
            :disabled="disabled || loading || Boolean(error)"
            :label="t('tags.choose')"
          />
        </template>
        <template #default>
          <div class="w-80 max-w-[calc(100vw-3rem)] space-y-3 p-3">
            <TextInput
              v-model="search"
              type="search"
              :aria-label="t('tags.search')"
              :placeholder="t('tags.search')"
              variant="outline"
            />
            <div class="grid max-h-64 gap-3 overflow-y-auto p-1">
              <div
                v-for="tag in matches"
                :key="tag.id"
                class="flex min-w-0 items-center gap-3"
              >
                <Checkbox
                  :model-value="model.includes(tag.id)"
                  :aria-label="t('tags.selectFor', { name: tag.name })"
                  :disabled="
                    disabled ||
                    (!model.includes(tag.id) &&
                      (!tag.enabled || model.length >= maxDocumentTags))
                  "
                  @update:model-value="toggle(tag, $event === true)"
                />
                <DocumentTagChip :tag="tag" />
                <span v-if="!tag.enabled" class="text-xs text-ink-gray-5">{{
                  t("tags.inactive")
                }}</span>
              </div>
              <p v-if="!matches.length" class="m-0 text-sm text-ink-gray-5">
                {{ t("tags.noMatches") }}
              </p>
            </div>
          </div>
        </template>
      </Popover>
    </div>
    <LoadingText v-if="loading" :text="t('common.loading')" />
    <Alert
      v-else-if="error"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <p v-else-if="!tags.length" class="m-0 text-sm text-ink-gray-5">
      {{ t("tags.emptyProduct") }}
    </p>
  </div>
</template>
<script setup lang="ts">
import {
  Alert,
  Button,
  Checkbox,
  LoadingText,
  Popover,
  TextInput,
} from "frappe-ui";
import { useI18n } from "vue-i18n";
import { useProductTags } from "../composables/useProductTags";
import DocumentTagChip from "./DocumentTagChip.vue";
defineProps<{ disabled?: boolean }>();
const model = defineModel<string[]>({ required: true });
const { t } = useI18n();
const {
  tags,
  loading,
  error,
  load,
  search,
  selected,
  matches,
  toggle,
  maxDocumentTags,
} = useProductTags(model);
</script>
