<template>
  <ul
    v-if="heading"
    class="m-0 grid list-none gap-3 p-3 sm:grid-cols-2"
    data-mobile-list-cards
  >
    <li
      v-for="row in rows"
      :key="String(row[rowKey])"
      class="min-w-0 rounded-6 border border-outline-gray-1 bg-surface-base p-3 [&_.truncate]:whitespace-normal [&_.truncate]:break-words [content-visibility:auto] [contain-intrinsic-size:auto_12rem]"
      :class="{ 'cursor-pointer': getRowRoute || onRowClick }"
      @click="openCard"
    >
      <Button
        v-if="getRowRoute || onRowClick"
        :route="getRowRoute?.(row) || undefined"
        :disabled="Boolean(row['disabled' as keyof Row])"
        data-card-title-action
        variant="ghost"
        size="lg"
        icon-right="lucide-chevron-right"
        class="!h-auto !min-h-10 w-full !justify-between !px-0 text-start [&>span.truncate]:min-w-0 [&>span.truncate]:flex-1"
        @click="onRowClick?.(row, $event)"
      >
        <slot
          name="cell"
          :row="row"
          :column="heading"
          :item="value(row, heading)"
          >{{ value(row, heading) ?? "—" }}</slot
        >
      </Button>
      <div v-else class="min-w-0 font-semibold text-ink-gray-9">
        <slot
          name="cell"
          :row="row"
          :column="heading"
          :item="value(row, heading)"
          >{{ value(row, heading) ?? "—" }}</slot
        >
      </div>
      <dl
        v-if="fields.length"
        class="mb-0 mt-2 grid grid-cols-2 gap-x-3 gap-y-2 text-start"
      >
        <div v-for="column in fields" :key="column.key" class="min-w-0">
          <dt class="text-xs text-ink-gray-6">{{ column.label }}</dt>
          <dd
            class="m-0 mt-0.5 break-words text-sm text-ink-gray-9 [&_.text-right]:!text-start"
          >
            <slot
              name="cell"
              :row="row"
              :column="column"
              :item="value(row, column)"
              >{{ value(row, column) ?? "—" }}</slot
            >
          </dd>
        </div>
      </dl>
      <div
        v-if="actions.length"
        class="mt-2 flex flex-wrap items-center justify-end gap-2 border-t border-outline-gray-1 pt-2 empty:hidden [&>div]:flex-wrap"
      >
        <template v-for="column in actions" :key="column.key">
          <slot
            name="cell"
            :row="row"
            :column="column"
            :item="value(row, column)"
          />
        </template>
      </div>
    </li>
  </ul>
</template>

<script
  setup
  lang="ts"
  generic="Row extends object, Column extends { key: string; label: string }"
>
import { Button, type RouteDestination } from "frappe-ui";
import { computed } from "vue";

const props = defineProps<{
  rows: readonly Row[];
  columns: readonly Column[];
  rowKey: keyof Row & string;
  getRowRoute?: (row: Row) => RouteDestination | null;
  onRowClick?: (row: Row, event: MouseEvent) => void;
}>();

defineSlots<{
  cell(props: { row: Row; column: Column; item: Row[keyof Row] }): void;
}>();
const heading = computed(() => props.columns[0]);
const fields = computed(() =>
  props.columns.slice(1).filter((column) => column.label),
);
const actions = computed(() =>
  props.columns.slice(1).filter((column) => !column.label),
);

function value(row: Row, column: Column) {
  return row[column.key as keyof Row];
}

function openCard(event: MouseEvent) {
  if (
    !(event.currentTarget instanceof HTMLElement) ||
    !(event.target instanceof Element) ||
    event.target.closest(
      'a, button, input, select, textarea, label, summary, [role="button"]',
    )
  )
    return;
  event.currentTarget
    .querySelector<HTMLElement>("[data-card-title-action]")
    ?.click();
}
</script>
