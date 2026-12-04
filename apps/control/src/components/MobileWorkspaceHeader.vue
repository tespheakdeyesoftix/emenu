<template>
  <PageHeaderMobile class="workspace-mobile-section-header" :title="title">
    <template #prefix><WorkspaceHeaderLogo /></template>
    <template #suffix v-if="$slots.suffix"><slot name="suffix" /></template>
  </PageHeaderMobile>
</template>

<script setup lang="ts">
import { PageHeaderMobile } from "frappe-ui";
import WorkspaceHeaderLogo from "./WorkspaceHeaderLogo.vue";

defineProps<{ title: string }>();
</script>
