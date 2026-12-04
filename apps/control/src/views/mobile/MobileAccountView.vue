<template>
  <MobileWorkspaceHeader :title="t('mobileWorkspace.account')" />
  <div class="mx-auto max-w-xl">
    <AccountDetails
      v-bind="account"
      @change-password="openPasswordDialog"
      @sign-out="signOut"
    >
      <section
        class="mt-4 flex flex-wrap items-center justify-between gap-3 rounded-6 border border-outline-gray-1 p-4"
        :aria-label="t('language.label')"
      >
        <h2 class="m-0 text-base-semibold text-ink-gray-9">
          {{ t("language.label") }}
        </h2>
        <LanguageSwitcher />
      </section>
    </AccountDetails>
  </div>
</template>

<script setup lang="ts">
import { useI18n } from "vue-i18n";
import AccountDetails from "../../components/AccountDetails.vue";
import LanguageSwitcher from "../../components/LanguageSwitcher.vue";
import MobileWorkspaceHeader from "../../components/MobileWorkspaceHeader.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";

const { t } = useI18n();
const { account, openPasswordDialog, signOut } = useWorkspaceShell();
</script>
