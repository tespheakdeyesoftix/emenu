<template>
  <ModalPanel
    :open="open"
    :title="t('saleDetail.title')"
    size="large"
    mobile-fullscreen
    @close="$emit('close')"
  >
    <template v-if="navigationEnabled" #header-actions>
      <DetailNavigationButtons
        :previous-label="t('saleDetail.previousSale')"
        :next-label="t('saleDetail.nextSale')"
        :can-previous="canPrevious"
        :can-next="canNext"
        :disabled="loading || navigationLoading"
        @previous="$emit('previous')"
        @next="$emit('next')"
      />
    </template>
    <div :aria-busy="loading" class="space-y-5">
      <Alert
        v-if="navigationError"
        theme="amber"
        :title="navigationError"
        role="alert"
      />
      <div v-if="loading" role="status" class="space-y-5 py-2">
        <LoadingText :text="t('common.loading')" />
        <div class="h-28 animate-pulse rounded-xl bg-surface-gray-2" />
        <div
          v-for="index in 3"
          :key="index"
          class="h-20 animate-pulse rounded-xl bg-surface-gray-2"
          aria-hidden="true"
        />
      </div>
      <div v-else-if="error" class="py-8">
        <Alert theme="red" :title="error" />
        <Button class="mt-4" variant="subtle" @click="load">{{
          t("common.tryAgain")
        }}</Button>
      </div>
      <template v-else-if="detail && sale">
        <section
          class="rounded-2xl border border-outline-gray-1 bg-surface-gray-1 p-4 sm:p-5"
        >
          <div class="flex flex-wrap items-start justify-between gap-4">
            <div class="min-w-0 flex-1">
              <div class="flex items-start gap-2">
                <h3
                  class="m-0 min-w-0 break-words text-xl font-semibold text-ink-gray-9"
                  :title="fullReference"
                >
                  {{ reference }}
                </h3>
                <Button
                  variant="ghost"
                  icon="lucide-copy"
                  :aria-label="t('saleDetail.copyReference')"
                  :title="t('saleDetail.copyReference')"
                  @click="copyReference"
                />
              </div>
              <div class="mt-2 flex flex-wrap items-center gap-2">
                <Badge :theme="statusTheme" :label="statusLabel" />
                <Badge v-if="sale.created_source" theme="gray" :label="t('saleForm.sources.' + sale.created_source)" />
                <span
                  class="text-sm text-ink-gray-5"
                  >{{
                    t("saleDetail.itemCount", { count: itemQuantity })
                  }}</span
                >
              </div>
            </div>
            <div class="max-w-full sm:text-right">
              <p class="m-0 text-sm text-ink-gray-5">
                {{
                  t(
                    sale.tip_minor || sale.currency_rounding_minor
                      ? "saleDetail.payable"
                      : "saleDetail.billTotal",
                  )
                }}
              </p>
              <p
                class="mb-0 mt-1 break-words text-2xl font-semibold tabular-nums text-ink-gray-9"
              >
                {{ payable }}
              </p>
              <p v-if="sale.balance_minor && sale.status !== 'cancelled'" class="mb-0 mt-1 text-sm tabular-nums text-ink-gray-6">
                {{ t("saleForm.balanceDue") }} {{ money(sale.balance_minor) }}
              </p>
            </div>
          </div>
          <ComSaleDuplicateWarning
            class="mt-4"
            :number="sale.document_number || ''"
            :sales="detail.duplicate_sales || []"
            :total="detail.duplicate_count || 0"
            :disabled="loading || navigationLoading"
            @select="$emit('select', $event)"
          />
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
          <div v-if="editEnabled && canCancelSale" class="mt-4 border-t border-outline-gray-1 pt-3">
            <Button
              variant="ghost"
              theme="red"
              size="lg"
              icon-left="lucide-ban"
              :label="t('saleForm.cancelSale')"
              :disabled="loading || navigationLoading"
              @click="requestCancellation"
            />
          </div>
        </section>

        <ComSaleBookingCard :b="bookingView" />
        <div
          v-if="detail.related_sales.length"
          class="flex flex-wrap items-center gap-2 rounded-xl bg-surface-gray-2 p-3"
        >
          <span class="text-sm font-medium text-ink-gray-6">{{
            t("saleDetail.relatedBills")
          }}</span>
          <Button
            v-for="related in detail.related_sales"
            :key="related.id"
            variant="ghost"
            :title="related.document_number || related.id"
            @click="$emit('select', related.id)"
          >
            {{ t("saleDetail.relationships." + related.relationship) }} ·
            {{ saleReferenceLabel(related)
            }}<template #suffix><ArrowUpRight :size="14" /></template>
          </Button>
        </div>

        <TabButtons
          v-model="detailView"
          :aria-label="t('saleDetail.view')"
          :options="[
            { value: 'details', label: t('saleDetail.detailsView') },
            { value: 'timeline', label: t('saleDetail.timeline.title') },
          ]"
        />
        <ComSaleTimeline
          v-if="detailView === 'timeline'"
          :detail="detail"
          :timezone="timezone"
        />
        <div
          v-else
          class="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_18rem]"
        >
          <div class="min-w-0 space-y-5">
            <section class="rounded-xl border border-outline-gray-1 p-4">
              <div class="mb-4 flex items-center justify-between gap-3">
                <h3 class="m-0 text-base-semibold text-ink-gray-9">
                  {{ t("saleDetail.items") }}
                </h3>
                <Badge :label="String(detail.lines.length)" />
              </div>
              <p
                v-if="!detail.lines.length"
                class="m-0 py-4 text-sm text-ink-gray-5"
              >
                {{ t("saleDetail.noItems") }}
              </p>
              <article
                v-for="line in detail.lines"
                :key="line.id"
                class="min-w-0 border-b border-outline-gray-1 py-4 first:pt-0 last:border-0 last:pb-0"
              >
                <div class="flex items-start justify-between gap-3">
                  <div class="min-w-0">
                    <p
                      class="m-0 break-words text-base-semibold text-ink-gray-9"
                    >
                      {{ line.product_name }}
                    </p>
                    <p
                      v-if="line.portion_name || line.product_code"
                      class="mb-0 mt-1 break-words text-sm text-ink-gray-5"
                    >
                      {{
                        [line.portion_name, line.product_code]
                          .filter(Boolean)
                          .join(" · ")
                      }}
                    </p>
                  </div>
                  <span class="shrink-0 text-base-semibold tabular-nums">{{
                    money(line.total_minor)
                  }}</span>
                </div>
                <div
                  class="mt-2 flex flex-wrap items-center gap-2 text-sm text-ink-gray-6"
                >
                  <span
                    >{{ line.quantity }} ×
                    {{ money(line.unit_price_minor) }}</span
                  ><Badge
                    :theme="lineStatusTheme(line)"
                    :label="lineStatusLabel(line)"
                  /><Badge
                    v-if="line.is_free"
                    theme="violet"
                    :label="t('saleDetail.complimentary')"
                  />
                </div>
                <ul
                  v-if="line.modifiers.length"
                  class="mb-0 mt-3 list-none space-y-1 p-0 text-sm text-ink-gray-6"
                >
                  <li
                    v-for="(modifier, index) in line.modifiers"
                    :key="modifier.id || index"
                    class="flex justify-between gap-3"
                  >
                    <span class="min-w-0 break-words">{{
                      modifierLabel(modifier)
                    }}</span
                    ><span class="shrink-0 tabular-nums">{{
                      modifierPrice(modifier)
                    }}</span>
                  </li>
                </ul>
                <p
                  v-if="line.discount_minor"
                  class="mb-0 mt-2 text-sm text-ink-gray-6"
                >
                  {{ t("sales.columns.discount") }}:
                  {{ money(line.discount_minor)
                  }}<span v-if="line.discount_note">
                    · {{ line.discount_note }}</span
                  >
                </p>
                <p
                  v-if="line.note"
                  class="mb-0 mt-2 whitespace-pre-wrap break-words rounded-lg bg-surface-gray-2 p-2 text-sm"
                >
                  {{ line.note }}
                </p>
                <p
                  v-if="line.free_reason"
                  class="mb-0 mt-2 break-words text-sm text-ink-gray-6"
                >
                  {{ t("saleDetail.freeReason") }}: {{ line.free_reason }}
                </p>
                <p
                  v-if="line.price_change_reason"
                  class="mb-0 mt-2 break-words text-sm text-ink-gray-6"
                >
                  {{ t("saleDetail.priceReason") }}:
                  {{ line.price_change_reason }}
                </p>
                <p
                  v-if="line.price_list_name || line.ordered_at"
                  class="mb-0 mt-2 break-words text-xs text-ink-gray-5"
                >
                  {{
                    [
                      line.price_list_name,
                      line.ordered_at ? time(line.ordered_at) : "",
                      line.ordered_by_name,
                    ]
                      .filter(Boolean)
                      .join(" · ")
                  }}
                </p>
                <ComSaleAssignedEmployees :employees="assignedEmployees(line)" />
              </article>
            </section>

            <details
              v-if="detail.voided_lines.length"
              class="rounded-xl border border-outline-gray-1 p-4"
            >
              <summary class="cursor-pointer text-base-semibold text-ink-red-4">
                {{
                  t("saleDetail.voidedItems", {
                    count: detail.voided_lines.length,
                  })
                }}
              </summary>
              <p class="mt-3 text-sm text-ink-gray-5">
                {{ t("saleDetail.voidedHelp") }}
              </p>
              <div
                v-for="line in detail.voided_lines"
                :key="line.id"
                class="border-t border-outline-gray-1 py-3 last:pb-0"
              >
                <div class="flex justify-between gap-3">
                  <span class="break-words text-sm font-medium line-through"
                    >{{ line.product_name
                    }}<span v-if="line.portion_name">
                      · {{ line.portion_name }}</span
                    ></span
                  ><span class="shrink-0 text-sm tabular-nums"
                    >{{ line.quantity }} ×
                    {{ money(line.unit_price_minor) }}</span
                  >
                </div>
                <p
                  v-if="line.void_reason"
                  class="mb-0 mt-2 whitespace-pre-wrap break-words text-sm text-ink-red-4"
                >
                  {{ line.void_reason }}
                </p>
                <p
                  v-if="line.note"
                  class="mb-0 mt-1 break-words text-sm text-ink-gray-5"
                >
                  {{ line.note }}
                </p>
                <ComSaleAssignedEmployees :employees="assignedEmployees(line)" />
              </div>
            </details>

            <section
              v-if="detail.reopens.length || detail.previous_payments.length"
              class="rounded-xl border border-outline-gray-1 p-4"
            >
              <h3 class="m-0 text-base-semibold">
                {{ t("saleDetail.history") }}
              </h3>
              <div
                v-for="event in detail.reopens"
                :key="event.paid_revision"
                class="mt-3 border-t border-outline-gray-1 pt-3"
              >
                <p class="m-0 text-sm font-medium">
                  {{ t("saleDetail.reopened") }}
                </p>
                <p class="mb-0 mt-1 break-words text-sm text-ink-gray-5">
                  {{ time(event.reopened_at) }} · {{ event.reopened_by_name }}
                </p>
                <p class="mb-0 mt-2 whitespace-pre-wrap break-words text-sm">
                  {{ event.reason }}
                </p>
              </div>
              <details v-if="detail.previous_payments.length" class="mt-4">
                <summary class="cursor-pointer text-sm font-medium">
                  {{
                    t("saleDetail.previousPayments", {
                      count: detail.previous_payments.length,
                    })
                  }}
                </summary>
                <p class="text-sm text-ink-gray-5">
                  {{ t("saleDetail.previousPaymentsHelp") }}
                </p>
                <div
                  v-for="payment in detail.previous_payments"
                  :key="payment.id"
                  class="flex justify-between gap-3 border-t border-outline-gray-1 py-2 text-sm text-ink-gray-5"
                >
                  <span class="min-w-0 break-words">{{
                    payment.payment_type_name
                  }}</span
                  ><span class="shrink-0 tabular-nums line-through">{{
                    money(payment.amount_minor, payment.currency)
                  }}</span>
                </div>
              </details>
            </section>
          </div>

          <aside class="min-w-0 space-y-5">
            <section class="rounded-xl border border-outline-gray-1 p-4">
              <h3 class="m-0 text-base-semibold">
                {{ t("saleDetail.summary") }}
              </h3>
              <dl class="mb-0 mt-4 space-y-3">
                <div
                  v-for="(row, index) in totals"
                  :key="index"
                  class="flex justify-between gap-3"
                  :class="
                    row.emphasis
                      ? 'border-t border-outline-gray-1 pt-3 text-base-semibold'
                      : row.nested
                        ? 'pl-3 text-xs text-ink-gray-5'
                        : 'text-sm text-ink-gray-7'
                  "
                >
                  <dt class="min-w-0 break-words">{{ row.label }}</dt>
                  <dd class="m-0 shrink-0 tabular-nums">
                    {{ money(row.value) }}
                  </dd>
                </div>
              </dl>
              <p
                v-if="sale.tax_mode === 'inclusive'"
                class="mb-0 mt-3 text-xs text-ink-gray-5"
              >
                {{ t("saleDetail.taxIncluded") }}
              </p>
            </section>
            <section class="rounded-xl border border-outline-gray-1 p-4">
              <h3 class="m-0 text-base-semibold">
                {{ t("saleDetail.payments") }}
              </h3>
              <p
                v-if="!detail.payments.length"
                class="mb-0 mt-3 text-sm text-ink-gray-5"
              >
                {{ t("saleDetail.noPayments") }}
              </p>
              <div
                v-for="payment in detail.payments"
                :key="payment.id"
                class="mt-3 border-t border-outline-gray-1 pt-3"
              >
                <div class="flex items-start justify-between gap-3">
                  <span class="min-w-0 break-words text-sm font-medium">{{
                    payment.payment_type_name
                  }}</span
                  ><span class="shrink-0 text-sm font-semibold tabular-nums">{{
                    money(payment.amount_minor, payment.currency)
                  }}</span>
                </div>
                <p class="mb-0 mt-1 text-xs text-ink-gray-5">
                  {{ paymentLabel(payment) }} · {{ payment.currency }}
                  <span v-if="payment.payment_date">
                    · {{ formatBusinessDate(payment.payment_date) }}</span
                  >
                </p>
                <p
                  v-if="payment.reference"
                  class="mb-0 mt-2 break-all text-xs text-ink-gray-6"
                >
                  {{ t("saleDetail.paymentReference") }}:
                  {{ payment.reference }}
                </p>
              </div>
              <dl
                v-if="paymentTotals.length"
                class="mb-0 mt-4 space-y-2 border-t border-outline-gray-1 pt-3"
              >
                <div
                  v-for="payment in paymentTotals"
                  :key="payment.currency"
                  class="flex justify-between gap-3 text-sm font-medium"
                >
                  <dt>
                    {{ t("saleDetail.netReceived") }} · {{ payment.currency }}
                  </dt>
                  <dd class="m-0 shrink-0 tabular-nums">
                    {{ money(payment.amount, payment.currency) }}
                  </dd>
                </div>
              </dl>
            </section>
            <section
              v-if="noteRows.length"
              class="space-y-5 rounded-xl border border-outline-gray-1 p-4"
            >
              <div v-for="row in noteRows" :key="row.label">
                <h3 class="m-0 text-base-semibold">{{ row.label }}</h3>
                <p
                  class="mb-0 mt-3 whitespace-pre-wrap break-words text-sm text-ink-gray-7"
                >
                  {{ row.value }}
                </p>
              </div>
            </section>
            <SaleDetailActivity
              :activity="sale.activity"
              :timezone="timezone"
            />
            <details class="rounded-xl border border-outline-gray-1 p-4">
              <summary class="cursor-pointer text-base-semibold">
                {{ t("saleDetail.recordDetails") }}
              </summary>
              <dl class="mb-0 mt-4 space-y-3">
                <div v-for="row in recordRows" :key="row.label">
                  <dt class="text-xs text-ink-gray-5">{{ row.label }}</dt>
                  <dd class="m-0 mt-1 break-words text-sm">{{ row.value }}</dd>
                </div>
                <div>
                  <dt class="text-xs text-ink-gray-5">
                    {{ t("saleDetail.timezone") }}
                  </dt>
                  <dd class="m-0 mt-1 break-words text-sm">{{ timezone }}</dd>
                </div>
              </dl>
              <details class="mt-4 border-t border-outline-gray-1 pt-3">
                <summary class="cursor-pointer text-xs text-ink-gray-5">
                  {{ t("sales.columns.saleId") }}
                </summary>
                <p
                  class="mb-0 mt-2 select-text break-all font-mono text-xs text-ink-gray-6"
                >
                  {{ sale.id }}
                </p>
              </details>
            </details>
          </aside>
        </div>
      </template>
    </div>
    <template #footer>
      <div class="flex w-full flex-wrap items-center justify-between gap-2">
        <Dropdown
          :options="printOptions"
          align="start"
          :disabled="loading || !detail || navigationLoading"
        >
          <template #trigger>
            <Button
              variant="subtle"
              size="lg"
              :disabled="loading || !detail || navigationLoading"
            >
              <template #prefix><Printer :size="16" /></template
              >{{ t("invoicePreview.previewPrint")
              }}<template #suffix><ChevronDown :size="14" /></template>
            </Button>
          </template>
        </Dropdown>
        <div class="ml-auto flex flex-wrap items-center justify-end gap-2">
          <Button
            v-if="
              editEnabled &&
              sale &&
              (['open', 'submitted'].includes(sale.status) ||
                (sale.origin === 'admin' && sale.status === 'paid')) &&
              !sale.reverses_sale_id
            "
            variant="subtle"
            size="lg"
            :disabled="loading || navigationLoading"
            @click="$emit('edit', sale.id)"
          >
            <template #prefix><Pencil :size="16" /></template
            >{{ t("saleForm.editTitle") }}
          </Button>
          <ResponsiveActionButton variant="subtle" size="lg" :disabled="loading" icon="lucide-refresh-cw" :label="t('pages.orders.refresh')" @click="load" />
          <Button
            v-if="editEnabled && canRecordPayment && sale"
            variant="solid"
            size="lg"
            icon-left="lucide-credit-card"
            :disabled="loading || navigationLoading"
            @click="$emit('record-payment', sale.id)"
          >{{ t("saleForm.recordPayment") }}</Button>
          <Button :variant="editEnabled && canRecordPayment ? 'subtle' : 'solid'" size="lg" @click="$emit('close')">{{
            t("common.close")
          }}</Button>
        </div>
      </div>
    </template>
  </ModalPanel>
  <ConfirmDialog
    :open="cancellationTarget !== null"
    :title="t('saleForm.cancelSaleTitle')"
    :message="t('saleForm.cancelSalePrompt', { reference: cancellationTarget?.reference })"
    :confirm-label="t('saleForm.cancelSale')"
    confirm-icon="lucide-ban"
    :dismiss-label="t('saleForm.keepSale')"
    :loading-label="t('saleForm.cancellingSale')"
    :busy="cancelling"
    :error="cancellationError"
    @close="dismissCancellation"
    @confirm="confirmCancellation"
  >
    <TextInput
      v-model="cancellationReason"
      class="mt-4"
      :label="t('saleForm.cancelReason')"
      :maxlength="500"
      :disabled="cancelling"
    />
  </ConfirmDialog>
  <ComInvoicePreview
    v-if="previewSnapshot"
    :snapshot="previewSnapshot"
    @close="closePreview"
  />
  <ComSaleBookingDetail v-if="bookingView.open.value" :b="bookingView" />
</template>
<script setup lang="ts">
import {
  Alert,
  Badge,
  Button,
  Dropdown,
  LoadingText,
  TabButtons,
  TextInput,
} from "frappe-ui";
import {
  ArrowUpRight,
  ChevronDown,
  Pencil,
  Printer,
} from "lucide-vue-next";
import ResponsiveActionButton from "../../../components/ResponsiveActionButton.vue";
import ConfirmDialog from "../../../components/ConfirmDialog.vue";
import { formatBusinessDate } from "../../../utils/salesTable";
import ModalPanel from "../../../components/ModalPanel.vue";
import DetailNavigationButtons from "../../../components/DetailNavigationButtons.vue";
import {
  useSaleDetail,
  type SaleDetailProps,
} from "../composables/useSaleDetail";
import ComInvoicePreview from "./ComInvoicePreview.vue";
import ComSaleTimeline from "./ComSaleTimeline.vue";
import SaleDetailActivity from "./SaleDetailActivity.vue";
import ComSaleDuplicateWarning from "./ComSaleDuplicateWarning.vue";
import ComSaleBookingCard from "./ComSaleBookingCard.vue";
import ComSaleBookingDetail from "./ComSaleBookingDetail.vue";
import ComSaleAssignedEmployees from "./ComSaleAssignedEmployees.vue";
import { useSaleBooking } from "../composables/useSaleBooking";
import { useSalePrint } from "../composables/useSalePrint";
const props = withDefaults(
  defineProps<
    SaleDetailProps & {
      navigationEnabled?: boolean;
      editEnabled?: boolean;
      canPrevious?: boolean;
      canNext?: boolean;
      navigationLoading?: boolean;
      navigationError?: string;
    }
  >(),
  {
    open: true,
    navigationEnabled: false,
    editEnabled: false,
    canPrevious: false,
    canNext: false,
    navigationLoading: false,
    navigationError: "",
  },
);
const emit = defineEmits<{
  close: [];
  select: [id: string];
  edit: [id: string];
  "record-payment": [id: string];
  cancelled: [];
  previous: [];
  next: [];
}>();
const {
  t,
  detail,
  detailView,
  sale,
  canCancelSale,
  cancellationTarget,
  cancellationReason,
  cancellationError,
  cancelling,
  requestCancellation,
  dismissCancellation,
  cancelSale,
  canRecordPayment,
  loading,
  error,
  reference,
  fullReference,
  statusLabel,
  statusTheme,
  timezone,
  totals,
  payable,
  itemQuantity,
  paymentTotals,
  infoRows,
  noteRows,
  recordRows,
  money,
  assignedEmployees,
  time,
  modifierLabel,
  modifierPrice,
  lineStatusLabel,
  lineStatusTheme,
  paymentLabel,
  copyReference,
  load,
  saleReferenceLabel,
} = useSaleDetail(props);
const bookingView = useSaleBooking(detail, props);
const { previewSnapshot, printOptions, closePreview } = useSalePrint(detail);
async function confirmCancellation() {
  if (await cancelSale()) emit("cancelled");
}
</script>
