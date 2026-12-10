<template>
  <div class="space-y-2">
    <span v-if="showLabel" class="label">{{ t("tags.title") }}</span>
    <div class="flex flex-wrap items-center gap-2">
      <template v-if="!filterMode"
        ><DocumentTagChip
          v-for="tag in selected"
          :key="tag.id"
          :tag="tag"
          removable
          :disabled="disabled"
          @remove="toggle(tag, false)"
      /></template>
      <Popover align="start">
        <template #trigger>
          <Button
            :variant="filterMode && model.length ? 'solid' : 'outline'"
            :icon-left="filterMode ? 'lucide-tags' : 'lucide-plus'"
            type="button"
            :disabled="disabled || loading || Boolean(error)"
            :label="
              filterMode
                ? t('tags.title') + (model.length ? ' · ' + model.length : '')
                : t('tags.choose')
            "
            :aria-label="filterMode ? t('tags.filterLabel') : t('tags.choose')"
          />
        </template>
        <template #default>
          <div class="w-80 max-w-[calc(100vw-3rem)] space-y-3 p-3">
            <p v-if="filterMode" class="m-0 text-sm text-ink-gray-5">
              {{ t("tags.matchAny") }}
            </p>
            <div
              v-if="filterMode && selected.length"
              class="flex flex-wrap items-center gap-2"
            >
              <DocumentTagChip
                v-for="tag in selected"
                :key="tag.id"
                :tag="tag"
                removable
                :disabled="disabled"
                @remove="toggle(tag, false)"
              />
              <Button
                variant="ghost"
                type="button"
                :label="t('tags.clearFilter')"
                @click="model = []"
              />
            </div>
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
                      ((!filterMode && !tag.enabled) ||
                        model.length >= maxDocumentTags))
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
import { toRef } from "vue";
import { useProductTags } from "../composables/useProductTags";
import DocumentTagChip from "../../../components/DocumentTagChip.vue";
const props = withDefaults(
  defineProps<{
    disabled?: boolean;
    filterMode?: boolean;
    showLabel?: boolean;
  }>(),
  { filterMode: false, showLabel: true },
);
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
} = useProductTags(model, toRef(props, "filterMode"));
</script>
