<script setup lang="ts">
import { ref } from "vue";
import { Alert, Button } from "frappe-ui";
import ModalPanel from "../../components/ModalPanel.vue";
import { useAdminStore } from "../../stores/admin";
import BookingShareDialog from "./BookingShareDialog.vue";
import BookingPrintSheet from "./BookingPrintSheet.vue";
import { useBookingText } from "./bookingLabels";
import { useBookingOutput } from "./useBookingOutput";
import type { EditorSeed } from "./useBookings";
const props = defineProps<{
  booking: EditorSeed;
  timezone: string;
  disabled: boolean;
  canShare: boolean;
}>();
const { t } = useBookingText();
const store = useAdminStore();
const previewOpen = ref(false);
const sharing = ref(false);
const { printBody, print, printing, error } = useBookingOutput(
  () => props.booking,
);
function showPreview() {
  error.value = "";
  previewOpen.value = true;
}
function closePreview() {
  if (!printing.value) previewOpen.value = false;
}
</script>
<template>
  <div class="mr-auto flex items-center gap-1">
    <Button
      type="button"
      variant="outline"
      icon-left="lucide-printer"
      :label="t('Print', 'បោះពុម្ព')"
      :tooltip="t('Print saved booking', 'បោះពុម្ពការកក់ដែលបានរក្សាទុក')"
      aria-haspopup="dialog"
      :disabled="disabled"
      @click="showPreview"
    />
  </div>
  <ModalPanel
    v-if="previewOpen"
    open
    size="large"
    fit-viewport
    :title="t('Print preview', 'មើលជាមុនមុនបោះពុម្ព')"
    :close-on-backdrop="!printing"
    @close="closePreview"
  >
    <div
      class="rounded-xl border border-outline-gray-1 bg-surface-gray-2 p-2 sm:p-5"
    >
      <div
        class="mx-auto max-w-[186mm] rounded-sm bg-white p-3 shadow-sm sm:p-7"
      >
        <div ref="printBody">
          <BookingPrintSheet
            :booking="booking"
            :business="store.business"
            :timezone="timezone"
          />
        </div>
      </div>
    </div>
    <template #footer>
      <div class="grid w-full gap-2">
        <Alert v-if="error" theme="red" :title="error" />
        <div class="flex flex-wrap justify-end gap-2">
          <Button
            v-if="canShare"
            variant="outline"
            icon-left="lucide-share-2"
            :disabled="printing"
            :label="t('Share link', 'ចែករំលែកតំណ')"
            @click="sharing = true"
          />
          <Button
            :label="t('Close', 'បិទ')"
            :disabled="printing"
            @click="closePreview"
          />
          <Button
            type="button"
            variant="solid"
            icon-left="lucide-printer"
            :label="t('Print', 'បោះពុម្ព')"
            :loading="printing"
            @click="print"
          />
        </div>
      </div>
    </template>
  </ModalPanel>
  <BookingShareDialog
    v-if="previewOpen && canShare && booking.id"
    :open="sharing"
    :booking-id="booking.id"
    @close="sharing = false"
  />
</template>
