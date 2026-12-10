<template>
  <div v-if="isMobile && options?.selectable && selections" class="px-4 pt-3">
    <Checkbox
      :model-value="
        rows.length > 0 &&
        rows.every((row) => selections!.includes(String(row[rowKey])))
      "
      :label="selectionLabel"
      @update:model-value="
        emit(
          'update:selections',
          $event ? rows.map((row) => String(row[rowKey])) : [],
        )
      "
    />
  </div>
  <MobileListCards
    v-if="isMobile"
    :rows="rows"
    :columns="columns"
    :row-key="rowKey"
    :get-row-route="cardAction ? options?.getRowRoute || undefined : undefined"
    :on-row-click="cardAction ? options?.onRowClick : undefined"
  >
    <template #cell="cell"
      ><div
        v-if="
          options?.selectable &&
          selections &&
          cell.column.key === columns[0]?.key
        "
        class="flex items-center gap-3"
      >
        <div @click.stop @keydown.stop>
          <Checkbox
            :model-value="selections.includes(String(cell.row[rowKey]))"
            :aria-label="selectionLabel"
            @update:model-value="
              toggleMobile(String(cell.row[rowKey]), Boolean($event))
            "
          />
        </div>
        <slot name="cell" v-bind="cell" />
      </div>
      <slot v-else name="cell" v-bind="cell"
    /></template>
  </MobileListCards>
  <ListView
    v-else
    ref="listView"
    @update:selections="emit('update:selections', [...$event].map(String))"
    v-bind="$attrs"
    :rows="rows"
    :columns="columns"
    :row-key="rowKey"
    :options="options"
  >
    <template v-if="hideSelectionBanner" #default
      ><ListHeader /><ListRows
    /></template>
    <template #cell="cell"><slot name="cell" v-bind="cell" /></template>
  </ListView>
</template>

<script
  setup
  lang="ts"
  generic="Row extends object, Column extends { key: string; label: string }"
>
import type { RouteDestination } from "frappe-ui";
import { Checkbox } from "frappe-ui";
import { ref, watch } from "vue";
import { ListView, ListHeader, ListRows } from "frappe-ui/experimental";
import MobileListCards from "./MobileListCards.vue";
import { useWorkspaceShell } from "../composables/workspaceShellContext";

defineOptions({ inheritAttrs: false });
const props = defineProps<{
  rows: readonly Row[];
  columns: readonly Column[];
  rowKey: keyof Row & string;
  cardAction?: boolean;
  selections?: string[];
  selectionLabel?: string;
  hideSelectionBanner?: boolean;
  options?: {
    selectable?: boolean;
    rowHeight?: number;
    getRowRoute?: ((row: Row) => RouteDestination | null) | null;
    onRowClick?: (row: Row, event: MouseEvent) => void;
  };
}>();
const emit = defineEmits<{ "update:selections": [ids: string[]] }>();
const listView = ref<{ selections: Set<string> } | null>(null);
watch(
  () => [props.selections, listView.value] as const,
  ([ids, list]) => {
    if (
      !ids ||
      !list ||
      (ids.length === list.selections.size &&
        ids.every((id) => list.selections.has(id)))
    )
      return;
    list.selections.clear();
    ids.forEach((id) => list.selections.add(id));
  },
  { flush: "post" },
);
function toggleMobile(id: string, checked: boolean) {
  emit(
    "update:selections",
    checked
      ? [...(props.selections || []), id]
      : (props.selections || []).filter((value) => value !== id),
  );
}

defineSlots<{
  cell(props: {
    row: Row;
    column: Column;
    item: Row[keyof Row];
    align?: string;
  }): void;
}>();
const { isMobile } = useWorkspaceShell();
</script>
