<template>
  <section>
    <div class="card toolbar">
      <label
        >Business date<input type="date" v-model="date" @change="load" /></label
      ><button :disabled="busy" @click="load">
        {{ busy ? "Refreshing…" : "Refresh" }}
      </button>
    </div>
    <p class="muted">
      Cloud-synced sales for this branch. Native offline sales appear after
      syncing. Open bills include all dates.
    </p>
    <p v-if="error" class="card error" role="alert">{{ error }}</p>
    <p v-else-if="!busy && !rows.length" class="card">
      No sales for this date.
    </p>
    <div v-for="row in rows" :key="row.currency" class="metrics">
      <article class="card">
        <p class="eyebrow">Net sales · {{ row.currency }}</p>
        <h2>{{ money(row.net_minor, row.currency) }}</h2>
        <p class="muted">Paid sales less reversals</p>
      </article>
      <article class="card">
        <p class="eyebrow">Completed sales</p>
        <h2>{{ row.completed_count }}</h2>
      </article>
      <article class="card">
        <p class="eyebrow">Open bills</p>
        <h2>{{ row.open_count }}</h2>
      </article>
    </div>
    <p v-if="updated" class="muted">
      Last refreshed {{ updated }} · {{ session?.timezone }}
    </p>
  </section>
</template>
<script setup lang="ts">
import { onMounted, ref } from "vue";
import { api, localDate, session } from "../api";
type Totals = {
  currency: string;
  net_minor: number;
  completed_count: number;
  open_count: number;
};
const date = ref(localDate()),
  busy = ref(false),
  error = ref(""),
  rows = ref<Totals[]>([]),
  updated = ref("");
const money = (amount: number, currency: string) =>
  new Intl.NumberFormat(undefined, { style: "currency", currency }).format(
    amount / (currency === "KHR" ? 1 : 100),
  );
async function load() {
  busy.value = true;
  error.value = "";
  try {
    rows.value = (
      await api<{ currencies: Totals[] }>(`/dashboard?date=${date.value}`)
    ).currencies;
    updated.value = new Date().toLocaleTimeString();
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e);
  } finally {
    busy.value = false;
  }
}
onMounted(load);
</script>
