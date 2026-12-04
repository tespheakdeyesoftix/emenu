<script setup lang="ts">
import { computed } from "vue";
import {
  Alert,
  Badge,
  Button,
  DatePicker,
  LoadingText,
  TextInput,
  Textarea,
} from "frappe-ui";
import { formatBusinessDate } from "../../utils/salesTable";
import BookingColorFields from "./BookingColorFields.vue";
import { useBookingText } from "./bookingLabels";
import { useBookingSettings } from "./useBookingSettings";
import type { Workspace } from "./useBookings";
const { w } = defineProps<{ w: Workspace }>();
const { t } = useBookingText();
const {
  draft,
  colors,
  dates,
  busy,
  error,
  saved,
  stale,
  writable,
  dirty,
  load,
  save,
  addDate,
} = useBookingSettings(w);
const fields = computed(
  () =>
    [
      {
        key: "slotMinutes",
        label: t("Time slot interval (minutes)", "ចន្លោះពេលកក់ (នាទី)"),
        min: 5,
        max: 240,
      },
      {
        key: "noticeMinutes",
        label: t("Minimum notice (minutes)", "រយៈពេលជូនដំណឹងមុន (នាទី)"),
        min: 0,
        max: 525600,
      },
      {
        key: "advanceDays",
        label: t("Advance booking limit (days)", "ចំនួនថ្ងៃដែលអាចកក់មុន"),
        min: 0,
        max: 365,
      },
      {
        key: "minPax",
        label: t("Minimum guests", "ចំនួនភ្ញៀវអប្បបរមា"),
        min: 1,
        max: 1000,
      },
      {
        key: "maxPax",
        label: t("Maximum guests", "ចំនួនភ្ញៀវអតិបរមា"),
        min: Number(draft.value?.minPax) || 1,
        max: 1000,
      },
    ] as const,
);
const days = computed(() => [
  t("Sun", "អាទិត្យ"),
  t("Mon", "ចន្ទ"),
  t("Tue", "អង្គារ"),
  t("Wed", "ពុធ"),
  t("Thu", "ព្រហស្បតិ៍"),
  t("Fri", "សុក្រ"),
  t("Sat", "សៅរ៍"),
]);
</script>
<template>
  <div class="booking-settings grid min-w-0 gap-4">
    <Alert v-if="error" theme="red" :title="error" />
    <Button
      v-if="error && (!draft || stale)"
      class="justify-self-start"
      :label="t('Reload settings', 'ផ្ទុកការកំណត់ឡើងវិញ')"
      @click="load"
    />
    <LoadingText
      v-if="!draft && busy"
      :text="t('Loading booking settings…', 'កំពុងផ្ទុកការកំណត់ការកក់…')"
    />
    <form v-if="draft" class="grid gap-4" @submit.prevent="save">
      <section class="settings-card">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2>{{ t("Booking availability", "ការទទួលការកក់") }}</h2>
          <Badge
            :theme="draft.publication.effective ? 'green' : 'gray'"
            :label="
              draft.publication.effective
                ? t('Enabled', 'បើក')
                : t('Disabled', 'បិទ')
            "
          />
        </div>
        <p>
          {{
            t(
              "Super Control manages the plan, business and branch switches, staff access, and Telegram routing.",
              "Super Control គ្រប់គ្រងគម្រោង ការបើកការកក់តាមអាជីវកម្ម និងសាខា សិទ្ធិបុគ្គលិក និង Telegram។",
            )
          }}
        </p>
        <dl class="grid gap-4 sm:grid-cols-3">
          <div>
            <dt>{{ t("Subscription plan", "គម្រោងជាវ") }}</dt>
            <dd>
              {{ draft.publication.planName || "—" }} ·
              {{
                draft.publication.planIncluded
                  ? t("Booking included", "រួមបញ្ចូលការកក់")
                  : t("Booking excluded", "មិនរួមបញ្ចូលការកក់")
              }}
            </dd>
          </div>
          <div>
            <dt>{{ t("Business booking switch", "ការកក់សម្រាប់អាជីវកម្ម") }}</dt>
            <dd>
              {{ draft.publication.enabled ? t("On", "បើក") : t("Off", "បិទ") }}
            </dd>
          </div>
          <div>
            <dt>{{ t("Guest booking terms", "លក្ខខណ្ឌកក់សម្រាប់ភ្ញៀវ") }}</dt>
            <dd>
              {{
                draft.publication.termsPublished
                  ? t("Published", "បានចេញផ្សាយ")
                  : t("Both languages required", "ត្រូវការទាំងពីរភាសា")
              }}
            </dd>
          </div>
        </dl>
      </section>
      <BookingColorFields v-model="colors" :disabled="!writable" />
      <section class="settings-card">
        <h2>{{ t("Guest booking rules", "ច្បាប់កក់សម្រាប់ភ្ញៀវ") }}</h2>
        <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
          <TextInput
            v-for="f in fields"
            :key="f.key"
            v-model="draft[f.key]"
            type="number"
            variant="outline"
            :label="f.label"
            :min="f.min"
            :max="f.max"
            step="1"
            required
            :disabled="!writable"
          />
        </div>
        <h3>{{ t("Opening hours", "ម៉ោងបើក") }} · {{ draft.timezone }}</h3>
        <p>
          {{
            t(
              "Arrival slots follow the opening hours saved in Business Information.",
              "ម៉ោងកក់យោងតាមម៉ោងបើកដែលរក្សាទុកក្នុងព័ត៌មានអាជីវកម្ម។",
            )
          }}
        </p>
        <div class="flex flex-wrap gap-2">
          <Badge
            v-for="d in draft.hours"
            :key="d.day"
            :label="
              days[d.day] +
              ' · ' +
              (d.enabled && d.open !== d.close
                ? d.open + '–' + d.close
                : t('Closed', 'បិទ'))
            "
          />
        </div>
        <div v-if="!draft.hours.length" class="text-sm">
          {{ t("No opening hours configured.", "មិនទាន់បានកំណត់ម៉ោងបើក។") }}
        </div>
        <div class="grid gap-3 md:grid-cols-2">
          <Textarea
            v-model="draft.termsKm"
            variant="outline"
            :rows="4"
            maxlength="10000"
            :disabled="!writable"
            :label="t('Booking terms in Khmer', 'លក្ខខណ្ឌកក់ជាភាសាខ្មែរ')"
          />
          <Textarea
            v-model="draft.termsEn"
            variant="outline"
            :rows="4"
            maxlength="10000"
            :disabled="!writable"
            :label="t('Booking terms in English', 'លក្ខខណ្ឌកក់ជាភាសាអង់គ្លេស')"
          />
        </div>
      </section>
      <section class="settings-card">
        <h2>{{ t("Branches and blocked dates", "សាខា និងថ្ងៃផ្អាកការកក់") }}</h2>
        <div
          v-for="b in draft.branches"
          :key="b.id"
          class="grid gap-2 border-t border-outline-gray-1 pt-3"
        >
          <div class="flex flex-wrap items-center gap-2">
            <h3>{{ b.name }}</h3>
            <Badge
              :theme="b.enabled && b.active ? 'green' : 'gray'"
              :label="
                b.enabled && b.active
                  ? t('Accepts bookings', 'ទទួលការកក់')
                  : t('Bookings off', 'បិទការកក់')
              "
            />
            <Badge
              :label="
                b.telegram
                  ? t('Telegram configured', 'បានកំណត់ Telegram')
                  : t('Telegram off', 'បិទ Telegram')
              "
            />
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <DatePicker
              v-model="dates[b.id]"
              :open-on-focus="false"
              format="DD/MM/YYYY"
              variant="outline"
              :disabled="!writable"
              :placeholder="t('Select blocked date', 'ជ្រើសថ្ងៃផ្អាក')"
            />
            <Button
              type="button"
              variant="outline"
              icon-left="lucide-plus"
              :label="t('Block date', 'ផ្អាកថ្ងៃនេះ')"
              :disabled="
                !writable ||
                !dates[b.id] ||
                b.blockedDates.includes(dates[b.id])
              "
              @click="addDate(b)"
            />
          </div>
          <div v-if="b.blockedDates.length" class="flex flex-wrap gap-2">
            <Button
              v-for="d in b.blockedDates"
              :key="d"
              type="button"
              icon-right="lucide-x"
              :label="formatBusinessDate(d)"
              :aria-label="
                t('Unblock', 'ដោះការផ្អាក') + ' ' + formatBusinessDate(d)
              "
              :disabled="!writable"
              @click="
                b.blockedDates = b.blockedDates.filter((date) => date !== d)
              "
            />
          </div>
        </div>
      </section>
      <div
        class="sticky bottom-0 z-10 flex flex-wrap items-center justify-end gap-3 rounded-6 border border-outline-gray-2 bg-surface-base px-4 py-3"
      >
        <span role="status" class="text-sm text-ink-gray-6">{{
          dirty
            ? t("Unsaved changes", "មិនទាន់រក្សាទុក")
            : saved
              ? t("Settings saved", "បានរក្សាទុកការកំណត់")
              : !draft.canEdit
                ? t("Read-only", "អានតែប៉ុណ្ណោះ")
                : ""
        }}</span>
        <Button
          type="submit"
          variant="solid"
          theme="blue"
          :label="t('Save settings', 'រក្សាទុកការកំណត់')"
          :loading="busy"
          :disabled="!dirty || !writable"
        />
      </div>
    </form>
  </div>
</template>
<style scoped>
.booking-settings :deep(.settings-card) {
  @apply grid gap-3 rounded-6 border border-outline-gray-2 bg-surface-base p-4 sm:p-5;
}
.booking-settings :deep(h2) {
  @apply m-0 text-lg-semibold text-ink-gray-9;
}
.booking-settings :deep(h3) {
  @apply m-0 text-sm-semibold text-ink-gray-8;
}
.booking-settings p,
.booking-settings dt {
  @apply m-0 text-sm text-ink-gray-6;
}
.booking-settings dd {
  @apply m-0 text-sm-medium text-ink-gray-9;
}
</style>
