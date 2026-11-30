<template>
  <main>
    <header class="top">
      <div>
        <p class="eyebrow">eMenu · POS Apps</p>
        <h1>
          {{
            session?.adapter === "bookings"
              ? "Bookings"
              : session?.adapter === "dashboard"
                ? "Sales dashboard"
                : "Opening app"
          }}
        </h1>
        <p v-if="session" class="muted">
          {{ session.branchName }} · {{ session.displayName }}
        </p>
      </div>
      <button v-if="session" @click="close">Close app</button>
    </header>
    <div v-if="error" class="card error" role="alert">
      <h2>App unavailable</h2>
      <p>{{ error }}</p>
      <button @click="start">Try again</button>
    </div>
    <p v-else-if="!session" class="card" role="status">
      Connecting securely to POS…
    </p>
    <Bookings v-else-if="session.adapter === 'bookings'" />
    <Dashboard v-else />
  </main>
</template>
<script setup lang="ts">
import { onMounted, onUnmounted, ref } from "vue";
import { api, authenticate, close, session } from "./api";
import Bookings from "./apps/Bookings.vue";
import Dashboard from "./apps/Dashboard.vue";
const error = ref("");
let timer: ReturnType<typeof setInterval>;
async function start() {
  error.value = "";
  try {
    await authenticate();
  } catch (e) {
    session.value = null;
    error.value = e instanceof Error ? e.message : String(e);
  }
}
onMounted(() => {
  void start();
  timer = setInterval(async () => {
    if (!session.value) return;
    try {
      session.value = await api("/session");
    } catch (e) {
      session.value = null;
      error.value = e instanceof Error ? e.message : String(e);
    }
  }, 30000);
});
onUnmounted(() => clearInterval(timer));
</script>
