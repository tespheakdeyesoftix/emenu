<template>
  <ModalPanel
    :open="open"
    :title="t('account.title')"
    :close-on-backdrop="false"
    @close="$emit('close')"
  >
    <AccountDetails
      :name="name"
      :email="email"
      :role="role"
      :initials="initials"
      :plan-name="planName"
      :expires-on="expiresOn"
      :signing-out="signingOut"
      @change-password="$emit('changePassword')"
      @sign-out="$emit('signOut')"
    />
  </ModalPanel>
</template>

<script setup lang="ts">
import AccountDetails from "./AccountDetails.vue";
import ModalPanel from "./ModalPanel.vue";
import { useI18n } from "vue-i18n";

const { t } = useI18n();

defineProps<{
  open: boolean;
  name: string;
  email: string;
  role: string;
  initials: string;
  planName: string;
  expiresOn: string | null;
  signingOut: boolean;
}>();

defineEmits<{
  close: [];
  changePassword: [];
  signOut: [];
}>();
</script>
