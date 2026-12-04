<script setup lang="ts">
import { computed } from "vue";
import {
  formatQuoteMoney,
  quoteAmounts,
} from "../../../../../shared/bookingQuote";
import type {
  BookingPrintBusiness,
  SharedBooking,
} from "../../../../../shared/bookingShares";
import { formatBusinessDate, parseSaleTimestamp } from "../../utils/salesTable";
import { statuses, useBookingText } from "./bookingLabels";
import type { EditorSeed } from "./useBookings";
import "./booking-print.css";

const props = defineProps<{
  booking: EditorSeed;
  business: BookingPrintBusiness;
  timezone: string;
  locale?: SharedBooking["locale"];
}>();
const { t: translate } = useBookingText();
const t = (en: string, km: string) =>
  props.locale ? (props.locale === "km" ? km : en) : translate(en, km);

const logo = computed(() => {
  const url = props.business.logoUrl || "";
  return /^(https?:\/\/|\/[^/])/i.test(url) ? url : "";
});
const arrivalDate = computed(() =>
  formatBusinessDate(props.booking.arrivalDate || ""),
);
const party = computed(
  () =>
    props.booking.pax ??
    (props.booking.adults ?? 0) + (props.booking.children ?? 0),
);
const adults = computed(
  () => props.booking.adults ?? party.value - (props.booking.children ?? 0),
);
const contact = computed(() =>
  [props.business.phone, props.business.email].filter(Boolean).join(" · "),
);
const departure = computed(() => {
  const date = parseSaleTimestamp(props.booking.estimateAt);
  if (!date) return "";
  const clock = new Intl.DateTimeFormat("en-GB", {
    timeZone: props.timezone,
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  });
  const calendar = new Intl.DateTimeFormat("en-GB", {
    timeZone: props.timezone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  const day = calendar.format(date);
  return day === arrivalDate.value
    ? clock.format(date)
    : day + " · " + clock.format(date);
});
const customerStatus = computed(() => {
  const value = props.booking.status;
  if (value === "requested") return t("Pending confirmation", "រង់ចាំការបញ្ជាក់");
  return value ? t(...statuses[value]) : "";
});
const menu = computed(() =>
  (props.booking.quote || []).map((line) => {
    const amount = quoteAmounts(line);
    return {
      name: line.productName,
      quantity: line.quantity,
      description: [
        line.portionName,
        ...(line.modifiers || []).map((modifier) => modifier.name),
      ]
        .filter(Boolean)
        .join(" · "),
      total: amount ? formatQuoteMoney(amount.total, line.currency) : "",
    };
  }),
);
</script>

<template>
  <article class="booking-print-sheet">
    <header class="booking-print-header">
      <img
        v-if="logo"
        class="booking-print-logo"
        :src="logo"
        alt=""
        referrerpolicy="no-referrer"
      />
      <div>
        <p v-if="business.name" class="booking-print-business">
          {{ business.name }}
        </p>
        <h1>{{ t("Booking summary", "សេចក្ដីសង្ខេបការកក់") }}</h1>
      </div>
      <span
        v-if="customerStatus"
        class="booking-print-status"
        :data-status="booking.status"
        >{{ customerStatus }}</span
      >
    </header>

    <section
      class="booking-print-visit"
      :aria-label="t('Visit details', 'ព័ត៌មាននៃការមកដល់')"
    >
      <dl>
        <div>
          <dt>{{ t("Arrival date", "ថ្ងៃមកដល់") }}</dt>
          <dd>{{ arrivalDate }}</dd>
        </div>
        <div>
          <dt>{{ t("Arrival time", "ម៉ោងមកដល់") }}</dt>
          <dd>{{ booking.arrivalTime }}</dd>
        </div>
        <div>
          <dt>{{ t("Guests", "ភ្ញៀវ") }}</dt>
          <dd>
            {{ party }}
            <span
              v-if="booking.children && booking.children > 0"
              class="booking-print-party"
            >
              {{ adults }}
              {{
                adults === 1
                  ? t("adult", "មនុស្សពេញវ័យ")
                  : t("adults", "មនុស្សពេញវ័យ")
              }}
              · {{ booking.children }}
              {{
                booking.children === 1
                  ? t("child", "កុមារ")
                  : t("children", "កុមារ")
              }}
            </span>
          </dd>
        </div>
      </dl>
    </section>

    <dl class="booking-print-details">
      <div class="booking-print-reference-field">
        <dt>{{ t("Booking reference", "លេខកូដការកក់") }}</dt>
        <dd class="booking-print-reference">{{ booking.id }}</dd>
      </div>
      <div v-if="booking.branchName">
        <dt>{{ t("Branch", "សាខា") }}</dt>
        <dd>{{ booking.branchName }}</dd>
      </div>
      <div v-if="booking.guestName || booking.guestPhone">
        <dt>{{ t("Guest", "ភ្ញៀវ") }}</dt>
        <dd>
          {{ booking.guestName || booking.guestPhone }}
          <span
            v-if="booking.guestName && booking.guestPhone"
            class="booking-print-guest-phone"
            >{{ booking.guestPhone }}</span
          >
        </dd>
      </div>
      <div v-if="departure">
        <dt>{{ t("Estimated departure", "ម៉ោងចេញប៉ាន់ស្មាន") }}</dt>
        <dd>{{ departure }}</dd>
      </div>
    </dl>

    <section v-if="booking.note" class="booking-print-request">
      <h2>{{ t("Guest request", "សំណើភ្ញៀវ") }}</h2>
      <p>{{ booking.note }}</p>
    </section>

    <section v-if="menu.length" class="booking-print-menu">
      <h2>{{ t("Menu selections", "មុខម្ហូបដែលបានជ្រើស") }}</h2>
      <table>
        <thead>
          <tr>
            <th scope="col">{{ t("Item", "មុខម្ហូប") }}</th>
            <th scope="col">{{ t("Qty", "ចំនួន") }}</th>
            <th scope="col">{{ t("Amount", "ចំនួនទឹកប្រាក់") }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="(line, index) in menu" :key="index">
            <td>
              <strong>{{ line.name }}</strong>
              <span v-if="line.description">{{ line.description }}</span>
            </td>
            <td>{{ line.quantity }}</td>
            <td>{{ line.total }}</td>
          </tr>
        </tbody>
      </table>
    </section>
    <footer v-if="contact" class="booking-print-contact">
      <strong>{{ t("Contact", "ទំនាក់ទំនង") }}</strong>
      <span>{{ contact }}</span>
    </footer>
  </article>
</template>
