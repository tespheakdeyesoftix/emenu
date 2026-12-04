<script setup lang="ts">
import { useBookingColors } from "./useBookingColors";
import { computed, ref } from "vue";
import { Alert, Badge, Button } from "frappe-ui";
import ModalPanel from "../../components/ModalPanel.vue";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../utils/salesTable";
import type { HostBooking } from "../../../../../shared/bookingHost";
import type { BookingEditorState } from "./useBookingEditor";
import { bookingActionThemes, useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";
import BookingHistory from "./BookingHistory.vue";

const { bookingStatusThemes } = useBookingColors();
const { w, editor } = defineProps<{
  w: Workspace;
  editor: BookingEditorState;
}>();
const { t, status } = useBookingText();
const b = computed(() => editor.seed as HostBooking);
const canManage = computed(() => w.canEditBranch(b.value.branchId));
const { saving, error, readOnly } = editor;
type Action =
  "confirmed" | "declined" | "cancelled" | "no_show" | "checked_out";
const pending = ref<Action | null>(null);
const showHistory = ref(false);
const labels = computed<Record<Action, string>>(() => ({
  confirmed: t("Confirm booking", "បញ្ជាក់ការកក់"),
  declined: t("Decline request", "បដិសេធសំណើ"),
  cancelled: t("Cancel booking", "លុបចោលការកក់"),
  no_show: t("Mark as no-show", "កត់ថាភ្ញៀវមិនបានមក"),
  checked_out: t("Check out", "បញ្ចប់ការចូលអង្គុយ"),
}));
const actions = computed<Action[]>(() => {
  switch (b.value.status) {
    case "requested":
      return ["confirmed", "declined", "cancelled"];
    case "confirmed":
      return Date.parse(b.value.arrivalAt) <= w.anchor.value
        ? ["no_show", "cancelled"]
        : ["cancelled"];
    case "checked_in":
      return ["checked_out"];
    default:
      return [];
  }
});

const local = (at: string | null) => formatSaleTimestamp(at, w.timezone.value);
async function apply() {
  if (pending.value && (await editor.save(pending.value))) pending.value = null;
  else if (editor.stale.value) pending.value = null;
}
</script>
<template>
  <section class="grid gap-3 rounded-6 border border-outline-gray-2 p-4">
    <div class="flex flex-wrap items-center gap-2">
      <Badge :theme="bookingStatusThemes[b.status]" :label="status(b.status)" />
      <span class="font-mono text-sm">{{ b.id }}</span>
      <Button
        class="ml-auto"
        icon-left="lucide-history"
        :label="t('Change history', 'ប្រវត្តិកែប្រែ')"
        @click="showHistory = true"
      />
    </div>
    <div class="flex flex-wrap gap-x-5 gap-y-1 text-sm text-ink-gray-7">
      <span v-if="w.branches.value.length > 1">{{ b.branchName }}</span>
      <a
        v-if="b.guestPhone"
        :href="'tel:' + b.guestPhone.replace(/[^\d+*#,;]/g, '')"
        class="underline"
        >{{ b.guestPhone }}</a
      >
    </div>
    <p v-if="b.termsAcceptedAt" class="break-words text-sm">
      {{ t("Guest accepted terms", "ភ្ញៀវបានយល់ព្រមលក្ខខណ្ឌ") }} ·
      {{ local(b.termsAcceptedAt) }} · {{ b.termsText }}
    </p>
    <dl class="flex flex-wrap gap-x-8 gap-y-3">
      <div>
        <dt>{{ t("Recorded", "កាលបរិច្ឆេទបង្កើត") }}</dt>
        <dd>{{ local(b.createdAt) }}</dd>
      </div>
      <div>
        <dt>{{ t("Source", "ប្រភព") }}</dt>
        <dd>
          {{
            b.source === "guest"
              ? t("Guest", "ភ្ញៀវ")
              : b.source === "staff"
                ? t("Staff", "បុគ្គលិក")
                : b.source
          }}
        </dd>
      </div>
      <div v-if="b.linkedSale && w.canViewSales.value">
        <dt>{{ t("POS sale", "វិក្កយបត្រ POS") }}</dt>
        <dd>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            icon-right="lucide-arrow-up-right"
            class="!px-0 !text-ink-blue-5 hover:underline"
            aria-haspopup="dialog"
            :label="
              b.linkedSale.document_number?.trim() ||
              t('View sale', 'មើលវិក្កយបត្រ')
            "
            @click="b.linkedSale && w.openBill(b.linkedSale.id)"
          />
        </dd>
      </div>
    </dl>

    <Alert
      v-if="b.tableConflict"
      theme="amber"
      :title="
        t(
          'Overlapping table reservations. Review the assigned tables.',
          'ការកក់តុត្រួតគ្នា។ សូមពិនិត្យតុដែលបានកក់។',
        )
      "
    />
    <Alert
      v-if="!canManage"
      :title="
        t(
          'You can view this booking in read-only mode.',
          'អ្នកអាចមើលការកក់នេះបានតែប៉ុណ្ណោះ។',
        )
      "
    />
    <Alert
      v-if="b.checkinPending"
      :title="
        t(
          'Check-in is in progress on the POS register.',
          'ម៉ាស៊ីន POS កំពុងដំណើរការចូលអង្គុយ។',
        )
      "
    />
    <p
      v-else-if="canManage && b.status === 'confirmed'"
      class="m-0 text-sm text-ink-gray-7"
    >
      {{
        b.tableId
          ? t(
              "When the party arrives, check them in on the POS register.",
              "ពេលភ្ញៀវមកដល់ សូមកត់ត្រាការចូលអង្គុយនៅលើម៉ាស៊ីន POS។",
            )
          : t(
              "Assign a primary table before checking this party in on the POS register.",
              "សូមកំណត់តុចម្បង មុនពេលកត់ត្រាការចូលអង្គុយនៅលើម៉ាស៊ីន POS។",
            )
      }}
    </p>

    <div v-if="!readOnly && actions.length" class="flex flex-wrap gap-2">
      <Button
        v-for="action in actions"
        :key="action"
        :disabled="saving || editor.stale.value"
        variant="subtle"
        :theme="bookingActionThemes[action]"
        :label="labels[action]"
        @click="pending = action"
      />
    </div>
    <BookingHistory
      v-if="showHistory"
      :w="w"
      :id="b.id"
      @close="showHistory = false"
    />
    <ModalPanel
      v-if="pending"
      open
      :title="labels[pending]"
      :close-on-backdrop="!saving"
      @close="!saving && (pending = null)"
    >
      <p class="text-lg-semibold">
        {{ editor.form.guestName || editor.form.guestPhone }}
      </p>
      <p class="mt-1 text-ink-gray-6">
        {{ formatBusinessDate(editor.form.arrivalDate) }} ·
        {{ editor.form.arrivalTime }}
      </p>
      <p class="mt-4 flex items-center gap-2">
        <Badge
          :theme="bookingStatusThemes[b.status]"
          :label="status(b.status)"
        />
        →
        <Badge :theme="bookingStatusThemes[pending]" :label="status(pending)" />
      </p>
      <Alert
        v-if="error"
        class="mt-3"
        theme="red"
        :title="error"
        role="alert"
      />
      <template #footer
        ><div class="flex justify-end gap-2">
          <Button
            size="lg"
            :disabled="saving"
            :label="t('Back', 'ត្រឡប់')"
            @click="pending = null"
          />
          <Button
            size="lg"
            variant="solid"
            :theme="bookingActionThemes[pending]"
            :loading="saving"
            :label="labels[pending]"
            @click="apply"
          /></div
      ></template>
    </ModalPanel>
  </section>
</template>
<style scoped>
dt {
  @apply text-sm text-ink-gray-6;
}
dd {
  @apply m-0 break-words text-sm text-ink-gray-9;
}
</style>
