<template>
  <Button
    :route="{ name: mobileWorkspaceRoutes.home }"
    :aria-label="t('mobileWorkspace.home')"
    variant="ghost"
    size="lg"
  >
    <template #icon>
      <BrandMark
        :title="store.business.name"
        :logo-url="store.business.logoUrl"
        compact
        class="[&>*]:!size-8 [&>*]:!rounded-lg"
      />
    </template>
  </Button>
</template>

<script setup lang="ts">
import { Button } from "frappe-ui";
import { useI18n } from "vue-i18n";
import BrandMark from "./BrandMark.vue";
import { useAdminStore } from "../stores/admin";
import { mobileWorkspaceRoutes } from "../utils/mobileWorkspace";

const { t } = useI18n();
const store = useAdminStore();
</script>
