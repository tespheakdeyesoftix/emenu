<template>
  <Badge
    :style="tagChipStyle(tag.color)"
    class="!h-auto min-h-6 max-w-full !gap-1.5 !rounded-full !px-2.5 !py-1"
    variant="solid"
  >
    <span class="truncate" :title="tag.name">{{ tag.name }}</span>
    <template v-if="removable" #suffix>
      <Button
        type="button"
        variant="ghost"
        size="xs"
        icon="lucide-x"
        class="!h-4 !w-4 !min-w-0 !bg-transparent !p-0 !text-inherit"
        :disabled="disabled"
        :aria-label="t('tags.removeFor', { name: tag.name })"
        @click.stop="$emit('remove')"
      />
    </template>
  </Badge>
</template>
<script setup lang="ts">
import { Badge, Button } from "frappe-ui";
import { useI18n } from "vue-i18n";
import {
  tagChipStyle,
  type DocumentTag,
} from "../../../../shared/documentTags";
defineProps<{ tag: DocumentTag; removable?: boolean; disabled?: boolean }>();
defineEmits<{ remove: [] }>();
const { t } = useI18n();
</script>
