<script setup lang="ts">
import { computed, nextTick, ref } from "vue";
import {
  Alert,
  Button,
  LoadingText,
  Select,
  Textarea,
  TextInput,
} from "frappe-ui";
import { Accordion } from "frappe-ui/experimental";
import {
  CalendarClock,
  LayoutGrid,
  NotebookPen,
  UserRound,
  Utensils,
} from "lucide-vue-next";
import DateFilter from "../../components/DateFilter.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import BookingTimePicker from "./BookingTimePicker.vue";
import BookingOutput from "./BookingOutput.vue";
import BookingOperations from "./BookingOperations.vue";
import BookingQuote from "./BookingQuote.vue";
import BookingSeatingFields from "./BookingSeatingFields.vue";
import { useBookingText } from "./bookingLabels";
import { useBookingEditor } from "./useBookingEditor";
import type { Workspace } from "./useBookings";

const { w } = defineProps<{ w: Workspace }>();
const { t, status } = useBookingText();
const editor = useBookingEditor(w);
const {
  seed,
  form,
  totalPax,
  branches,
  saving,
  error,
  save,
  seated,
  readOnly,
  times,
  closedDate,
  arrivalError,
  estimateDate,
  estimateTime,
  setEstimateTime,
} = editor;
const returnFocus = document.activeElement;
const focusGuest = window.matchMedia("(min-width: 640px)").matches;
const sections = computed(() => [
  {
    value: "seating",
    title: t("Tables", "តុ"),
    icon: LayoutGrid,
  },
  {
    value: "requests",
    title: t("Guest requests & staff notes", "សំណើភ្ញៀវ និងកំណត់សម្គាល់បុគ្គលិក"),
    icon: NotebookPen,
  },
  {
    value: "menu",
    title: t("Menu selections", "មុខម្ហូបដែលបានជ្រើសរើស"),
    icon: Utensils,
  },
]);
const expanded = ref([
  ...(seed.tableId ? ["seating"] : []),
  ...(seed.preference || seed.preferenceText || seed.note || seed.internalNote
    ? ["requests"]
    : []),
  ...(seed.quote?.length ? ["menu"] : []),
]);
const statusOptions = computed(() => [
  { value: "requested", label: status("requested") },
  { value: "confirmed", label: status("confirmed") },
]);
function close() {
  if (saving.value) return;
  w.close();
  nextTick(() => {
    if (returnFocus instanceof HTMLElement && returnFocus.isConnected)
      returnFocus.focus({ preventScroll: true });
  });
}
</script>

<template>
  <ModalPanel
    open
    size="large"
    fit-viewport
    :title="seed.id ? t('Booking', 'ការកក់') : t('New booking', 'បង្កើតការកក់')"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form
      id="booking-editor-form"
      class="booking-editor grid gap-4 pb-1"
      @submit.prevent="save()"
    >
      <BookingOperations v-if="seed.id" :editor="editor" :w="w" />
      <section class="booking-section" aria-labelledby="booking-guest-title">
        <h3 id="booking-guest-title" class="booking-heading">
          <UserRound aria-hidden="true" />{{ t("Guest details", "ព័ត៌មានភ្ញៀវ") }}
        </h3>
        <div class="grid gap-3 sm:grid-cols-2">
          <TextInput
            v-model="form.guestPhone"
            :disabled="readOnly || saving"
            id="booking-guest-phone"
            type="tel"
            :autofocus="focusGuest"
            :required="!seed.id || !!seed.guestPhone"
            autocomplete="tel"
            maxlength="32"
            size="lg"
            variant="outline"
            :label="t('Phone number', 'លេខទូរសព្ទ')"
          />
          <TextInput
            v-model="form.guestName"
            :disabled="readOnly || saving"
            id="booking-guest-name"
            size="lg"
            variant="outline"
            maxlength="100"
            autocomplete="name"
            :label="t('Guest name (optional)', 'ឈ្មោះភ្ញៀវ (មិនចាំបាច់)')"
            :placeholder="t('Full name', 'ឈ្មោះពេញ')"
          />
        </div>
      </section>

      <section class="booking-section" aria-labelledby="booking-visit-title">
        <h3 id="booking-visit-title" class="booking-heading">
          <CalendarClock aria-hidden="true" />{{
            t("Visit details", "ព័ត៌មាននៃការមកដល់")
          }}
        </h3>
        <div class="grid grid-cols-2 items-end gap-3 sm:grid-cols-3">
          <div class="col-span-2 sm:col-span-1">
            <DateFilter
              v-model="form.arrivalDate"
              required
              :disabled="seated || readOnly || saving"
              :label="t('Arrival date', 'ថ្ងៃមកដល់')"
            />
          </div>
          <BookingTimePicker
            id="booking-arrival-time"
            :model-value="form.arrivalTime"
            :options="times"
            :error="arrivalError || undefined"
            :disabled="
              readOnly ||
              saving ||
              seated ||
              closedDate ||
              w.resourcesLoading.value ||
              !form.arrivalDate
            "
            required
            size="lg"
            variant="outline"
            :interval="w.resources.value.slotMinutes || 30"
            :label="t('Arrival time', 'ម៉ោងមកដល់')"
            :placeholder="t('Select time', 'ជ្រើសរើសម៉ោង')"
            @update:model-value="form.arrivalTime = $event.slice(0, 5)"
          />
          <BookingTimePicker
            id="booking-departure-time"
            :model-value="estimateTime"
            :disabled="readOnly || saving"
            size="lg"
            variant="outline"
            :label="t('Estimated departure time', 'ម៉ោងចេញប៉ាន់ស្មាន')"
            :clear-label="
              readOnly
                ? undefined
                : t('Clear departure estimate', 'សម្អាតការប៉ាន់ស្មានម៉ោងចេញ')
            "
            :placeholder="t('Select time', 'ជ្រើសរើសម៉ោង')"
            @update:model-value="setEstimateTime"
          />
          <input type="hidden" name="departureDate" :value="estimateDate" />
        </div>
        <p v-if="!estimateTime" class="m-0 text-sm text-ink-gray-6">
          {{
            t(
              "Without an estimate, assigned tables are held until the next business opening.",
              "បើមិនកំណត់ម៉ោងចេញទេ តុដែលបានកក់នឹងរក្សាទុករហូតដល់ម៉ោងបើកបន្ទាប់។",
            )
          }}
        </p>
        <div class="mt-3 grid grid-cols-2 items-end gap-3 sm:grid-cols-3">
          <TextInput
            v-model.number="form.adults"
            id="booking-adults"
            type="number"
            inputmode="numeric"
            min="0"
            max="1000"
            step="1"
            required
            size="lg"
            variant="outline"
            :disabled="readOnly || saving"
            :label="t('Adults', 'មនុស្សពេញវ័យ')"
          />
          <TextInput
            v-model.number="form.children"
            id="booking-children"
            type="number"
            inputmode="numeric"
            min="0"
            max="1000"
            step="1"
            required
            size="lg"
            variant="outline"
            :disabled="readOnly || saving"
            :label="t('Children', 'កុមារ')"
          />
          <div
            class="col-span-2 flex items-baseline gap-2 rounded bg-surface-gray-2 px-3 py-2 sm:col-span-1"
          >
            <span class="text-sm text-ink-gray-6">{{
              t("Total pax", "ចំនួនភ្ញៀវសរុប")
            }}</span>
            <output
              id="booking-party-size"
              for="booking-adults booking-children"
              class="font-semibold tabular-nums"
              >{{ totalPax }}</output
            >
          </div>
        </div>
        <div class="mt-3 grid gap-3 min-[360px]:grid-cols-2">
          <Select
            v-if="!seed.id && branches.length > 1"
            v-model="form.branchId"
            :disabled="saving"
            size="lg"
            variant="outline"
            :label="t('Branch', 'សាខា')"
            :options="branches"
          />
          <Select
            v-if="!seed.id"
            v-model="form.status"
            :disabled="saving"
            size="lg"
            variant="outline"
            :label="t('Booking status', 'ស្ថានភាពកក់')"
            :options="statusOptions"
          >
            <template #item-prefix="{ item }">
              <span
                aria-hidden="true"
                class="h-2 w-2 rounded-full"
                :class="
                  item.value === 'requested'
                    ? 'bg-surface-blue-6'
                    : 'bg-surface-green-3'
                "
              />
            </template>
          </Select>
        </div>
      </section>

      <Accordion
        v-model="expanded"
        type="multiple"
        :items="sections"
        class="booking-extras rounded-6 border border-outline-gray-2 px-3"
      >
        <template #item-content="{ item }">
          <BookingSeatingFields
            v-if="item.value === 'seating'"
            :editor="editor"
          />
          <div
            v-else-if="item.value === 'requests'"
            class="grid gap-3 pb-1 sm:grid-cols-2"
          >
            <Select
              v-model="form.preference"
              :disabled="readOnly || saving"
              size="lg"
              variant="outline"
              :label="t('Guest preference', 'ចំណូលចិត្តភ្ញៀវ')"
              :options="[
                { value: '', label: t('No preference', 'មិនមានចំណូលចិត្ត') },
                { value: 'indoor', label: t('Indoor', 'ខាងក្នុង') },
                { value: 'outdoor', label: t('Outdoor', 'ខាងក្រៅ') },
                { value: 'private-room', label: t('Private room', 'បន្ទប់ឯកជន') },
              ]"
            />
            <TextInput
              v-model="form.preferenceText"
              :disabled="readOnly || saving"
              size="lg"
              variant="outline"
              maxlength="500"
              :label="t('Preference details', 'ព័ត៌មានចំណូលចិត្តបន្ថែម')"
            />
            <Textarea
              v-model="form.note"
              :disabled="readOnly || saving"
              variant="outline"
              maxlength="2000"
              :label="t('Special requests', 'សំណើពិសេស')"
            />
            <Textarea
              v-model="form.internalNote"
              :disabled="readOnly || saving"
              variant="outline"
              maxlength="2000"
              :label="t('Internal staff note', 'កំណត់សម្គាល់សម្រាប់បុគ្គលិក')"
            />
          </div>
          <LoadingText
            v-else-if="w.resourcesLoading.value"
            :text="t('Loading menus…', 'កំពុងផ្ទុកម៉ឺនុយ…')"
          />
          <BookingQuote
            v-else
            :key="form.branchId"
            v-model="form.quote"
            :catalog="w.resources.value.catalog"
            :disabled="readOnly || saving"
          />
        </template>
      </Accordion>
    </form>
    <template #footer>
      <div class="grid gap-3 border-t border-outline-gray-1 pt-4">
        <Alert
          v-if="error || w.error.value"
          theme="red"
          role="alert"
          :title="error || w.error.value"
        />
        <div class="flex flex-wrap items-center justify-end gap-2">
          <BookingOutput
            v-if="seed.id"
            :booking="seed"
            :timezone="w.timezone.value"
            :can-share="!!seed.branchId && w.canEditBranch(seed.branchId)"
            :disabled="saving"
          />
          <Button
            v-if="editor.stale.value && seed.id"
            size="lg"
            variant="outline"
            :label="t('Review latest booking', 'ពិនិត្យការកក់ចុងក្រោយ')"
            @click="editor.reload"
          />
          <Button
            size="lg"
            :disabled="saving"
            :label="seed.id ? t('Close', 'បិទ') : t('Cancel', 'បោះបង់')"
            @click="close"
          />
          <Button
            v-if="!readOnly"
            form="booking-editor-form"
            type="submit"
            size="lg"
            variant="solid"
            :loading="saving"
            :disabled="
              editor.stale.value || w.resourcesLoading.value || !!arrivalError
            "
            :label="
              seed.id
                ? t('Save changes', 'រក្សាទុកការកែប្រែ')
                : t('Create booking', 'បង្កើតការកក់')
            "
          />
        </div>
      </div>
    </template>
  </ModalPanel>
</template>

<style scoped>
.booking-section {
  @apply rounded-6 border border-outline-gray-2 p-4;
}
.booking-heading {
  @apply mb-3 flex items-center gap-2 text-lg-semibold text-ink-gray-9;
}
.booking-heading svg {
  @apply size-5 text-ink-gray-6;
}
:global(.admin-modal-body:has(> .booking-editor)) {
  max-height: none;
}
@media (min-width: 640px) {
  :global([role="dialog"]:has(.booking-editor)) {
    max-width: 46rem;
  }
}
</style>
