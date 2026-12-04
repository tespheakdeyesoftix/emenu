<template>
  <ModalPanel
    :open="open"
    :title="title"
    size="large"
    mobile-fullscreen
    @close="$emit('close')"
  >
    <div class="space-y-5" :aria-busy="loading">
      <div v-if="loading" role="status" class="space-y-5 py-2">
        <LoadingText :text="t('common.loading')" />
        <div
          v-for="index in 3"
          :key="index"
          class="h-24 animate-pulse rounded-xl bg-surface-gray-2"
          aria-hidden="true"
        />
      </div>
      <div v-else-if="error" class="py-8">
        <Alert theme="red" :title="error" />
        <Button variant="subtle" class="mt-4" @click="load">{{
          t("common.tryAgain")
        }}</Button>
      </div>
      <template v-else-if="detail && record">
        <section
          class="rounded-2xl border border-outline-gray-1 bg-surface-gray-1 p-4 sm:p-5"
        >
          <div class="flex flex-wrap items-start justify-between gap-3">
            <h3
              class="m-0 min-w-0 break-words text-xl font-semibold text-ink-gray-9"
              :title="fullReference(record)"
            >
              {{ reference(record) }}
            </h3>
            <Badge
              :theme="record.closed_at ? 'gray' : 'green'"
              :label="
                t(record.closed_at ? 'operations.closed' : 'operations.open')
              "
            />
          </div>
          <dl
            class="mb-0 mt-5 grid grid-cols-2 gap-x-4 gap-y-4 border-t border-outline-gray-1 pt-4 sm:grid-cols-3"
          >
            <div v-for="item in infoRows" :key="item.label" class="min-w-0">
              <dt class="text-sm text-ink-gray-5">{{ item.label }}</dt>
              <dd class="m-0 mt-1 break-words text-base-medium text-ink-gray-8">
                {{ item.value }}
              </dd>
            </div>
          </dl>
          <div
            v-if="record.working_day_id"
            class="mt-4 border-t border-outline-gray-1 pt-3"
          >
            <p class="mb-2 mt-0 text-sm text-ink-gray-5">
              {{ t("sales.columns.workingDay") }}
            </p>
            <Button
              v-if="canViewDays"
              variant="subtle"
              :label="
                reference({
                  id: record.working_day_id,
                  document_number: record.working_day_number,
                })
              "
              @click="$emit('select-day', record.working_day_id)"
            />
            <span v-else class="break-all text-base-medium">{{
              reference({
                id: record.working_day_id,
                document_number: record.working_day_number,
              })
            }}</span>
          </div>
          <div
            v-if="record.note"
            class="mt-4 border-t border-outline-gray-1 pt-4"
          >
            <p class="mb-2 mt-0 text-sm text-ink-gray-5">
              {{ t("sales.columns.note") }}
            </p>
            <p
              class="m-0 whitespace-pre-wrap break-words text-base text-ink-gray-8"
            >
              {{ record.note }}
            </p>
          </div>
        </section>
        <section>
          <h3 class="mb-3 mt-0 text-lg-semibold text-ink-gray-9">
            {{ t("operations.salesSummary") }}
          </h3>
          <div
            v-if="salesCards.length"
            class="grid gap-4"
            :class="{ 'sm:grid-cols-2': salesCards.length > 1 }"
          >
            <div
              v-for="card in salesCards"
              :key="card.key"
              class="rounded-xl border border-outline-gray-1 p-4"
            >
              <p class="m-0 text-sm text-ink-gray-5">
                {{ t("operations.netSales") }} · {{ card.currency }}
              </p>
              <p
                class="mb-4 mt-1 text-2xl font-semibold tabular-nums text-ink-gray-9"
              >
                {{ card.amount }}
              </p>
              <dl
                class="m-0 grid gap-x-6 gap-y-2"
                :class="{ 'sm:grid-cols-2': salesCards.length === 1 }"
              >
                <div
                  v-for="item in card.rows"
                  :key="item.label"
                  class="flex justify-between gap-3 text-sm"
                >
                  <dt class="text-ink-gray-5">{{ item.label }}</dt>
                  <dd class="m-0 text-right tabular-nums text-ink-gray-8">
                    {{ item.value }}
                  </dd>
                </div>
              </dl>
            </div>
          </div>
          <p
            v-else
            class="m-0 rounded-xl bg-surface-gray-1 p-4 text-sm text-ink-gray-5"
          >
            {{ t("operations.noSales") }}
          </p>
        </section>
        <section v-if="detail.summary.payments.length">
          <h3 class="mb-3 mt-0 text-lg-semibold text-ink-gray-9">
            {{ t("saleDetail.payments") }}
          </h3>
          <div class="operation-table">
            <table class="mobile-record-table">
              <thead>
                <tr>
                  <th scope="col">{{ t("operations.paymentType") }}</th>
                  <th scope="col" class="amount">
                    {{ t("operations.netPayments") }}
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr
                  v-for="payment in detail.summary.payments"
                  :key="payment.payment_type_id + ':' + payment.currency"
                >
                  <td :data-label="t('operations.paymentType')">
                    {{ payment.payment_type_name }}
                    <span class="text-ink-gray-5"
                      >· {{ payment.currency }}</span
                    >
                  </td>
                  <td :data-label="t('operations.netPayments')" class="amount">
                    {{ money(payment.amount_minor, payment.currency) }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
        <section v-if="isDay">
          <h3 class="mb-3 mt-0 text-lg-semibold text-ink-gray-9">
            {{ t("nav.cashierShifts") }}
            <span class="text-ink-gray-5"
              >({{ detail.summary.shifts.length }})</span
            >
          </h3>
          <div v-if="detail.summary.shifts.length" class="operation-table">
            <table class="mobile-record-table min-w-[640px]">
              <thead>
                <tr>
                  <th scope="col">{{ t("operations.reference") }}</th>
                  <th scope="col">{{ t("selling.profile") }}</th>
                  <th scope="col">{{ t("operations.openedBy") }}</th>
                  <th scope="col">{{ t("operations.openedAt") }}</th>
                  <th scope="col">{{ t("pages.orders.status") }}</th>
                  <th v-if="canViewShifts" scope="col">
                    {{ t("operations.report.summaryReport") }}
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="shift in detail.summary.shifts" :key="shift.id">
                  <td :data-label="t('operations.reference')">
                    <Button
                      v-if="canViewShifts"
                      variant="ghost"
                      :label="reference(shift)"
                      :title="fullReference(shift)"
                      @click="$emit('select-shift', shift.id)"
                    />
                    <span v-else :title="fullReference(shift)">{{
                      reference(shift)
                    }}</span>
                  </td>
                  <td :data-label="t('selling.profile')">{{ shift.profile_name }}</td>
                  <td :data-label="t('operations.openedBy')">{{ shift.opened_by_name || "—" }}</td>
                  <td :data-label="t('operations.openedAt')" class="whitespace-nowrap text-ink-gray-5">
                    {{ time(shift.opened_at) }}
                  </td>
                  <td :data-label="t('pages.orders.status')">
                    <Badge
                      :theme="shift.closed_at ? 'gray' : 'green'"
                      :label="
                        t(
                          shift.closed_at
                            ? 'operations.closed'
                            : 'operations.open',
                        )
                      "
                    />
                  </td>
                  <td :data-label="t('operations.report.summaryReport')" v-if="canViewShifts">
                    <Button
                      variant="subtle"
                      :aria-label="
                        t('operations.report.printShiftReference', {
                          reference: reference(shift),
                        })
                      "
                      @click="openReport('cashier-shifts', shift.id)"
                    >
                      <template #prefix><Printer :size="14" /></template
                      >{{ t("operations.report.printSummary") }}
                    </Button>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
          <p
            v-else
            class="m-0 rounded-xl bg-surface-gray-1 p-4 text-sm text-ink-gray-5"
          >
            {{ t("operations.noShifts") }}
          </p>
        </section>
        <section v-if="countRows.length">
          <h3 class="mb-3 mt-0 text-lg-semibold text-ink-gray-9">
            {{
              t(
                record.closed_at || isDay
                  ? "operations.reconciliation"
                  : "operations.drawerBalance",
              )
            }}
          </h3>
          <Alert
            v-if="hasVariance"
            theme="amber"
            :title="t('operations.varianceNotice')"
            class="mb-3"
          />
          <div class="operation-table">
            <table class="mobile-record-table min-w-[640px]">
              <thead>
                <tr>
                  <th scope="col">{{ t("operations.paymentType") }}</th>
                  <th scope="col" class="amount">
                    {{ t("operations.expected") }}
                  </th>
                  <th scope="col" class="amount">
                    {{ t("operations.declared") }}
                  </th>
                  <th scope="col" class="amount">
                    {{ t("operations.variance") }}
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr v-for="(count, index) in countRows" :key="index">
                  <td :data-label="t('operations.paymentType')">
                    {{ count.payment_type_name }}
                    <span class="text-ink-gray-5">· {{ count.currency }}</span>
                    <p
                      v-if="isDay && shiftReference(count)"
                      class="mb-0 mt-1 text-xs text-ink-gray-5"
                    >
                      {{ shiftReference(count) }}
                    </p>
                    <p
                      v-if="count.note"
                      class="mb-0 mt-1 whitespace-pre-wrap break-words text-xs text-ink-gray-5"
                    >
                      {{ count.note }}
                    </p>
                  </td>
                  <td :data-label="t('operations.expected')" class="amount">
                    {{ money(count.expected_minor, count.currency) }}
                  </td>
                  <td :data-label="t('operations.declared')" class="amount">
                    {{
                      count.declared_minor == null
                        ? "—"
                        : money(count.declared_minor, count.currency)
                    }}
                  </td>
                  <td :data-label="t('operations.variance')"
                    class="amount"
                    :class="
                      count.variance_minor ? 'font-medium text-ink-red-4' : ''
                    "
                  >
                    {{
                      count.variance_minor == null
                        ? "—"
                        : money(count.variance_minor, count.currency)
                    }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
        <section v-if="detail.summary.cash.length">
          <h3 class="mb-3 mt-0 text-lg-semibold text-ink-gray-9">
            {{ t("operations.cashSummary") }}
          </h3>
          <dl class="m-0 grid gap-3 sm:grid-cols-3">
            <div
              v-for="cash in detail.summary.cash"
              :key="cash.kind + ':' + cash.currency"
              class="rounded-xl border border-outline-gray-1 p-4"
            >
              <dt class="text-sm text-ink-gray-5">
                {{ t("operations.movementKinds." + cash.kind) }} ·
                {{ cash.currency }}
              </dt>
              <dd
                class="m-0 mt-2 text-lg-semibold tabular-nums text-ink-gray-9"
              >
                {{ money(cash.amount_minor, cash.currency) }}
              </dd>
            </div>
          </dl>
        </section>
        <section v-if="detail.summary.movements.length">
          <h3 class="mb-3 mt-0 text-lg-semibold text-ink-gray-9">
            {{ t("operations.cashMovements") }}
          </h3>
          <div class="operation-table">
            <table class="mobile-record-table min-w-[640px]">
              <thead>
                <tr>
                  <th scope="col">{{ t("operations.movement") }}</th>
                  <th scope="col">{{ t("sales.columns.createdAt") }}</th>
                  <th scope="col">{{ t("sales.columns.createdBy") }}</th>
                  <th scope="col" class="amount">
                    {{ t("pages.orders.total") }}
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr
                  v-for="movement in detail.summary.movements"
                  :key="movement.id"
                >
                  <td :data-label="t('operations.movement')">
                    {{ t("operations.movementKinds." + movement.kind) }}
                    <p
                      v-if="movement.reason"
                      class="mb-0 mt-1 whitespace-pre-wrap break-words text-xs text-ink-gray-5"
                    >
                      {{ movement.reason }}
                    </p>
                  </td>
                  <td :data-label="t('sales.columns.createdAt')" class="whitespace-nowrap text-ink-gray-5">
                    {{ time(movement.created_at) }}
                  </td>
                  <td :data-label="t('sales.columns.createdBy')">{{ movement.created_by_name || "—" }}</td>
                  <td :data-label="t('pages.orders.total')" class="amount">
                    {{ money(movement.amount_minor, movement.currency) }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
        <section v-if="detail.summary.open_bills.length">
          <h3 class="mb-3 mt-0 text-lg-semibold text-ink-gray-9">
            {{ t("operations.openBills") }}
          </h3>
          <div
            class="divide-y divide-outline-gray-1 rounded-xl border border-outline-gray-1 px-4"
          >
            <div
              v-for="bill in detail.summary.open_bills"
              :key="bill.id"
              class="flex items-center justify-between gap-4 py-3 text-sm"
            >
              <div class="min-w-0">
                <p class="m-0 break-words">
                  {{ bill.profile_name }} ·
                  {{ bill.table_label || bill.table_code || reference(bill) }}
                </p>
                <p class="mb-0 mt-1 text-ink-gray-5">
                  {{ bill.customer_name }}
                </p>
              </div>
              <span class="shrink-0 tabular-nums">{{
                money(bill.total_minor, bill.currency)
              }}</span>
            </div>
          </div>
        </section>
      </template>
    </div>
    <template #footer>
      <div class="flex flex-wrap justify-end gap-2">
        <Button
          variant="subtle"
          size="lg"
          :disabled="loading || !detail"
          @click="openReport(kind, recordId)"
        >
          <template #prefix><Printer :size="16" /></template
          >{{
            t(
              isDay
                ? "operations.report.printDay"
                : "operations.report.printShift",
            )
          }}
        </Button>
        <ResponsiveActionButton variant="subtle" size="lg" icon="lucide-refresh-cw" :label="t('pages.orders.refresh')" :loading="loading" @click="load" />
        <Button variant="solid" size="lg" @click="$emit('close')">{{
          t("common.close")
        }}</Button>
      </div>
    </template>
  </ModalPanel>
  <OperationSummaryPreview
    v-model:report-type="reportType"
    :report-type-options="reportTypeOptions"
    v-model:paper="paper"
    :paper-options="paperOptions"
    :open="reportOpen"
    :title="reportTitle"
    :html="previewHtml"
    :loading="reportLoading"
    :printing="printing"
    :error="reportError"
    :section-options="sectionOptions"
    @section="toggleSection"
    @close="closeReport"
    @retry="loadReport"
    @print="printReport"
  />
</template>

<script setup lang="ts">
import { Alert, Badge, Button, LoadingText } from "frappe-ui";
import { Printer } from "lucide-vue-next";
import ResponsiveActionButton from "../../../components/ResponsiveActionButton.vue";
import type { OperationKind } from "../../../../../../shared/posOperations";
import ModalPanel from "../../../components/ModalPanel.vue";
import { useOperationDetail } from "../composables/useOperationDetail";
import { useOperationSummaryPrint } from "../composables/useOperationSummaryPrint";
import OperationSummaryPreview from "./OperationSummaryPreview.vue";
const props = withDefaults(
  defineProps<{ kind: OperationKind; recordId: string; open?: boolean }>(),
  { open: true },
);
defineEmits<{
  close: [];
  "select-day": [id: string];
  "select-shift": [id: string];
}>();
const {
  t,
  detail,
  record,
  title,
  isDay,
  loading,
  error,
  canViewDays,
  canViewShifts,
  infoRows,
  countRows,
  hasVariance,
  salesCards,
  time,
  money,
  reference,
  fullReference,
  shiftReference,
  load,
} = useOperationDetail(props);
const {
  reportOpen,
  reportType,
  reportTypeOptions,
  sectionOptions,
  toggleSection,
  paper,
  paperOptions,
  reportLoading,
  reportError,
  printing,
  reportTitle,
  previewHtml,
  openReport,
  closeReport,
  loadReport,
  printReport,
} = useOperationSummaryPrint(props);
</script>

<style scoped>
.operation-table {
  @apply overflow-x-auto rounded-xl border border-outline-gray-1;
}
.operation-table table {
  @apply w-full text-left text-sm;
}
.operation-table thead {
  @apply bg-surface-gray-1 text-ink-gray-5;
}
.operation-table th {
  @apply px-4 py-3 font-medium;
}
.operation-table td {
  @apply px-4 py-3;
}
.operation-table tbody {
  @apply divide-y divide-outline-gray-1;
}
.operation-table .amount {
  @apply whitespace-nowrap text-right tabular-nums;
}
</style>
