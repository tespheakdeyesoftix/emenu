<template>
  <MobileListCards
    v-if="isMobile"
    :rows="rows"
    :columns="columns"
    :row-key="rowKey"
    :get-row-route="cardAction ? options?.getRowRoute || undefined : undefined"
    :on-row-click="cardAction ? options?.onRowClick : undefined"
  >
    <template #cell="cell"><slot name="cell" v-bind="cell" /></template>
  </MobileListCards>
  <ListView
    v-else
    v-bind="$attrs"
    :rows="rows"
    :columns="columns"
    :row-key="rowKey"
    :options="options"
  >
    <template #cell="cell"><slot name="cell" v-bind="cell" /></template>
  </ListView>
</template>

<script
  setup
  lang="ts"
  generic="Row extends object, Column extends { key: string; label: string }"
>
import type { RouteDestination } from "frappe-ui";
import { ListView } from "frappe-ui/experimental";
import MobileListCards from "./MobileListCards.vue";
import { useWorkspaceShell } from "../composables/workspaceShellContext";

defineOptions({ inheritAttrs: false });
defineProps<{
  rows: readonly Row[];
  columns: readonly Column[];
  rowKey: keyof Row & string;
  cardAction?: boolean;
  options?: {
    selectable?: boolean;
    rowHeight?: number;
    getRowRoute?: ((row: Row) => RouteDestination | null) | null;
    onRowClick?: (row: Row, event: MouseEvent) => void;
  };
}>();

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
