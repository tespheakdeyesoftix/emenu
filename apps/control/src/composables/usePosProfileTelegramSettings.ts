import { computed, type Ref } from 'vue';
import { defaultPosTelegramSettings, posTelegramEvents, type PosProfileTelegramSettings } from '../../../../shared/posProfileTelegram';

export function usePosProfileTelegramSettings(model: Ref<PosProfileTelegramSettings>) {
  const enabled = computed(() => posTelegramEvents.some(event => model.value[event]));
  const hasSavedToken = computed(() => model.value.has_bot_token === true && model.value.bot_token !== null);
  function update<K extends keyof PosProfileTelegramSettings>(key: K, value: PosProfileTelegramSettings[K]) {
    model.value = { ...defaultPosTelegramSettings, ...model.value, [key]: value };
  }
  function removeToken() {
    model.value = { ...model.value, bot_token: null, has_bot_token: false,
      sale_closed: false, cashier_shift_closed: false, working_day_closed: false };
  }
  return { enabled, hasSavedToken, update, removeToken, events: posTelegramEvents };
}
