<script setup lang="ts">
import { computed } from "vue";
import { Button } from "frappe-ui";
import { ChevronLeft, ChevronRight } from "lucide-vue-next";
import { useI18n } from "vue-i18n";

const props = defineProps<{
  pagination: { page: number; pageSize: number; total: number };
  disabled?: boolean;
}>();
defineEmits<{ page: [page: number] }>();
const { t } = useI18n();
const pages = computed(() =>
  Math.max(1, Math.ceil(props.pagination.total / props.pagination.pageSize)),
);
const start = computed(() =>
  props.pagination.total
    ? (props.pagination.page - 1) * props.pagination.pageSize + 1
    : 0,
);
const end = computed(() =>
  Math.min(
    props.pagination.page * props.pagination.pageSize,
    props.pagination.total,
  ),
);
</script>
<template>
  <nav
    v-if="pagination.total > pagination.pageSize"
    class="card flex flex-col items-center justify-between gap-3 p-4 sm:flex-row"
    :aria-label="t('menus.productPages')"
  >
    <p class="m-0 text-xs font-bold text-black/45">
      {{ t('sales.showing', {from:start,to:end,total:pagination.total}) }}
    </p>
    <div class="flex items-center gap-2">
      <Button
        variant="subtle"
        size="lg"
        :disabled="pagination.page <= 1 || disabled"
        :aria-label="t('menus.previousPage')"
        @click="$emit('page', pagination.page - 1)"
      >
        <template #prefix
          ><ChevronLeft :size="16" aria-hidden="true" /></template
        >{{ t('pages.orders.previous') }}
      </Button>
      <span class="px-2 text-xs font-bold text-black/45"
        >{{ t('pages.orders.page', {page:pagination.page}) }} / {{ pages }}</span
      >
      <Button
        variant="subtle"
        size="lg"
        :disabled="pagination.page >= pages || disabled"
        :aria-label="t('menus.nextPage')"
        @click="$emit('page', pagination.page + 1)"
      >
        {{ t('pages.orders.next') }}<ChevronRight :size="16" aria-hidden="true" />
      </Button>
    </div>
  </nav>
</template>
