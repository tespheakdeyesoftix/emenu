<template>
  <MobileWorkspaceHeader :title="t('mobileWorkspace.account')" />
  <div class="mx-auto max-w-xl pb-3">
    <AccountDetails
      v-bind="account"
      mobile
      @change-password="openPasswordDialog"
      @sign-out="signOut"
    >
      <section
        class="mt-4 rounded-2xl border border-outline-gray-1 p-4 shadow-sm"
        :aria-label="t('language.label')"
      >
        <h2 class="m-0 mb-3 flex items-center gap-3 text-base-semibold text-ink-gray-9">
          <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-violet-50 text-violet-800">
            <Languages :size="20" aria-hidden="true" />
          </span>
          {{ t("language.label") }}
        </h2>
        <LanguageSwitcher full-width />
      </section>
    </AccountDetails>
  </div>
</template>

<script setup lang="ts">
import { Languages } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import AccountDetails from "../../components/AccountDetails.vue";
import LanguageSwitcher from "../../components/LanguageSwitcher.vue";
import MobileWorkspaceHeader from "../../components/MobileWorkspaceHeader.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";

const { t } = useI18n();
const { account, openPasswordDialog, signOut } = useWorkspaceShell();
</script>
