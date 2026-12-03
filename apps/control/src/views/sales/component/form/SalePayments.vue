<template>
  <section :aria-label="t('saleDetail.payments')" class="min-w-0">
    <div class="mb-3 flex items-center justify-between gap-3">
      <h3
        class="m-0 flex items-center gap-2 text-sm font-semibold text-ink-gray-9"
      >
        {{ t("saleDetail.payments") }}
        <span
          v-if="paymentRows.length"
          class="text-xs font-normal text-ink-gray-5"
          >{{ paymentRows.length }}</span
        >
      </h3>
      <Button
        type="button"
        variant="outline"
        size="sm"
        :disabled="
          disabled ||
          !quote ||
          quoteLoading ||
          !context?.payment_types.length ||
          draft.payments.length >= 60 ||
          !quote.balance_minor
        "
        @click="addPayment"
      >
        <template #prefix><Plus :size="14" /></template
        >{{ t("saleForm.addPayment") }}
      </Button>
    </div>
    <div v-if="paymentRows.length" class="divide-y divide-outline-gray-1">
      <div
        v-for="payment in visiblePaymentRows"
        :key="payment.key"
        class="flex min-w-0 items-center gap-3 py-3 first:pt-0"
      >
        <span
          class="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-surface-gray-2 text-ink-gray-5"
          ><CreditCard :size="15"
        /></span>
        <div class="min-w-0 flex-1">
          <div class="flex flex-wrap items-center gap-2">
            <span class="truncate text-sm font-medium text-ink-gray-8">{{
              payment.method
            }}</span>
            <Badge
              v-if="payment.draft"
              :label="t('saleForm.unsavedPayment')"
              theme="amber"
              size="sm"
            />
          </div>
          <p
            class="mb-0 mt-0.5 truncate text-xs text-ink-gray-5"
            :title="payment.reference || undefined"
          >
            {{ payment.date
            }}<template v-if="payment.reference">
              · {{ payment.reference }}</template
            >
          </p>
        </div>
        <span
          class="shrink-0 text-sm font-medium tabular-nums text-ink-gray-9"
          >{{ paymentMoney(payment.amountMinor, payment.currency) }}</span
        >
        <div v-if="payment.draft" class="flex shrink-0 items-center">
          <Button
            type="button"
            variant="ghost"
            icon="lucide-pencil"
            :aria-label="t('saleForm.editPayment')"
            :disabled="disabled || !quote || quoteLoading"
            @click="editPayment(payment.draft)"
          />
          <Button
            type="button"
            variant="ghost"
            theme="red"
            icon="lucide-trash-2"
            :aria-label="t('saleForm.removePayment')"
            :disabled="disabled"
            @click="removePayment(payment.key)"
          />
        </div>
      </div>
    </div>
    <p
      v-else
      class="m-0 rounded-lg bg-surface-gray-1 px-3 py-4 text-sm text-ink-gray-5"
    >
      {{ t("saleForm.noPaymentsShort") }}
    </p>
    <Button
      v-if="hiddenPaymentCount || showPaymentHistory"
      type="button"
      variant="ghost"
      class="mt-2"
      :aria-expanded="showPaymentHistory"
      @click="showPaymentHistory = !showPaymentHistory"
    >
      {{
        showPaymentHistory
          ? t("saleForm.fewerPayments")
          : t("saleForm.morePayments", { count: hiddenPaymentCount })
      }}
    </Button>
    <p
      v-if="!context?.payment_types.length"
      class="mb-0 mt-2 text-xs text-ink-gray-5"
    >
      {{ t("saleForm.noPaymentTypes") }}
    </p>
  </section>
</template>
<script setup lang="ts">
import { Badge, Button } from "frappe-ui";
import { CreditCard, Plus } from "lucide-vue-next";
import { useSaleFormContext } from "../../composables/useSaleForm";
const {
  t,
  draft,
  context,
  disabled,
  quote,
  quoteLoading,
  paymentRows,
  visiblePaymentRows,
  hiddenPaymentCount,
  showPaymentHistory,
  addPayment,
  editPayment,
  removePayment,
  paymentMoney,
} = useSaleFormContext();
</script>
