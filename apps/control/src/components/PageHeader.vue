<template>
  <FrappePageHeader class="min-h-[71px] !border-0 !px-0 py-3">
    <div
      class="relative flex w-full min-w-0 flex-wrap items-center justify-between gap-3"
      :class="{ 'pe-11 max-lg:gap-1.5': showBranchIcon }"
    >
      <div class="flex min-w-0 items-center gap-2.5" :class="{ 'max-lg:gap-1.5': showBranchIcon }">
        <WorkspaceHeaderLogo class="lg:hidden" />
        <h1 class="min-w-0 text-2xl-semibold text-ink-gray-9 [overflow-wrap:anywhere]">{{ title }}</h1>
      </div>
      <div
        v-if="$slots.default"
        :inert="actionsDisabled"
        class="ml-auto flex min-w-0 max-w-full flex-wrap items-center justify-end gap-2"
        :class="{ 'max-lg:gap-1': showBranchIcon }"
      >
        <slot />
      </div>
      <DefaultBranchSelector v-if="showBranchIcon" icon-only class="absolute end-0 top-0" />
    </div>
  </FrappePageHeader>
</template>

<script setup lang="ts">
import { PageHeader as FrappePageHeader } from "frappe-ui";
import { computed, inject } from "vue";
import DefaultBranchSelector from "./DefaultBranchSelector.vue";
import { workspaceShellKey } from "../composables/workspaceShellContext";
import { useAdminStore } from "../stores/admin";
import { workspaceActionsDisabled } from "../utils/workspaceHeader";
import WorkspaceHeaderLogo from "./WorkspaceHeaderLogo.vue";

defineProps<{ title: string }>();
const actionsDisabled = inject(workspaceActionsDisabled);
const workspace = inject(workspaceShellKey, null);
const store = useAdminStore();
const showBranchIcon = computed(
  () => workspace?.isMobile.value && store.loaded && store.workspaceBranches.length > 1,
);
</script>
