<script setup lang="ts">
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../../composables/useWorkspacePageActions";
import { Alert, Button, LoadingText, Select } from "frappe-ui";
import { computed, defineAsyncComponent, ref } from "vue";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import BookingFilterSheet from "./BookingFilterSheet.vue";
import BookingSettings from "./BookingSettings.vue";
import BookingEditor from "./BookingEditor.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import BookingList from "./BookingList.vue";
import BookingCalendar from "./BookingCalendar.vue";
import BookingOverview from "./BookingOverview.vue";
import BookingSummary from "./BookingSummary.vue";
import BookingTables from "./BookingTables.vue";
import { bookingPages, useBookingText } from "./bookingLabels";
import { useBookings } from "./useBookings";
const ComSaleDetail = defineAsyncComponent(
  () => import("../sales/component/ComSaleDetail.vue"),
);
const w = useBookings(),
  { t } = useBookingText();
const title = computed(() => {
  const p = bookingPages.find((p) => p.id === w.page.value)!;
  return t(p.en, p.km);
});
const draftBranch = ref("");
const listVisible = computed(() => w.page.value === "list");
const branchBoard = computed(
  () =>
    w.page.value === "tables" ||
    (w.page.value === "calendar" && w.tab.value === "timeline"),
);
const newBookingIssue = computed(() =>
  branchBoard.value ? w.tableCreationIssue.value : w.creationIssue.value,
);
function createBooking() {
  if (newBookingIssue.value) return;
  const arrivalDate =
    w.page.value === "tables"
      ? w.planDate.value
      : w.page.value === "calendar" && w.tab.value === "timeline"
        ? w.date.value || w.today.value
        : w.today.value;
  w.edit({
    arrivalDate,
    ...(branchBoard.value ? { branchId: w.branch.value } : {}),
  });
}
useWorkspacePageActions("bookings", { "new-booking": () => {
  if (!w.canManage.value || newBookingIssue.value) return false;
  createBooking();
} }, () => !w.busy.value);
</script>
<template>
  <PageHeader v-if="w.page.value !== 'reports'" :title="title">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('Refresh', 'ផ្ទុកឡើងវិញ')"
      v-if="listVisible"
      variant="subtle"
      size="lg"
      :loading="w.busy.value"
      @click="w.version.value++"
    />
    <PageCreateActions
      v-if="w.page.value !== 'settings'"
      :actions="[{ label: t('New Booking', 'បង្កើតការកក់'), disabled: !!newBookingIssue, help: newBookingIssue || undefined, dialog: true, onClick: createBooking }]"
    />
    <Button
      v-if="!listVisible && w.page.value !== 'settings'"
      variant="outline"
      icon="lucide-refresh-cw"
      :aria-label="t('Refresh', 'ផ្ទុកឡើងវិញ')"
      @click="w.version.value++"
    />
  </PageHeader>
  <BookingSummary v-if="w.page.value === 'reports'" :w="w" />
  <BookingSettings v-else-if="w.page.value === 'settings'" :w="w" />
  <BookingList v-else-if="listVisible" :w="w" />
  <section
    v-else
    class="grid min-w-0 grid-cols-1 gap-4"
    :class="{
      'rounded-6 border border-outline-gray-1 bg-surface-base p-4 sm:p-6':
        w.page.value !== 'tables' && w.page.value !== 'calendar',
    }"
  >
    <Alert
      v-if="w.error.value"
      theme="red"
      :title="w.error.value"
    /><LoadingText
      v-if="
        w.busy.value && w.page.value !== 'tables' && w.page.value !== 'calendar'
      "
      :text="t('Loading bookings…', 'កំពុងផ្ទុកការកក់…')"
    />
    <Alert
      v-if="w.records.value.some(b => b.tableConflict)"
      theme="amber"
      :title="
        t(
          'Overlapping table assignments need review. Open the affected bookings in the list or timeline.',
          'សូមពិនិត្យការកក់តុដែលត្រួតគ្នា។',
        )
      "
    />
    <BookingFilterSheet
      v-if="
        w.page.value === 'overview' &&
        w.mobile.value &&
        w.branches.value.length > 1
      "
      mobile
      class="justify-self-start"
      :title="t('Overview filters', 'តម្រងទិដ្ឋភាពទូទៅ')"
      :count="Number(!!w.filters.branchId)"
      @show="draftBranch = w.filters.branchId"
      @apply="w.filters.branchId = draftBranch"
    >
      <Select
        v-model="draftBranch"
        size="lg"
        :label="t('Branch', 'សាខា')"
        :options="[
          { value: '', label: t('All branches', 'គ្រប់សាខា') },
          ...w.branches.value.map((b) => ({ value: b.id, label: b.name })),
        ]"
      />
    </BookingFilterSheet>
    <Select
      v-if="
        !w.mobile.value &&
        w.page.value !== 'tables' &&
        w.page.value !== 'calendar' &&
        w.branches.value.length > 1
      "
      class="max-w-xs"
      :model-value="w.filters.branchId"
      :label="t('Branch', 'សាខា')"
      :options="[
        { value: '', label: t('All branches', 'គ្រប់សាខា') },
        ...w.branches.value.map((b) => ({ value: b.id, label: b.name })),
      ]"
      @update:model-value="(v) => (w.filters.branchId = String(v))"
    />
    <BookingOverview v-if="w.page.value === 'overview'" :w="w" />
    <BookingCalendar
      v-else-if="w.page.value === 'calendar'"
      :w="w"
    /><BookingTables v-else :w="w" />
  </section>
  <ModalPanel
    v-if="w.selected.value && !w.editor.value"
    open
    :title="t('Booking', 'ការកក់')"
    @close="w.close"
  >
    <Alert
      v-if="w.recordError.value"
      theme="red"
      :title="w.recordError.value"
    />
    <LoadingText v-else :text="t('Loading booking…', 'កំពុងផ្ទុកការកក់…')" />
    <template v-if="w.recordError.value" #footer>
      <Button
        :label="t('Try again', 'ព្យាយាមម្ដងទៀត')"
        @click="w.retryRecord.value++"
      />
    </template>
  </ModalPanel>
  <BookingEditor v-if="w.editor.value" :w="w" />
  <ComSaleDetail
    v-if="w.saleId.value"
    :sale-id="w.saleId.value"
    @close="w.saleId.value = ''"
    @select="w.openBill"
  />
</template>
