<script setup lang="ts">
import { Alert, Badge, Button, TextInput } from "frappe-ui";
import { Check, MapPin, Search, Store } from "lucide-vue-next";
import type { WorkspaceBranchChooser } from "../composables/useWorkspaceBranchChooser";
defineProps<{ c: WorkspaceBranchChooser }>();
</script>
<template>
  <div class="space-y-3">
    <p class="m-0 text-sm leading-5 text-ink-gray-5">
      {{ c.t("workspaceBranch.help") }}
    </p>
    <TextInput
      v-if="c.store.workspaceBranches.length > 5"
      v-model="c.query.value"
      type="search"
      variant="outline"
      :placeholder="c.t('workspaceBranch.search')"
      :aria-label="c.t('workspaceBranch.search')"
    >
      <template #prefix><Search :size="15" aria-hidden="true" /></template>
    </TextInput>
    <p class="m-0 text-xs font-medium text-ink-gray-5" aria-live="polite">
      {{ c.t("workspaceBranch.available", { count: c.filtered.value.length }) }}
    </p>
    <div
      class="max-h-[min(26rem,55dvh)] space-y-2 overflow-y-auto overscroll-contain p-px"
      role="group"
      :aria-label="c.t('workspaceBranch.choose')"
    >
      <Button
        v-for="branch in c.filtered.value"
        :key="branch.id"
        variant="ghost"
        class="branch-choice !h-auto w-full !justify-start !whitespace-normal !rounded-xl border !p-3 text-left"
        :class="
          branch.id === c.store.defaultBranchId
            ? 'border-emerald-200 !bg-emerald-50'
            : 'border-outline-gray-1 !bg-surface-base hover:!bg-surface-gray-1'
        "
        :aria-label="c.t('workspaceBranch.select', { name: branch.name })"
        :aria-pressed="branch.id === c.store.defaultBranchId"
        :loading="
          c.store.branchPreferenceSaving && c.savingId.value === branch.id
        "
        :disabled="c.store.branchPreferenceSaving"
        @click="c.select(branch.id)"
      >
        <span class="flex w-full min-w-0 items-center gap-3">
          <span
            class="grid size-10 shrink-0 place-items-center rounded-xl"
            :class="
              branch.id === c.store.defaultBranchId
                ? 'bg-emerald-100 text-emerald-800'
                : 'bg-surface-gray-2 text-ink-gray-6'
            "
            ><Store :size="18" aria-hidden="true"
          /></span>
          <span class="min-w-0 flex-1 space-y-1">
            <span
              class="block break-words text-base-semibold text-ink-gray-9"
              >{{ branch.name }}</span
            >
            <span
              v-if="branch.address"
              class="flex items-start gap-1 text-xs leading-4 text-ink-gray-5"
              ><MapPin
                :size="12"
                class="mt-0.5 shrink-0"
                aria-hidden="true"
              /><span class="break-words">{{ branch.address }}</span></span
            >
            <Badge
              v-if="branch.isDefault"
              :label="c.t('workspaceBranch.businessDefault')"
              size="sm"
              theme="gray"
            />
          </span>
          <span
            v-if="branch.id === c.store.defaultBranchId"
            class="grid size-6 shrink-0 place-items-center rounded-full bg-emerald-600 text-white"
            ><Check :size="14" :stroke-width="2.5" aria-hidden="true"
          /></span>
        </span>
      </Button>
      <p
        v-if="!c.filtered.value.length"
        class="m-0 rounded-xl bg-surface-gray-1 p-5 text-center text-sm text-ink-gray-5"
        role="status"
      >
        {{ c.t("workspaceBranch.noMatches") }}
      </p>
    </div>
    <Alert
      v-if="c.store.branchPreferenceError"
      theme="red"
      :title="c.store.branchPreferenceError"
    />
  </div>
</template>
<style scoped>
.branch-choice > :deep(span.truncate) {
  flex: 1;
  min-width: 0;
  width: 100%;
  white-space: normal;
  text-align: left;
}
</style>
