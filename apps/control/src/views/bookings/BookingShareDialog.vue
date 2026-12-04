<script setup lang="ts">
import { watch } from "vue";
import { Alert, Button, TextInput } from "frappe-ui";
import ModalPanel from "../../components/ModalPanel.vue";
import { useBookingText } from "./bookingLabels";
import { useBookingSharing } from "./useBookingSharing";
import { useAdminStore } from "../../stores/admin";

const props = defineProps<{ bookingId: string; open: boolean }>();
defineEmits<{ close: [] }>();
const { t } = useBookingText();
const { shares, activeLink, working, error, load, create, revoke, copy } =
  useBookingSharing(props.bookingId);
const store = useAdminStore();
watch(
  () => props.open,
  (open) => {
    if (open) void load();
  },
  { immediate: true },
);
function date(timestamp: number) {
  return new Intl.DateTimeFormat("en-GB", {
    timeZone: store.business.timezone || "Asia/Phnom_Penh",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(timestamp * 1000);
}
</script>

<template>
  <ModalPanel
    :open="open"
    :title="t('Share booking link', 'ចែករំលែកតំណការកក់')"
    @close="$emit('close')"
  >
    <div class="grid gap-4">
      <p class="text-sm text-ink-gray-6">
        {{
          t(
            "The link shows the venue, visit schedule, party size, and booking status for 30 days.",
            "តំណនេះបង្ហាញទីតាំង ពេលមកដល់ ចំនួនភ្ញៀវ និងស្ថានភាពការកក់រយៈពេល ៣០ ថ្ងៃ។",
          )
        }}
      </p>
      <Alert v-if="error" theme="red" :title="error" />
      <div v-if="activeLink" class="grid gap-2">
        <TextInput
          :model-value="activeLink.url"
          :label="t('Customer link', 'តំណសម្រាប់ភ្ញៀវ')"
          readonly
          variant="outline"
        />
        <div class="flex flex-wrap gap-2">
          <Button
            variant="solid"
            icon-left="lucide-copy"
            :label="t('Copy link', 'ចម្លងតំណ')"
            @click="copy"
          />
          <Button
            :href="activeLink.url"
            target="_blank"
            rel="noopener noreferrer"
            variant="outline"
            icon-left="lucide-external-link"
            :label="t('Open link', 'បើកតំណ')"
          />
        </div>
      </div>
      <ul v-if="shares.length" class="grid max-h-56 gap-2 overflow-y-auto">
        <li
          v-for="share in shares"
          :key="share.id"
          class="flex flex-wrap items-center justify-between gap-2 rounded border border-outline-gray-2 px-3 py-2"
        >
          <span class="text-sm">
            {{ share.locale.toUpperCase() }} · {{ t("Created", "បានបង្កើត") }}
            {{ date(share.created_at) }}
            <span class="block text-ink-gray-6"
              >{{ t("Expires", "ផុតកំណត់") }} {{ date(share.expires_at) }}</span
            >
          </span>
          <Button
            variant="outline"
            theme="red"
            :disabled="working"
            :label="t('Revoke link', 'បិទតំណ')"
            @click="revoke(share.id)"
          />
        </li>
      </ul>
    </div>
    <template #footer>
      <Button :label="t('Close', 'បិទ')" @click="$emit('close')" />
      <Button
        v-if="!activeLink"
        variant="solid"
        icon-left="lucide-link"
        :loading="working"
        :label="t('Create link', 'បង្កើតតំណ')"
        @click="create"
      />
    </template>
  </ModalPanel>
</template>
