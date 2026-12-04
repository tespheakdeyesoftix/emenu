<template>
  <PageHeaderMobile class="workspace-mobile-section-header" :title="title">
    <template #prefix><WorkspaceHeaderLogo /></template>
    <template #suffix>
      <div class="flex items-center gap-1">
        <slot name="suffix" />
        <DefaultBranchSelector icon-only />
      </div>
    </template>
  </PageHeaderMobile>
</template>

<script setup lang="ts">
import { PageHeaderMobile } from "frappe-ui";
import DefaultBranchSelector from "./DefaultBranchSelector.vue";
import WorkspaceHeaderLogo from "./WorkspaceHeaderLogo.vue";

defineProps<{ title: string }>();
</script>
