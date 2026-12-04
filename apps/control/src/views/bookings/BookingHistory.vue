<script setup lang="ts">
import { useBookingColors } from "./useBookingColors";
import { ref, watch } from "vue";
import { Alert, Badge, Button, LoadingText } from "frappe-ui";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../utils/salesTable";
import ModalPanel from "../../components/ModalPanel.vue";
import DisclosureSection from "../../components/DisclosureSection.vue";
import type { HostStatus, QuoteLine } from "../../../../../shared/bookingHost";
import {
  formatQuoteMoney,
  quoteAmounts,
} from "../../../../../shared/bookingQuote";
import { useBookingText } from "./bookingLabels";
import type { Change, Workspace } from "./useBookings";

const { bookingStatusThemes } = useBookingColors();
const { w, id } = defineProps<{ w: Workspace; id: string }>();
const emit = defineEmits<{ close: [] }>();
const { t, status, errorMessage } = useBookingText();
const tableName = (id: string) =>
  w.resources.value.tables.find((table) => table.id === id)?.label || id;
const local = (at: string | null) => formatSaleTimestamp(at, w.timezone.value);
const changes = ref<Change[]>([]);
const busy = ref(true),
  error = ref(""),
  retry = ref(0);
watch(
  [() => id, retry],
  async (_, __, cleanup) => {
    let current = true;
    cleanup(() => {
      current = false;
    });
    busy.value = true;
    error.value = "";
    try {
      const result = await w.readBooking(id);
      if (current) changes.value = result.history;
    } catch (e) {
      if (current) error.value = errorMessage(e);
    } finally {
      if (current) busy.value = false;
    }
  },
  { immediate: true },
);
const fields: Record<string, [string, string]> = {
  id: ["Booking", "ការកក់"],
  branch_id: ["Branch", "សាខា"],
  arrival_date: ["Arrival date", "ថ្ងៃមកដល់"],
  arrival_time: ["Arrival time", "ម៉ោងមកដល់"],
  adults: ["Adults", "មនុស្សពេញវ័យ"],
  children: ["Children", "កុមារ"],
  pax: ["Guests", "ចំនួនភ្ញៀវ"],
  guest_name: ["Guest name", "ឈ្មោះភ្ញៀវ"],
  guest_phone: ["Phone", "លេខទូរសព្ទ"],
  note: ["Special requests", "សំណើពិសេស"],
  internal_note: ["Internal note", "កំណត់សម្គាល់ផ្ទៃក្នុង"],
  preference: ["Guest preference", "ចំណូលចិត្តភ្ញៀវ"],
  preference_text: ["Preference details", "ព័ត៌មានបន្ថែម"],
  status: ["Status", "ស្ថានភាព"],
  table_id: ["Primary table", "តុចម្បង"],
  extra_tables_json: ["Extra tables", "តុបន្ថែម"],
  quote_json: ["Quoted products", "ផលិតផលដែលបានស្នើ"],
  estimate_at: ["Estimated checkout", "ម៉ោងចេញប៉ាន់ស្មាន"],
  release_at: ["Table release", "ពេលទំនេរតុ"],
  checked_in_at: ["Check-in", "ពេលចូលអង្គុយ"],
  checked_out_at: ["Checkout", "ពេលចាកចេញ"],
  sale_id: ["POS sale", "វិក្កយបត្រ POS"],
  checkin_key: ["POS check-in", "ការចូលអង្គុយតាម POS"],
};
function historyValue(key: string, value: string | number | null) {
  if (value == null || value === "") return "—";
  const text = String(value);
  if (key === "checkin_key") return t("Started", "ចាប់ផ្ដើម");
  if (key === "status") return status(text as HostStatus);
  if (key === "branch_id")
    return w.branches.value.find((branch) => branch.id === text)?.name || text;
  if (key === "table_id") return tableName(text);
  if (key === "extra_tables_json")
    return (JSON.parse(text) as string[]).map(tableName).join(" + ") || "—";
  if (key === "quote_json")
    return (
      (JSON.parse(text) as QuoteLine[])
        .map((line) =>
          [
            line.menuName,
            line.productName,
            line.portionName,
            "× " + line.quantity,
            line.currency +
              " " +
              line.unitPrice / (line.currency === "KHR" ? 1 : 100),
            ...(line.modifiers || []).map((m) => m.name),
            line.isFree ? t("Free item", "ឥតគិតថ្លៃ") : "",
            line.priceOverride != null
              ? t("Base price", "តម្លៃដើម") +
                " " +
                line.priceOverride / (line.currency === "KHR" ? 1 : 100)
              : "",
            line.discountBps || line.discountMinor
              ? t("Discount", "បញ្ចុះតម្លៃ") +
                " " +
                (line.discountBps
                  ? line.discountBps / 100 + "%"
                  : formatQuoteMoney(line.discountMinor!, line.currency)) +
                " · " +
                t("Total", "សរុប") +
                " " +
                formatQuoteMoney(quoteAmounts(line)?.total ?? 0, line.currency)
              : "",
            line.note,
          ]
            .filter(Boolean)
            .join(" · "),
        )
        .join("; ") || "—"
    );
  if (key === "arrival_date") return formatBusinessDate(text);
  if (key.endsWith("_at")) return local(text);
  return text;
}
function diff(change: Change) {
  const before = JSON.parse(change.beforeJson || "{}"),
    after = JSON.parse(change.afterJson);
  return Object.keys(fields)
    .filter(
      (k) =>
        before[k] !== after[k] &&
        (change.beforeJson || (after[k] && after[k] !== "[]")),
    )
    .map((k) => ({
      key: k,
      label: t(...fields[k]),
      oldTheme:
        k === "status"
          ? bookingStatusThemes.value[before[k] as HostStatus]
          : undefined,
      nextTheme:
        k === "status"
          ? bookingStatusThemes.value[after[k] as HostStatus]
          : undefined,
      old: historyValue(k, before[k]),
      next: historyValue(k, after[k]),
    }));
}
</script>

<template>
  <ModalPanel
    open
    fit-viewport
    :title="t('Change history', 'ប្រវត្តិកែប្រែ')"
    @close="emit('close')"
  >
    <LoadingText v-if="busy" :text="t('Loading history…', 'កំពុងផ្ទុកប្រវត្តិ…')" />
    <div v-else-if="error" role="alert">
      <Alert theme="red" :title="error" /><Button
        :label="t('Try again', 'ព្យាយាមម្ដងទៀត')"
        @click="retry++"
      />
    </div>
    <p v-else-if="!changes.length">
      {{ t("No changes recorded.", "មិនមានប្រវត្តិកែប្រែ។") }}
    </p>
    <DisclosureSection
      v-for="change in changes"
      :key="change.id"
      icon="lucide-history"
      :title="
        [local(change.at), change.actor, change.source]
          .filter(Boolean)
          .join(' · ')
      "
    >
      <dl class="grid gap-2">
        <div
          v-for="item in diff(change)"
          :key="item.key"
          class="grid gap-1 break-words sm:grid-cols-[10rem_1fr]"
        >
          <dt class="font-medium">{{ item.label }}</dt>
          <dd class="m-0 whitespace-pre-line">
            <template v-if="change.beforeJson">
              <Badge
                v-if="item.oldTheme"
                :theme="item.oldTheme"
                :label="item.old"
              />
              <span v-else class="text-ink-gray-5">{{ item.old }}</span> →
            </template>
            <Badge
              v-if="item.nextTheme"
              :theme="item.nextTheme"
              :label="item.next"
            />
            <template v-else>{{ item.next }}</template>
          </dd>
        </div>
      </dl>
    </DisclosureSection>
  </ModalPanel>
</template>

<style scoped>
.booking-history :deep([data-slot="trigger"]) {
  min-width: 0;
}
</style>
