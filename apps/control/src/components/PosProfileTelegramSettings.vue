<template>
  <div class="space-y-5">
    <p class="m-0 text-sm text-ink-gray-6">{{ t('profileTelegram.help') }}</p>
    <div class="grid gap-5 sm:grid-cols-2">
      <label class="block">
        <span class="label">{{ t('profileTelegram.botToken') }}</span>
        <TextInput :model-value="settings.bot_token ?? ''" type="password" size="lg" variant="outline"
          autocomplete="new-password" :maxlength="121" :required="enabled && !hasSavedToken"
          :aria-label="t('profileTelegram.botToken')" :placeholder="hasSavedToken ? t('profileTelegram.keepToken') : '123456789:…'"
          @update:model-value="update('bot_token', String($event))" />
        <div class="mt-2 flex flex-wrap items-center gap-x-3 gap-y-1">
          <span class="text-sm text-ink-gray-5">{{ t(hasSavedToken ? 'profileTelegram.tokenSaved' : 'profileTelegram.tokenPrivate') }}</span>
          <Button v-if="hasSavedToken" variant="ghost" size="sm" :label="t('profileTelegram.removeToken')" @click="removeToken" />
        </div>
      </label>
      <label class="block">
        <span class="label">{{ t('profileTelegram.chatId') }}</span>
        <TextInput :model-value="settings.chat_id" size="lg" variant="outline" :maxlength="33"
          :required="enabled" :aria-label="t('profileTelegram.chatId')" placeholder="-1001234567890"
          @update:model-value="update('chat_id', String($event).trim())" />
        <p class="mb-0 mt-2 text-sm text-ink-gray-5">{{ t('profileTelegram.chatHelp') }}</p>
      </label>
    </div>
    <fieldset class="space-y-4 rounded-xl border border-outline-gray-2 p-4">
      <legend class="px-1 text-sm font-semibold">{{ t('profileTelegram.events') }}</legend>
      <div class="grid gap-4">
        <Checkbox v-for="event in events" :key="event" :model-value="settings[event]"
          :label="t('profileTelegram.' + event)" :aria-label="t('profileTelegram.' + event)"
          @update:model-value="update(event, $event === true)" />
      </div>
    </fieldset>
  </div>
</template>

<script setup lang="ts">
import { Button, Checkbox, TextInput } from 'frappe-ui';
import { useI18n } from 'vue-i18n';
import type { PosProfileTelegramSettings } from '../../../../shared/posProfileTelegram';
import { usePosProfileTelegramSettings } from '../composables/usePosProfileTelegramSettings';

const settings = defineModel<PosProfileTelegramSettings>({ required: true });
const { t } = useI18n();
const { enabled, hasSavedToken, update, removeToken, events } = usePosProfileTelegramSettings(settings);
</script>
