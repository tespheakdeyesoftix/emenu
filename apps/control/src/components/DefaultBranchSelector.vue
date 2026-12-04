<script setup lang="ts">
import { BottomSheet, Button, Popover, Spinner } from "frappe-ui";
import { ChevronsUpDown, Store } from "lucide-vue-next";
import { computed } from "vue";
import BranchChooserContent from "./BranchChooserContent.vue";
import { useWorkspaceBranchChooser } from "../composables/useWorkspaceBranchChooser";

defineProps<{ iconOnly?: boolean }>();
const c = useWorkspaceBranchChooser();
const triggerProps = computed(() => ({
  id: c.triggerId,
  "aria-label": c.t("workspaceBranch.change", { name: c.selected.value?.name || "" }),
  "aria-haspopup": "dialog" as const,
  "aria-expanded": c.open.value,
  "aria-controls": c.open.value ? c.panelId : undefined,
  disabled: c.store.branchPreferenceSaving,
}));
</script>
<template>
  <div v-if="c.canChoose.value || (iconOnly && c.store.loaded && c.selected.value)">
    <template v-if="iconOnly">
      <Button
        v-if="c.canChoose.value"
        v-bind="triggerProps"
        variant="ghost"
        size="lg"
        icon="lucide-store"
        :title="triggerProps['aria-label']"
        class="workspace-branch-icon !size-10"
        @click="c.show"
      />
      <span v-else class="workspace-branch-icon grid size-10 place-items-center text-ink-gray-5" aria-hidden="true">
        <Store :size="20" />
      </span>
    </template>
    <Popover
      v-else
      trigger="manual"
      :open="c.open.value && !c.mobile.value"
      side="right"
      align="start"
      :offset="12"
      bare
      @update:open="c.setDesktopOpen"
      @close="c.restoreFocus"
    >
      <template #trigger>
        <Button
          v-bind="triggerProps"
          variant="outline"
          class="branch-trigger group !h-auto w-full !justify-start !whitespace-normal !rounded-xl !p-3 text-left shadow-sm"
          @click="c.show"
        >
          <span class="flex w-full min-w-0 items-center gap-2.5">
            <span
              class="grid size-9 shrink-0 place-items-center rounded-xl bg-emerald-50 text-emerald-700"
              ><Store :size="18" aria-hidden="true"
            /></span>
            <span class="min-w-0 flex-1">
              <span
                class="mb-1 block text-xs font-medium leading-4 text-ink-gray-5"
                >{{ c.t("workspaceBranch.label") }}</span
              >
              <span
                class="block truncate text-base-semibold text-ink-gray-9"
                :title="c.selected.value?.name"
                >{{ c.selected.value?.name }}</span
              >
            </span>
            <Spinner
              v-if="c.store.branchPreferenceSaving"
              class="!size-4 shrink-0"
            /><ChevronsUpDown
              v-else
              :size="15"
              class="shrink-0 text-ink-gray-5 transition-colors group-hover:text-ink-gray-9"
              aria-hidden="true"
            />
          </span>
        </Button>
      </template>
      <div
        :id="c.panelId"
        :aria-labelledby="c.titleId"
        class="w-[340px] max-w-[calc(100vw-2rem)] overflow-hidden rounded-2xl border border-outline-gray-1 bg-surface-base shadow-xl"
      >
        <div
          class="flex items-center justify-between gap-3 border-b border-outline-gray-1 px-4 py-3"
        >
          <h3 :id="c.titleId" class="m-0 text-lg-semibold text-ink-gray-9">
            {{ c.t("workspaceBranch.choose") }}
          </h3>
          <Button
            variant="ghost"
            icon="lucide-x"
            :aria-label="c.t('common.close')"
            @click="c.close"
          />
        </div>
        <BranchChooserContent :c="c" class="p-4" />
      </div>
    </Popover>
    <BottomSheet
      v-if="c.canChoose.value && (iconOnly || c.mobile.value)"
      :open="c.open.value"
      :title="c.t('workspaceBranch.choose')"
      @update:open="
        (value) => {
          if (!value) c.close();
        }
      "
      @after-leave="c.restoreFocus"
    >
      <div
        :id="c.panelId"
        class="space-y-4 px-4 pb-5 [padding-bottom:max(1.25rem,env(safe-area-inset-bottom))]"
      >
        <BranchChooserContent :c="c" />
        <Button variant="subtle" size="lg" class="w-full" @click="c.close">{{
          c.t("common.close")
        }}</Button>
      </div>
    </BottomSheet>
  </div>
</template>
<style scoped>
.branch-trigger {
  background: var(--surface-base, #fff);
  transition:
    border-color 0.15s,
    box-shadow 0.15s;
}
.branch-trigger:hover {
  box-shadow: 0 3px 10px rgb(0 0 0 / 0.06);
}
.branch-trigger > :deep(span.truncate) {
  flex: 1;
  width: 100%;
  min-width: 0;
  text-align: left;
}
</style>
