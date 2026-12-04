<template>
  <div
    class="flex items-center gap-4"
    :class="mobile
      ? 'rounded-[1.5rem] bg-gradient-to-br from-[#12352a] to-[#245344] p-5 text-white shadow-sm'
      : 'rounded-2xl bg-cream p-4'"
  >
    <Avatar
      :class="mobile ? '!size-14 shrink-0 !bg-[#d8f1c8] !text-[#173f32]' : 'size-12'"
      theme="amber"
    >
      <span :class="mobile ? 'text-xl-semibold' : 'text-base-semibold'">{{ initials }}</span>
    </Avatar>
    <div class="min-w-0">
      <div :class="mobile ? 'break-words text-xl-semibold' : 'truncate font-bold'">{{ name }}</div>
      <div :class="mobile ? 'break-words text-sm text-white/85' : 'truncate text-sm text-black/45'">{{ email }}</div>
      <div
        class="text-xs font-bold capitalize"
        :class="mobile ? 'mt-2 inline-block rounded-full bg-white/15 px-2.5 py-1 text-white' : 'mt-1 text-emerald-700'"
      >
        {{ roleLabel }}
      </div>
    </div>
  </div>
  <section
    class="mt-4 border border-outline-gray-1 p-4"
    :class="mobile ? 'rounded-2xl shadow-sm' : 'rounded-6'"
    :aria-label="t('account.subscription')"
  >
    <h2 class="m-0 flex items-center gap-3 text-base-semibold text-ink-gray-9">
      <span v-if="mobile" class="grid size-10 shrink-0 place-items-center rounded-xl bg-emerald-50 text-emerald-800">
        <WalletCards :size="20" aria-hidden="true" />
      </span>
      {{ t("account.subscription") }}
    </h2>
    <dl class="mb-0 mt-3 grid grid-cols-2 gap-4" :class="{ 'rounded-xl bg-surface-gray-1 p-3': mobile }">
      <div class="min-w-0">
        <dt class="text-sm text-ink-gray-6">{{ t("account.plan") }}</dt>
        <dd class="m-0 mt-1 break-words">
          <span v-if="mobile" class="text-base-semibold text-ink-gray-9">{{ planName }}</span>
          <Badge v-else :label="planName" />
        </dd>
      </div>
      <div class="min-w-0">
        <dt class="text-sm text-ink-gray-6">{{ t("account.expires") }}</dt>
        <dd class="m-0 mt-1 break-words text-base-medium">
          {{ expiresOn ? formatBusinessDate(expiresOn) : t("shell.noExpiry") }}
        </dd>
      </div>
    </dl>
  </section>
  <slot />
  <div v-if="mobile" class="mt-4 grid gap-3">
    <Button
      size="lg"
      variant="outline"
      class="!h-auto !min-h-16 w-full !justify-start !gap-3 !rounded-2xl !p-3 text-start shadow-sm [&>span.truncate]:min-w-0 [&>span.truncate]:flex-1 [&>span.truncate]:whitespace-normal"
      @click="$emit('changePassword')"
    >
      <template #prefix>
        <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-sky-50 text-sky-800">
          <KeyRound :size="20" aria-hidden="true" />
        </span>
      </template>
      <span class="break-words text-base-semibold">{{ t("account.changePassword") }}</span>
      <template #suffix><ChevronRight :size="18" aria-hidden="true" class="shrink-0 text-ink-gray-5" /></template>
    </Button>
    <Button
      size="lg"
      variant="outline"
      theme="red"
      class="!h-auto !min-h-16 w-full !justify-start !gap-3 !rounded-2xl !p-3 text-start shadow-sm [&>span.truncate]:min-w-0 [&>span.truncate]:flex-1 [&>span.truncate]:whitespace-normal"
      :loading="signingOut"
      @click="$emit('signOut')"
    >
      <template #prefix>
        <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-red-50 text-red-700">
          <LogOut :size="20" aria-hidden="true" />
        </span>
      </template>
      <span class="break-words text-base-semibold">{{ t(signingOut ? "account.signingOut" : "account.signOut") }}</span>
      <template #suffix><ChevronRight :size="18" aria-hidden="true" class="shrink-0" /></template>
    </Button>
  </div>
  <div v-else class="mt-5 flex flex-wrap justify-end gap-2">
    <Button
      size="lg"
      variant="outline"
      icon-left="lucide-key-round"
      :label="t('account.changePassword')"
      @click="$emit('changePassword')"
    />
    <Button
      size="lg"
      theme="red"
      icon-left="lucide-log-out"
      :label="t('account.signOut')"
      :loading="signingOut"
      :loading-text="t('account.signingOut')"
      @click="$emit('signOut')"
    />
  </div>
</template>

<script setup lang="ts">
import { Avatar, Badge, Button } from "frappe-ui";
import { ChevronRight, KeyRound, LogOut, WalletCards } from "lucide-vue-next";
import { formatBusinessDate } from "../utils/salesTable";
import { computed } from "vue";
import { useI18n } from "vue-i18n";

const { t } = useI18n();

const props = defineProps<{
  name: string;
  email: string;
  role: string;
  initials: string;
  planName: string;
  expiresOn: string | null;
  signingOut: boolean;
  mobile?: boolean;
}>();
const roleLabel = computed(() => {
  const key = `shell.roles.${props.role}`;
  const label = t(key);
  return label === key ? props.role : label;
});

defineEmits<{
  changePassword: [];
  signOut: [];
}>();
</script>
