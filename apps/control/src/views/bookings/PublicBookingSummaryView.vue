<script setup lang="ts">
import { onMounted, onScopeDispose, ref, watch } from "vue";
import { useRoute } from "vue-router";
import { Button, LoadingText } from "frappe-ui";
import type { SharedBooking } from "../../../../../shared/bookingShares";
import BookingPrintSheet from "./BookingPrintSheet.vue";
import { useBookingText } from "./bookingLabels";

const route = useRoute();
const booking = ref<SharedBooking | null>(null);
const loading = ref(true);
const { t } = useBookingText();
let controller: AbortController | undefined;

async function load() {
  controller?.abort();
  const request = new AbortController();
  controller = request;
  booking.value = null;
  loading.value = true;
  try {
    const token = route.params.token;
    if (typeof token !== "string" || !/^[a-f0-9]{64}$/.test(token)) return;
    const api = import.meta.env.VITE_API_BASE_URL || "http://localhost:8787";
    const response = await fetch(api + "/api/public/booking-shares/" + token, {
      signal: request.signal,
      credentials: "omit",
      referrerPolicy: "no-referrer",
      cache: "no-store",
    });
    if (!response.ok) return;
    const value: SharedBooking = await response.json();
    if (!request.signal.aborted) booking.value = value;
  } catch {
    // An unavailable or expired link uses the same safe public message.
  } finally {
    if (!request.signal.aborted) loading.value = false;
  }
}

const meta: HTMLMetaElement[] = [];
onMounted(() => {
  for (const [name, content] of [
    ["robots", "noindex,nofollow,noarchive"],
    ["referrer", "no-referrer"],
  ]) {
    const tag = document.createElement("meta");
    tag.name = name;
    tag.content = content;
    document.head.appendChild(tag);
    meta.push(tag);
  }
  void load();
});
watch(() => route.params.token, load);
onScopeDispose(() => {
  controller?.abort();
  meta.forEach((tag) => tag.remove());
});
</script>

<template>
  <main
    class="min-h-screen bg-surface-gray-1 p-3 sm:p-8"
    :lang="booking?.locale"
  >
    <div
      class="mx-auto max-w-3xl rounded-xl border border-outline-gray-2 bg-white p-4 shadow-sm sm:p-8"
    >
      <LoadingText
        v-if="loading"
        :text="t('Loading booking…', 'កំពុងផ្ទុកការកក់…')"
      />
      <BookingPrintSheet
        v-else-if="booking"
        :booking="booking.booking"
        :business="booking.business"
        :timezone="booking.timezone"
        :locale="booking.locale"
      />
      <div v-else class="grid justify-items-center gap-3 py-12 text-center">
        <h1 class="text-xl-semibold">
          {{ t("Booking link unavailable", "តំណការកក់មិនអាចប្រើបាន") }}
        </h1>
        <p class="text-sm text-ink-gray-6">
          {{
            t(
              "The link may have expired. Contact the business for a new link.",
              "តំណនេះប្រហែលជាផុតកំណត់។ សូមទាក់ទងអាជីវកម្មដើម្បីទទួលតំណថ្មី។",
            )
          }}
        </p>
        <Button
          variant="outline"
          :label="t('Try again', 'សាកម្ដងទៀត')"
          @click="load"
        />
      </div>
    </div>
  </main>
</template>
