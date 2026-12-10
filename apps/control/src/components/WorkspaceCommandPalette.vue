<script setup lang="ts">
import { KeyboardShortcut } from "frappe-ui";
import {
  CommandPalette,
  CommandPaletteEmpty,
  CommandPaletteFooter,
  CommandPaletteGroup,
  CommandPaletteInput,
  CommandPaletteItem,
  CommandPaletteList,
} from "frappe-ui/experimental";
import {
  ArrowUpRight,
  BarChart3,
  ClipboardList,
  Plus,
  Settings2,
  ShoppingCart,
  ContactRound,
  Store,
  Utensils,
  Wrench,
} from "lucide-vue-next";
import type { workspaceSearchText } from "../commands/workspaceCommands";
import type { WorkspaceCommandGroup } from "../commands/workspaceCommandHistory";

defineProps<{
  groups: WorkspaceCommandGroup[];
  text: typeof workspaceSearchText.en | typeof workspaceSearchText.km;
}>();
const open = defineModel<boolean>("open", { required: true });
const query = defineModel<string>("query", { required: true });
defineEmits<{ select: [value: unknown] }>();
const icons = {
  menu: Utensils,
  products: Settings2,
  service: ClipboardList,
  selling: ShoppingCart,
  employees: ContactRound,
  business: Store,
};
</script>
<template>
  <CommandPalette
    v-model:open="open"
    v-model:query="query"
    :filterable="false"
    :title="text.title"
    class="workspace-command-palette !max-h-[60dvh]"
    @select="(value) => $emit('select', value)"
  >
    <CommandPaletteInput :placeholder="text.placeholder" />
    <div
      class="border-b border-outline-gray-1 px-4 py-2 text-xs text-ink-gray-5"
    >
      {{ text.available }}
    </div>
    <CommandPaletteList class="!max-h-none min-h-0 flex-1 overscroll-contain">
      <CommandPaletteGroup
        v-for="group in groups"
        :key="group.id"
        :label="group.label"
      >
        <CommandPaletteItem
          v-for="command in group.commands"
          :key="command.id"
          :value="command.id"
          :label="command.label"
          :keywords="command.keywords"
          class="!h-auto !min-h-10 gap-2 !py-2"
        >
          <template #prefix>
            <component
              :is="
                command.kind === 'create'
                  ? Plus
                  : command.kind === 'report'
                    ? BarChart3
                    : command.kind === 'settings'
                      ? Settings2
                      : command.kind === 'tool'
                        ? Wrench
                        : icons[command.module]
              "
              :size="17"
              class="shrink-0 text-ink-gray-6"
              aria-hidden="true"
            />
          </template>
          <span
            class="min-w-0 whitespace-normal text-sm [overflow-wrap:anywhere]"
            >{{ command.label }}</span
          >
          <template #suffix
            ><span class="inline-flex items-center gap-2"
              ><span class="shrink-0 text-xs text-ink-gray-5">{{
                text[command.kind]
              }}</span
              ><ArrowUpRight
                :size="13"
                class="shrink-0 text-ink-gray-4"
                aria-hidden="true" /></span
          ></template>
        </CommandPaletteItem>
      </CommandPaletteGroup>
    </CommandPaletteList>
    <CommandPaletteEmpty>
      <p class="m-0 font-medium text-ink-gray-8">{{ text.empty }}</p>
      <p class="mb-0 mt-2 text-sm text-ink-gray-5">{{ text.hint }}</p>
    </CommandPaletteEmpty>
    <CommandPaletteFooter>
      <span class="flex items-center gap-1.5"
        ><KeyboardShortcut combo="Enter" /> {{ text.run }}</span
      >
      <span class="ml-auto flex items-center gap-1.5"
        ><KeyboardShortcut combo="Escape" /> {{ text.close }}</span
      >
    </CommandPaletteFooter>
  </CommandPalette>
</template>
