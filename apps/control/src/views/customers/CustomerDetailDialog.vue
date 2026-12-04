<template>
  <ModalPanel
    :open="open"
    :title="title"
    size="large"
    fit-viewport
    :close-on-backdrop="!busy"
    @close="close"
  >
    <template v-if="mode === 'detail'" #header-actions>
      <Button
        variant="ghost"
        icon="lucide-refresh-cw"
        :aria-label="t('pages.orders.refresh')"
        :title="t('pages.orders.refresh')"
        :disabled="loading"
        @click="refresh"
      />
      <Button
        v-if="!store.isReadOnly && detail"
        variant="subtle"
        icon="lucide-pencil"
        :aria-label="t('customers.editCustomer')"
        :title="t('customers.editCustomer')"
        @click="$emit('edit', detail.customer)"
      />
    </template>
    <div class="space-y-5 pb-1" :aria-busy="loading || busy">
      <LoadingText v-if="loading" :text="t('common.loading')" class="py-12" />
      <Alert v-else-if="error" theme="red" :title="error">
        <template #actions
          ><Button variant="subtle" @click="load">{{
            t("common.tryAgain")
          }}</Button></template
        >
      </Alert>
      <template v-else-if="detail">
        <div
          class="flex items-center gap-3 rounded-xl border border-outline-gray-1 bg-surface-gray-1 p-4"
        >
          <img
            v-if="photo"
            :src="photo"
            :alt="detail.customer.name"
            referrerpolicy="no-referrer"
            class="size-14 shrink-0 rounded-xl object-cover"
          />
          <div
            v-else
            class="flex size-14 shrink-0 items-center justify-center rounded-xl bg-surface-white text-ink-gray-5"
          >
            <UserRound :size="24" />
          </div>
          <div class="min-w-0">
            <h3 class="m-0 break-words text-lg font-semibold text-ink-gray-9">
              {{ detail.customer.name }}
            </h3>
            <div
              class="mt-1 flex flex-wrap items-center gap-2 text-sm text-ink-gray-6"
            >
              <span v-if="detail.customer.customer_code">{{
                detail.customer.customer_code
              }}</span>
              <span v-if="detail.customer.customer_group_name">{{
                detail.customer.customer_group_name
              }}</span>
              <Badge v-if="detail.customer.is_membership" theme="blue">{{
                t("customers.member")
              }}</Badge>
            </div>
          </div>
        </div>

        <template v-if="mode === 'detail'">
          <div class="grid grid-cols-2 gap-3 sm:grid-cols-3">
            <section class="rounded-xl border border-outline-gray-1 p-4">
              <p class="mb-2 text-sm text-ink-gray-6">
                {{ t("customerCredit.currentCredit") }}
              </p>
              <p
                v-for="balance in balances"
                :key="balance.currency"
                class="my-1 flex items-baseline justify-between gap-2"
              >
                <span class="text-xs text-ink-gray-5">{{
                  balance.currency
                }}</span>
                <strong
                  class="text-lg tabular-nums"
                  :class="
                    balance.amount > 0 ? 'text-amber-700' : 'text-ink-gray-9'
                  "
                  >{{ money(balance.amount, balance.currency) }}</strong
                >
              </p>
            </section>
            <section class="rounded-xl border border-outline-gray-1 p-4">
              <p class="mb-2 text-sm text-ink-gray-6">
                {{ t("customerCredit.totalSpend") }}
              </p>
              <p
                v-for="spend in spends"
                :key="spend.currency"
                class="my-1 text-lg font-semibold tabular-nums"
              >
                {{ money(spend.amount, spend.currency) }}
              </p>
              <p v-if="!spends.length" class="text-lg font-semibold">
                {{ money(0, store.business.currency) }}
              </p>
              <p class="mt-2 text-xs text-ink-gray-5">
                {{ t("customerCredit.netCompletedSales") }}
              </p>
            </section>
            <section
              class="col-span-2 rounded-xl border border-outline-gray-1 p-4 sm:col-span-1"
            >
              <p class="mb-2 text-sm text-ink-gray-6">
                {{ t("customerCredit.lastVisit") }}
              </p>
              <p class="font-semibold">{{ time(lastVisit) }}</p>
              <p class="mt-2 text-sm text-ink-gray-5">
                {{ t("customerCredit.visitCount", { count: visitCount }) }}
              </p>
            </section>
          </div>
          <SettingsTabs
            v-model="tab"
            :tabs="tabs"
            :label="t('customers.viewCustomer')"
          >
            <TabPanel value="overview" as="section" class="space-y-5">
              <div>
                <h4 class="mb-3 text-base font-semibold">
                  {{ t("customerCredit.customerInformation") }}
                </h4>
                <dl
                  v-if="infoRows.length"
                  class="grid gap-x-6 gap-y-4 sm:grid-cols-2"
                >
                  <div v-for="row in infoRows" :key="row.label" class="min-w-0">
                    <dt class="mb-1 text-sm text-ink-gray-5">
                      {{ row.label }}
                    </dt>
                    <dd
                      class="m-0 whitespace-pre-line break-words text-sm text-ink-gray-9"
                    >
                      {{ row.value }}
                    </dd>
                  </div>
                </dl>
                <p v-else class="text-sm text-ink-gray-5">
                  {{ t("customerCredit.noContactInformation") }}
                </p>
              </div>
              <div>
                <h4 class="mb-3 text-base font-semibold">
                  {{ t("customerCredit.recentSales") }}
                </h4>
                <p
                  v-if="!detail.recent_sales.length"
                  class="text-sm text-ink-gray-5"
                >
                  {{ t("customerCredit.noSales") }}
                </p>
                <div
                  v-else
                  class="divide-y divide-outline-gray-1 rounded-xl border border-outline-gray-1 px-4"
                >
                  <div
                    v-for="sale in detail.recent_sales"
                    :key="sale.id"
                    class="flex items-center justify-between gap-3 py-3"
                  >
                    <div class="min-w-0">
                      <Button
                        v-if="store.canAccessPage('salesList')"
                        variant="ghost"
                        class="!-ml-2 max-w-full"
                        @click="saleId = sale.id"
                        >{{
                          invoiceReference(sale.id, sale.document_number)
                        }}</Button
                      >
                      <span v-else class="font-medium">{{
                        invoiceReference(sale.id, sale.document_number)
                      }}</span>
                      <p class="text-xs text-ink-gray-5">
                        {{ time(sale.created_at) }} ·
                        {{
                          t(
                            "selling.statuses." +
                              (sale.reverses_sale_id
                                ? "reversal"
                                : sale.is_reversed
                                  ? "reversed"
                                  : sale.status),
                          )
                        }}
                      </p>
                    </div>
                    <strong class="shrink-0 text-sm tabular-nums">{{
                      money(
                        sale.total_minor +
                          sale.tip_minor +
                          sale.currency_rounding_minor,
                        sale.currency,
                      )
                    }}</strong>
                  </div>
                </div>
              </div>
            </TabPanel>
            <TabPanel value="invoices" as="section" class="space-y-3">
              <LoadingText v-if="listLoading" :text="t('common.loading')" />
              <Alert v-else-if="listError" theme="red" :title="listError"
                ><template #actions
                  ><Button @click="loadInvoices(invoicePage)">{{
                    t("common.tryAgain")
                  }}</Button></template
                ></Alert
              >
              <p
                v-else-if="!invoices.length"
                class="py-6 text-center text-sm text-ink-gray-5"
              >
                {{ t("customerCredit.noOutstandingInvoices") }}
              </p>
              <div
                v-else
                class="divide-y divide-outline-gray-1 rounded-xl border border-outline-gray-1 px-4"
              >
                <div
                  v-for="invoice in invoices"
                  :key="invoice.sale_id + invoice.currency"
                  class="flex items-center justify-between gap-3 py-4"
                >
                  <div class="min-w-0">
                    <Button
                      v-if="store.canAccessPage('salesList')"
                      variant="ghost"
                      class="!-ml-2"
                      @click="saleId = invoice.sale_id"
                      >{{
                        invoiceReference(
                          invoice.sale_id,
                          invoice.document_number,
                        )
                      }}</Button
                    >
                    <span v-else class="font-medium">{{
                      invoiceReference(invoice.sale_id, invoice.document_number)
                    }}</span>
                    <p class="text-xs text-ink-gray-5">
                      {{ date(invoice.business_date) }} · {{ invoice.currency }}
                    </p>
                    <p
                      v-if="invoice.repaid_minor"
                      class="mt-1 text-xs text-ink-gray-5"
                    >
                      {{ t("customerCredit.repaid") }}
                      {{ money(invoice.repaid_minor, invoice.currency) }}
                    </p>
                  </div>
                  <strong
                    class="shrink-0 text-sm tabular-nums text-amber-700"
                    >{{
                      money(invoice.balance_minor, invoice.currency)
                    }}</strong
                  >
                </div>
              </div>
              <div
                v-if="invoicePage > 1 || invoiceMore"
                class="flex items-center justify-between gap-2"
              >
                <Button
                  :disabled="listLoading || invoicePage <= 1"
                  @click="loadInvoices(invoicePage - 1)"
                  >{{ t("pages.orders.previous") }}</Button
                >
                <span class="text-xs text-ink-gray-5">{{
                  t("pages.orders.page", { page: invoicePage })
                }}</span>
                <Button
                  :disabled="listLoading || !invoiceMore"
                  @click="loadInvoices(invoicePage + 1)"
                  >{{ t("pages.orders.next") }}</Button
                >
              </div>
            </TabPanel>
            <TabPanel value="repayments" as="section" class="space-y-3">
              <LoadingText v-if="listLoading" :text="t('common.loading')" />
              <Alert v-else-if="listError" theme="red" :title="listError"
                ><template #actions
                  ><Button @click="loadRepayments(repaymentPage)">{{
                    t("common.tryAgain")
                  }}</Button></template
                ></Alert
              >
              <p
                v-else-if="!repayments.length"
                class="py-6 text-center text-sm text-ink-gray-5"
              >
                {{ t("customerCredit.noRepayments") }}
              </p>
              <article
                v-for="row in listLoading || listError ? [] : repayments"
                :key="row.id"
                class="space-y-3 rounded-xl border border-outline-gray-1 p-4"
              >
                <div class="flex items-start justify-between gap-3">
                  <div>
                    <div class="flex flex-wrap items-center gap-2">
                      <strong class="tabular-nums">{{
                        money(row.amount_minor, row.currency)
                      }}</strong><Badge
                        :theme="row.status === 'posted' ? 'green' : 'gray'"
                        >{{ t("customerCredit." + row.status) }}</Badge
                      >
                    </div>
                    <p class="mt-1 text-sm text-ink-gray-6">
                      {{ row.payment_type_name }} · {{ date(row.payment_date) }}
                    </p>
                  </div>
                  <Button
                    v-if="row.status === 'posted' && !store.isReadOnly"
                    variant="ghost"
                    theme="red"
                    icon="lucide-undo-2"
                    :aria-label="t('customerCredit.voidRepayment')"
                    :title="t('customerCredit.voidRepayment')"
                    @click="startVoid(row)"
                  />
                </div>
                <div class="flex flex-wrap gap-2">
                  <span
                    v-for="allocation in row.allocations"
                    :key="allocation.sale_id"
                    class="rounded-md bg-surface-gray-2 px-2 py-1 text-xs text-ink-gray-7"
                    >{{
                      invoiceReference(
                        allocation.sale_id,
                        allocation.document_number,
                      )
                    }}
                    · {{ money(allocation.amount_minor, row.currency) }}</span
                  >
                </div>
                <p v-if="row.reference" class="break-words text-sm">
                  {{ t("customerCredit.reference") }}: {{ row.reference }}
                </p>
                <p
                  v-if="row.note"
                  class="whitespace-pre-line break-words text-sm text-ink-gray-6"
                >
                  {{ row.note }}
                </p>
                <p class="text-xs text-ink-gray-5">
                  {{ time(row.created_at)
                  }}<span v-if="row.created_by_name">
                    · {{ row.created_by_name }}</span
                  >
                </p>
                <p
                  v-if="row.status === 'void'"
                  class="rounded-lg bg-surface-gray-1 p-3 text-sm text-ink-gray-6"
                >
                  {{ row.void_reason
                  }}<span class="mt-1 block text-xs"
                    >{{ time(row.voided_at) }} · {{ row.voided_by_name }}</span
                  >
                </p>
              </article>
              <div
                v-if="repaymentPage > 1 || repaymentMore"
                class="flex items-center justify-between gap-2"
              >
                <Button
                  :disabled="listLoading || repaymentPage <= 1"
                  @click="loadRepayments(repaymentPage - 1)"
                  >{{ t("pages.orders.previous") }}</Button
                >
                <span class="text-xs text-ink-gray-5">{{
                  t("pages.orders.page", { page: repaymentPage })
                }}</span>
                <Button
                  :disabled="listLoading || !repaymentMore"
                  @click="loadRepayments(repaymentPage + 1)"
                  >{{ t("pages.orders.next") }}</Button
                >
              </div>
            </TabPanel>
          </SettingsTabs>
        </template>

        <form
          v-else-if="mode === 'repayment'"
          id="customer-repayment-form"
          class="space-y-5"
          @submit.prevent="saveRepayment"
        >
          <div class="grid gap-4 sm:grid-cols-3">
            <Select
              v-model="currency"
              :label="t('customerCredit.currency')"
              :options="['USD', 'KHR']"
              size="lg"
              variant="outline"
              :disabled="busy"
            />
            <Select
              v-model="paymentType"
              :label="t('customerCredit.paymentMethod')"
              :options="paymentOptions"
              size="lg"
              variant="outline"
              :disabled="busy"
            />
            <DateFilter
              v-model="paymentDate"
              :label="t('customerCredit.paymentDate')"
              :disabled="busy"
            />
          </div>
          <Alert
            v-if="!paymentOptions.length"
            theme="amber"
            :title="t('customerCredit.noCollectionMethod')"
          />
          <div>
            <div class="mb-2 flex flex-wrap items-center justify-between gap-2">
              <h4 class="m-0 text-base font-semibold">
                {{ t("customerCredit.allocateInvoices") }}
              </h4>
              <Button
                variant="ghost"
                :disabled="listLoading || busy || !invoices.length"
                @click="togglePage"
                >{{
                  t(
                    allPageSelected
                      ? "customerCredit.deselectPage"
                      : "customerCredit.selectPage",
                  )
                }}</Button
              >
            </div>
            <p class="mb-3 text-sm text-ink-gray-5">
              {{ t("customerCredit.partialHint") }}
            </p>
            <LoadingText v-if="listLoading" :text="t('common.loading')" />
            <Alert v-else-if="listError" theme="red" :title="listError"
              ><template #actions
                ><Button @click="loadInvoices(invoicePage)">{{
                  t("common.tryAgain")
                }}</Button></template
              ></Alert
            >
            <p
              v-else-if="!invoices.length"
              class="py-5 text-sm text-ink-gray-5"
            >
              {{ t("customerCredit.noOutstandingInvoices") }}
            </p>
            <div v-else class="space-y-2">
              <div
                v-for="invoice in invoices"
                :key="invoice.sale_id"
                class="grid gap-3 rounded-xl border p-3 sm:grid-cols-[1fr_160px]"
                :class="
                  selected[invoice.sale_id]
                    ? 'border-outline-gray-4 bg-surface-gray-1'
                    : 'border-outline-gray-1'
                "
              >
                <div class="min-w-0">
                  <Checkbox
                    :model-value="Boolean(selected[invoice.sale_id])"
                    :label="
                      invoiceReference(invoice.sale_id, invoice.document_number)
                    "
                    :disabled="busy"
                    @update:model-value="toggle(invoice, Boolean($event))"
                  />
                  <p class="ml-6 mt-1 text-xs text-ink-gray-5">
                    {{ date(invoice.business_date) }} ·
                    {{ t("customerCredit.outstanding") }}
                    {{ money(invoice.balance_minor, invoice.currency) }}
                  </p>
                </div>
                <TextInput
                  v-if="selected[invoice.sale_id]"
                  v-model="selected[invoice.sale_id]!.amount"
                  :aria-label="
                    t('customerCredit.allocatedAmount') +
                    ' ' +
                    invoiceReference(invoice.sale_id, invoice.document_number)
                  "
                  type="text"
                  :inputmode="currency === 'USD' ? 'decimal' : 'numeric'"
                  size="lg"
                  variant="outline"
                  :disabled="busy"
                  class="w-full"
                />
              </div>
            </div>
            <div
              v-if="invoicePage > 1 || invoiceMore"
              class="mt-3 flex items-center justify-between gap-2"
            >
              <Button
                :disabled="listLoading || busy || invoicePage <= 1"
                @click="loadInvoices(invoicePage - 1)"
                >{{ t("pages.orders.previous") }}</Button
              >
              <span class="text-xs text-ink-gray-5">{{
                t("pages.orders.page", { page: invoicePage })
              }}</span>
              <Button
                :disabled="listLoading || busy || !invoiceMore"
                @click="loadInvoices(invoicePage + 1)"
                >{{ t("pages.orders.next") }}</Button
              >
            </div>
          </div>
          <div class="grid gap-4 sm:grid-cols-2">
            <label
              ><span class="label">{{ t("customerCredit.reference") }}</span
              ><TextInput
                v-model.trim="reference"
                size="lg"
                variant="outline"
                maxlength="160"
                :disabled="busy"
            /></label>
            <label
              ><span class="label">{{ t("customerCredit.note") }}</span
              ><Textarea
                v-model.trim="note"
                size="lg"
                variant="outline"
                :rows="2"
                maxlength="1000"
                :disabled="busy"
            /></label>
          </div>
          <p class="text-xs text-ink-gray-5">
            {{ t("customerCredit.collectionScope") }}
          </p>
        </form>
        <form
          v-else-if="mode === 'void' && voidTarget"
          id="customer-repayment-void"
          class="space-y-4"
          @submit.prevent="voidRepayment"
        >
          <Alert
            theme="amber"
            :title="
              t('customerCredit.voidExplanation', {
                amount: money(voidTarget.amount_minor, voidTarget.currency),
              })
            "
          />
          <label
            ><span class="label">{{ t("customerCredit.voidReason") }}</span
            ><Textarea
              v-model.trim="voidReason"
              size="lg"
              variant="outline"
              :rows="3"
              maxlength="500"
              required
              :disabled="busy"
          /></label>
        </form>
        <Alert v-if="actionError" theme="red" :title="actionError" />
      </template>
    </div>
    <template #footer>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div v-if="mode === 'repayment'" class="min-w-0">
          <p class="text-xs text-ink-gray-5">
            {{
              t("customerCredit.selectedInvoices", {
                count: selectedRows.length,
              })
            }}
          </p>
          <strong class="text-lg tabular-nums">{{
            money(repaymentTotal, currency)
          }}</strong>
        </div>
        <div class="ml-auto flex flex-wrap justify-end gap-2">
          <Button
            variant="subtle"
            size="lg"
            :disabled="busy"
            @click="mode === 'detail' ? close() : back()"
            >{{
              t(mode === "detail" ? "common.close" : "common.cancel")
            }}</Button
          >
          <Button
            v-if="
              mode === 'detail' &&
              detail &&
              !loading &&
              !store.isReadOnly &&
              hasCredit
            "
            variant="solid"
            size="lg"
            icon-left="lucide-banknote"
            @click="startRepayment"
            >{{ t("customerCredit.recordRepayment") }}</Button
          >
          <Button
            v-if="mode === 'repayment'"
            variant="solid"
            size="lg"
            type="submit"
            form="customer-repayment-form"
            :loading="busy"
            :disabled="!canSave"
            >{{ t("customerCredit.saveRepayment") }}</Button
          >
          <Button
            v-if="mode === 'void'"
            variant="solid"
            theme="red"
            size="lg"
            type="submit"
            form="customer-repayment-void"
            :loading="busy"
            :disabled="!voidReason.trim() || busy"
            >{{ t("customerCredit.voidRepayment") }}</Button
          >
        </div>
      </div>
    </template>
  </ModalPanel>
  <ComSaleDetail
    v-if="saleId"
    :open="true"
    :sale-id="saleId"
    @close="saleId = ''"
  />
</template>

<script setup lang="ts">
import {
  Alert,
  Badge,
  Button,
  Checkbox,
  LoadingText,
  Select,
  TabPanel,
  Textarea,
  TextInput,
} from "frappe-ui";
import { UserRound } from "lucide-vue-next";
import { ref } from "vue";
import DateFilter from "../../components/DateFilter.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import SettingsTabs from "../../components/SettingsTabs.vue";
import ComSaleDetail from "../sales/component/ComSaleDetail.vue";
import type { CustomerInfo } from "./customerCredit";
import { useCustomerDetail } from "./composables/useCustomerDetail";
const props = defineProps<{ open: boolean; customerId: string }>();
const emit = defineEmits<{
  close: [];
  changed: [];
  edit: [customer: CustomerInfo];
}>();
const saleId = ref("");
const {
  t,
  store,
  detail,
  loading,
  error,
  tab,
  mode,
  tabs,
  title,
  photo,
  infoRows,
  balances,
  spends,
  lastVisit,
  visitCount,
  hasCredit,
  money,
  date,
  time,
  invoiceReference,
  load,
  refresh,
  invoices,
  repayments,
  invoicePage,
  invoiceMore,
  repaymentPage,
  repaymentMore,
  listLoading,
  listError,
  loadInvoices,
  loadRepayments,
  startRepayment,
  startVoid,
  back,
  busy,
  actionError,
  currency,
  paymentType,
  paymentDate,
  paymentOptions,
  reference,
  note,
  selected,
  selectedRows,
  repaymentTotal,
  canSave,
  allPageSelected,
  toggle,
  togglePage,
  saveRepayment,
  voidTarget,
  voidReason,
  voidRepayment,
} = useCustomerDetail(props, () => emit("changed"));
function close() {
  if (!busy.value) emit("close");
}
</script>
