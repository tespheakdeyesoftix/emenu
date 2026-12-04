<script setup lang="ts">
import ResponsiveActionButton from "../../../components/ResponsiveActionButton.vue";
import { Alert, Badge, Button, LoadingText } from "frappe-ui";
import ModalPanel from "../../../components/ModalPanel.vue";
import DisclosureSection from "../../../components/DisclosureSection.vue";
import type { SaleBookingState } from "../composables/useSaleBooking";
defineProps<{ b: SaleBookingState }>();
</script>
<template>
  <ModalPanel
    :open="b.open.value"
    :title="b.t('Booking details', 'ព័ត៌មានលម្អិតការកក់')"
    size="large"
    mobile-fullscreen
    @close="b.close"
  >
    <div :aria-busy="b.loading.value" class="space-y-4">
      <LoadingText
        v-if="b.loading.value"
        :text="b.t('Loading booking…', 'កំពុងផ្ទុកការកក់…')"
      />
      <Alert
        v-else-if="b.error.value"
        theme="red"
        :title="b.error.value"
        :primary-action="{
          label: b.t('Try again', 'ព្យាយាមម្ដងទៀត'),
          onClick: b.load,
        }"
      />
      <template v-else-if="b.booking.value">
        <section
          class="rounded-xl border border-outline-gray-1 bg-surface-gray-1 p-4"
        >
          <div class="flex flex-wrap items-center justify-between gap-2">
            <span class="break-all font-mono text-base-semibold">{{
              b.booking.value.id
            }}</span
            ><Badge :theme="b.statusTheme.value" :label="b.statusLabel.value" />
          </div>
          <dl
            class="mb-0 mt-4 grid grid-cols-1 gap-4 border-t border-outline-gray-1 pt-4 sm:grid-cols-2"
          >
            <div
              v-for="field in b.fields.value"
              :key="field.label"
              class="min-w-0"
            >
              <dt class="text-sm text-ink-gray-5">{{ field.label }}</dt>
              <dd class="m-0 mt-1 break-words text-base-medium">
                {{ field.value }}
              </dd>
            </div>
          </dl>
        </section>
        <section
          v-if="b.notes.value.length"
          class="space-y-4 rounded-xl border border-outline-gray-1 p-4"
        >
          <div v-for="row in b.notes.value" :key="row.label">
            <h3 class="m-0 text-sm font-semibold">{{ row.label }}</h3>
            <p
              class="mb-0 mt-1 whitespace-pre-wrap break-words text-sm text-ink-gray-6"
            >
              {{ row.value }}
            </p>
          </div>
        </section>
        <section
          v-if="b.quote.value.length"
          class="rounded-xl border border-outline-gray-1 p-4"
        >
          <h3 class="m-0 mb-3 text-base-semibold">
            {{ b.t("Menu selections", "មុខម្ហូបដែលបានជ្រើសរើស") }}
          </h3>
          <article
            v-for="(line, index) in b.quote.value"
            :key="index"
            class="border-b border-outline-gray-1 py-3 first:pt-0 last:border-0 last:pb-0"
          >
            <div class="flex items-start justify-between gap-3">
              <span class="min-w-0 break-words font-medium">{{
                line.name
              }}</span
              ><span class="shrink-0 tabular-nums">{{ line.total }}</span>
            </div>
            <p class="mb-0 mt-1 text-sm text-ink-gray-6">{{ line.detail }}</p>
            <p v-if="line.modifiers" class="mb-0 mt-1 text-sm text-ink-gray-5">
              {{ line.modifiers }}
            </p>
            <p
              v-if="line.note"
              class="mb-0 mt-1 whitespace-pre-wrap break-words text-sm text-ink-gray-5"
            >
              {{ line.note }}
            </p>
          </article>
        </section>
        <DisclosureSection
          :title="b.t('Record details', 'ព័ត៌មានកំណត់ត្រា')"
          class="rounded-xl border border-outline-gray-1 p-4"
        >
          <dl class="grid gap-3 sm:grid-cols-2">
            <div v-for="field in b.recordFields.value" :key="field.label">
              <dt class="text-sm text-ink-gray-5">{{ field.label }}</dt>
              <dd class="m-0 mt-1 text-sm">{{ field.value }}</dd>
            </div>
          </dl>
          <p
            v-if="b.booking.value.termsText"
            class="mb-0 mt-3 whitespace-pre-wrap break-words text-sm text-ink-gray-6"
          >
            {{ b.booking.value.termsText }}
          </p>
        </DisclosureSection>
      </template>
    </div>
    <template #footer
      ><div class="flex justify-end gap-2">
        <ResponsiveActionButton
          v-if="b.booking.value"
          variant="subtle"
          :disabled="b.loading.value" icon="lucide-refresh-cw" :label="b.t('Refresh', 'ផ្ទុកឡើងវិញ')" @click="b.load" /><Button variant="solid" @click="b.close">{{
          b.t("Close", "បិទ")
        }}</Button>
      </div></template
    >
  </ModalPanel>
</template>
