<template>
  <section>
    <div class="card toolbar">
      <label>From<input type="date" v-model="from" /></label
      ><label>To<input type="date" v-model="to" /></label
      ><button :disabled="busy" @click="load(1)">Refresh</button
      ><button @click="calendar = !calendar">
        {{ calendar ? "List view" : "Calendar view" }}
      </button>
    </div>
    <p v-if="!session?.canManage" class="muted">
      You have read-only booking access.
    </p>
    <p v-if="error" class="card error" role="alert">{{ error }}</p>
    <p v-if="busy" role="status">Loading bookings…</p>
    <template v-else>
      <p v-if="!bookings.length" class="card">
        No bookings in this date range.
      </p>
      <div :class="calendar ? 'calendar' : ''">
        <section v-for="[day, items] in groups" :key="day" class="day">
          <h2 v-if="calendar">{{ day }}</h2>
          <button
            v-for="booking in items"
            :key="booking.id"
            class="booking card"
            @click="open(booking.id)"
          >
            <strong>{{ booking.guestName || booking.guestPhone || booking.id }}</strong
            ><span
              >{{ booking.arrivalDate }} · {{ booking.arrivalTime }} ·
              {{ booking.pax }} guests</span
            ><span class="badge">{{ booking.status }}</span>
          </button>
        </section>
      </div>
      <div class="toolbar">
        <button :disabled="page === 1" @click="load(page - 1)">Previous</button
        ><span>Page {{ page }}</span
        ><button :disabled="!hasMore" @click="load(page + 1)">Next</button>
      </div>
    </template>
    <div v-if="detail" class="overlay" @click.self="detail = null">
      <section
        class="card dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby="booking-title"
      >
        <div class="toolbar">
          <h2 id="booking-title">{{ detail.guestName || detail.guestPhone || detail.id }}</h2>
          <button @click="detail = null">Close</button>
        </div>
        <p>{{ detail.id }}</p>
        <p>
          {{ detail.arrivalDate }} · {{ detail.arrivalTime }} ·
          {{ detail.pax }} guests
        </p>
        <p class="badge">{{ detail.status }}</p>
        <p>
          <a :href="`tel:${detail.guestPhone}`">{{ detail.guestPhone }}</a>
        </p>
        <p>{{ detail.preferenceText || detail.preference }}</p>
        <p>{{ detail.note }}</p>
        <div v-if="session?.canManage" class="toolbar">
          <button
            v-for="status in actions"
            :key="status"
            :disabled="saving"
            @click="changeStatus(status)"
          >
            {{ status }}
          </button>
        </div>
        <form
          v-if="session?.canManage && detail.status === 'confirmed'"
          @submit.prevent="assign"
        >
          <label
            >Assigned table<select v-model="selectedTable">
              <option value="">Unassigned</option>
              <option v-for="table in tables" :key="table.id" :value="table.id">
                {{ table.groupName }} · {{ table.label }}
              </option>
            </select></label
          ><button :disabled="saving">Save table</button>
        </form>
        <p v-if="detailError" class="error" role="alert">{{ detailError }}</p>
      </section>
    </div>
  </section>
</template>
<script setup lang="ts">
import { computed, onMounted, ref } from "vue";
import {
  bookingStatusActions,
  type BookingStatus,
} from "../../../../shared/booking";
import { api, localDate, session } from "../api";
type Booking = {
  id: string;
  guestName: string;
  guestPhone?: string;
  arrivalDate: string;
  arrivalTime: string;
  pax: number;
  status: BookingStatus;
  preferenceText?: string;
  preference?: string;
  note?: string;
  tableId?: string | null;
};
type Table = { id: string; label: string; groupName: string };
const from = ref(localDate()),
  to = ref(localDate()),
  busy = ref(false),
  saving = ref(false),
  error = ref(""),
  detailError = ref(""),
  calendar = ref(false),
  bookings = ref<Booking[]>([]),
  detail = ref<Booking | null>(null),
  tables = ref<Table[]>([]),
  selectedTable = ref(""),
  page = ref(1),
  hasMore = ref(false);
const groups = computed(() => {
  const result = new Map<string, Booking[]>();
  for (const item of bookings.value) {
    const key = calendar.value ? item.arrivalDate : "all";
    result.set(key, [...(result.get(key) || []), item]);
  }
  return [...result];
});
const actions = computed(() =>
  detail.value ? bookingStatusActions(detail.value.status) : [],
);
async function load(next = page.value) {
  busy.value = true;
  error.value = "";
  try {
    const data = await api<{ bookings: Booking[]; hasMore: boolean }>(
      `/bookings?from=${from.value}&to=${to.value}&page=${next}`,
    );
    bookings.value = data.bookings;
    hasMore.value = data.hasMore;
    page.value = next;
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e);
  } finally {
    busy.value = false;
  }
}
async function open(id: string) {
  detailError.value = "";
  try {
    const data = await api<{ booking: Booking; tableOptions: Table[] }>(
      `/bookings/${id}`,
    );
    detail.value = data.booking;
    tables.value = data.tableOptions;
    selectedTable.value = data.booking.tableId || "";
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e);
  }
}
async function changeStatus(status: BookingStatus) {
  if (!detail.value) return;
  saving.value = true;
  try {
    await api(`/bookings/${detail.value.id}/status`, {
      method: "PATCH",
      body: JSON.stringify({ expectedStatus: detail.value.status, status }),
    });
    await open(detail.value.id);
    await load();
  } catch (e) {
    detailError.value = e instanceof Error ? e.message : String(e);
  } finally {
    saving.value = false;
  }
}
async function assign() {
  if (!detail.value) return;
  saving.value = true;
  try {
    await api(`/bookings/${detail.value.id}/table`, {
      method: "PATCH",
      body: JSON.stringify({
        expectedTableId: detail.value.tableId ?? null,
        tableId: selectedTable.value || null,
      }),
    });
    await open(detail.value.id);
  } catch (e) {
    detailError.value = e instanceof Error ? e.message : String(e);
  } finally {
    saving.value = false;
  }
}
onMounted(() => load(1));
</script>
