<template>
  <section
    :aria-label="t('saleForm.totals')"
    :aria-busy="quoteLoading"
    aria-live="polite"
    class="rounded-xl bg-surface-gray-1 p-4 sm:p-5"
  >
    <dl class="m-0 space-y-2.5 text-sm">
      <div class="flex justify-between gap-3 text-ink-gray-6">
        <dt>{{ t("sales.columns.subtotal") }}</dt>
        <dd class="m-0 tabular-nums">
          {{ quote ? money(quote.totals.subtotal_minor) : "—" }}
        </dd>
      </div>
      <div
        v-if="itemDiscountMinor"
        class="flex justify-between gap-3 text-ink-gray-6"
      >
        <dt>{{ t("saleForm.itemDiscounts") }}</dt>
        <dd class="m-0 tabular-nums">
          {{ money(-itemDiscountMinor) }}
        </dd>
      </div>
      <SaleBillDiscountControl />
      <SaleTaxControl />
      <div
        class="flex justify-between gap-3 border-t border-outline-gray-2 pt-3 text-base font-semibold text-ink-gray-9"
      >
        <dt>{{ t("saleDetail.billTotal") }}</dt>
        <dd class="m-0 tabular-nums">
          {{
            quote
              ? money(quote.totals.payable_minor ?? quote.totals.total_minor)
              : "—"
          }}
        </dd>
      </div>
      <div
        v-if="(quote?.paid_minor ?? record?.paid_minor ?? 0) > 0"
        class="flex justify-between gap-3 text-ink-gray-6"
      >
        <dt>{{ t("saleForm.amountPaid") }}</dt>
        <dd class="m-0 tabular-nums">
          {{ money(quote?.paid_minor ?? record?.paid_minor ?? 0) }}
        </dd>
      </div>
      <div
        class="flex justify-between gap-3 border-t border-outline-gray-2 pt-3 text-base font-semibold text-ink-gray-9"
      >
        <dt>{{ t("saleForm.balanceDue") }}</dt>
        <dd class="m-0 tabular-nums">
          {{
            quote
              ? money(quote.balance_minor)
              : record && !quoteLoading
                ? money(record.balance_minor)
                : "—"
          }}
        </dd>
      </div>
    </dl>
    <LoadingText
      v-if="quoteLoading"
      :text="t('saleForm.calculating')"
      class="mt-3 text-xs"
    />
  </section>
</template>
<script setup lang="ts">
import { LoadingText } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SaleTaxControl from "./SaleTaxControl.vue";
import SaleBillDiscountControl from "./SaleBillDiscountControl.vue";
const { t, quote, quoteLoading, record, money, itemDiscountMinor } =
  useSaleFormContext();
</script>
