<template>
  <article
    class="emenu-invoice"
    :class="'emenu-invoice--' + format"
    :data-paper="format === 'a5' ? 'A5' : 'A4'"
  >
    <header class="invoice-header">
      <div class="invoice-business">
        <img
          v-if="logo"
          :src="logo"
          referrerpolicy="no-referrer"
          alt=""
          class="invoice-logo"
        />
        <div>
          <h1>{{ business.name }}</h1>
          <p v-if="business.address" class="invoice-address">
            {{ business.address }}
          </p>
          <p v-if="business.phone">{{ business.phone }}</p>
          <p v-if="business.email">{{ business.email }}</p>
        </div>
      </div>
      <div class="invoice-title">
        <h2>{{ title }}</h2>
        <p class="invoice-reference">{{ reference }}</p>
        <span class="invoice-status">{{ status }}</span>
      </div>
    </header>
    <dl class="invoice-information">
      <div v-for="item in information" :key="item.label">
        <dt>{{ item.label }}</dt>
        <dd>{{ item.value }}</dd>
      </div>
    </dl>
    <table class="invoice-items">
      <colgroup>
        <col class="invoice-col-index" />
        <col />
        <col class="invoice-col-quantity" />
        <col class="invoice-col-price" />
        <col v-if="format === 'tax'" class="invoice-col-price" />
        <col class="invoice-col-total" />
      </colgroup>
      <thead>
        <tr>
          <th>#</th>
          <th>{{ t("saleDetail.invoiceDescription") }}</th>
          <th class="invoice-number">{{ t("saleDetail.invoiceQuantity") }}</th>
          <th class="invoice-number">{{ t("saleDetail.invoiceUnitPrice") }}</th>
          <th v-if="format === 'tax'" class="invoice-number">
            {{ t("sales.columns.discount") }}
          </th>
          <th class="invoice-number">
            {{
              t(
                format === "tax"
                  ? "saleDetail.invoiceNetAmount"
                  : "saleDetail.invoiceAmount",
              )
            }}
          </th>
        </tr>
      </thead>
      <tbody>
        <tr v-for="(line, index) in detail.lines" :key="line.id">
          <td>{{ index + 1 }}</td>
          <td>
            <strong>{{ line.product_name }}</strong>
            <p
              v-if="line.portion_name || line.product_code"
              class="invoice-item-meta"
            >
              {{
                [line.portion_name, line.product_code]
                  .filter(Boolean)
                  .join(" · ")
              }}
            </p>
            <p v-if="modifiers(line)" class="invoice-item-meta">
              {{ modifiers(line) }}
            </p>
            <p v-if="line.note" class="invoice-item-note">{{ line.note }}</p>
            <span v-if="line.is_free" class="invoice-item-meta">{{
              t("saleDetail.complimentary")
            }}</span>
          </td>
          <td class="invoice-number">
            {{ line.quantity }}<span v-if="line.unit"> {{ line.unit }}</span>
          </td>
          <td class="invoice-number">{{ money(line.unit_price_minor) }}</td>
          <td v-if="format === 'tax'" class="invoice-number">
            {{ money(line.discount_minor) }}
          </td>
          <td class="invoice-number">{{ money(amount(line)) }}</td>
        </tr>
      </tbody>
    </table>
    <p v-if="!detail.lines.length" class="invoice-empty">
      {{ t("saleDetail.noItems") }}
    </p>
    <div class="invoice-bottom">
      <section class="invoice-notes">
        <template v-if="sale.note"
          ><h3>{{ t("sales.columns.note") }}</h3>
          <p>{{ sale.note }}</p></template
        >
        <p v-if="sale.tax_mode === 'inclusive'">
          {{ t("saleDetail.taxIncluded") }}
        </p>
        <template v-if="payments.length"
          ><h3>{{ t("saleDetail.payments") }}</h3>
          <p v-for="payment in detail.payments" :key="payment.id">
            <span v-if="payment.payment_date"
              >{{ payment.payment_date }} · </span
            >{{ payment.payment_type_name }} ·
            {{ t("saleDetail.paymentEntries." + payment.entry_type) }} ·
            {{ money(payment.amount_minor, payment.currency)
            }}<span v-if="payment.reference"> · {{ payment.reference }}</span>
          </p>
          <p
            v-for="payment in payments"
            :key="payment.currency"
            class="invoice-payment-total"
          >
            {{ t("saleDetail.netReceived") }} ({{ payment.currency }}):
            {{ money(payment.amount, payment.currency) }}
          </p></template
        >
      </section>
      <dl class="invoice-totals">
        <div
          v-for="(row, index) in totals"
          :key="index"
          :class="{
            'invoice-grand-total': row.emphasis,
            'invoice-total-detail': row.nested,
          }"
        >
          <dt>{{ row.label }}</dt>
          <dd>{{ money(row.value) }}</dd>
        </div>
      </dl>
    </div>
    <div v-if="format === 'tax'" class="invoice-signatures">
      <div>
        <span>{{ t("saleDetail.customerSignature") }}</span>
      </div>
      <div>
        <span>{{ t("saleDetail.authorizedSignature") }}</span>
      </div>
    </div>
    <footer class="invoice-footer">
      <p>{{ t("saleDetail.invoiceThanks") }}</p>
      <p>{{ sale.profile_name }} · {{ sale.timezone }}</p>
    </footer>
  </article>
</template>
<script setup lang="ts">
import type { InvoiceDocumentProps } from "../invoiceDocument";
import { useInvoiceDocument } from "../composables/useInvoiceDocument";
const props = defineProps<InvoiceDocumentProps>();
const {
  t,
  sale,
  title,
  reference,
  issuedAt,
  status,
  totals,
  payments,
  table,
  logo,
  money,
  amount,
  modifiers,
  information,
} = useInvoiceDocument(props);
</script>
