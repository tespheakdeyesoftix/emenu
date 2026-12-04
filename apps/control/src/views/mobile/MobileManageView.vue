<template>
  <MobileWorkspaceHeader :title="t('mobileWorkspace.manage')" />
  <MobileManageMenu
    :selected-module="manageModule"
    @select-module="selectModule"
  />
</template>

<script setup lang="ts">
import { useI18n } from "vue-i18n";
import { useRouter } from "vue-router";
import type { ControlModule } from "../../../../../shared/controlNavigation";
import MobileManageMenu from "../../components/MobileManageMenu.vue";
import MobileWorkspaceHeader from "../../components/MobileWorkspaceHeader.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";
import { mobileWorkspaceRoutes } from "../../utils/mobileWorkspace";

const { t } = useI18n();
const router = useRouter();
const { manageModule } = useWorkspaceShell();

function selectModule(module: ControlModule) {
  void router.push({ name: mobileWorkspaceRoutes.manage, params: { module } });
}
</script>
