<template>
  <div class="grid gap-6">
    <header>
      <p class="label">POS platform</p>
      <h1 class="display text-4xl font-extrabold">Mini apps</h1>
      <p class="text-black/55">
        Host web features separately and choose which branches can open them
        from POS.
      </p>
    </header>
    <section class="panel p-6">
      <div class="flex justify-between gap-3">
        <h2 class="display m-0 text-xl font-bold">App catalog</h2>
        <button class="btn-primary" @click="edit()">Add mini app</button>
      </div>
      <p v-if="loading" role="status">Loading mini apps…</p>
      <ul class="divide-y divide-black/10 p-0">
        <li
          v-for="app in apps"
          :key="app.id"
          class="flex list-none flex-wrap items-center gap-4 py-4"
        >
          <div class="min-w-0 flex-1">
            <strong>{{ app.name }}</strong>
            <p class="m-0 text-sm text-black/55">
              {{ app.adapter }} · {{ app.enabled ? "Enabled" : "Disabled" }} ·
              {{ app.enabled_branches }} branches
            </p>
            <p class="m-0 break-all text-xs text-black/50">
              {{ app.entry_url }}
            </p>
          </div>
          <button class="btn-soft" @click="edit(app)">Edit</button>
        </li>
      </ul>
      <p v-if="!loading && !error && !apps.length">No mini apps yet.</p>
    </section>
    <form
      v-if="draft"
      class="panel grid max-w-3xl gap-4 p-6"
      @submit.prevent="save"
    >
      <h2 class="display m-0 text-xl font-bold">
        {{ editing ? "Edit mini app" : "New mini app" }}
      </h2>
      <div class="grid gap-4 sm:grid-cols-2">
        <label
          ><span class="label">App ID</span
          ><input
            class="input"
            v-model="draft.id"
            pattern="[a-z][a-z0-9-]{1,49}"
            required
            :readonly="editing"
        /></label>
        <label
          ><span class="label">Name</span
          ><input
            class="input"
            v-model.trim="draft.name"
            required
            maxlength="80"
        /></label>
      </div>
      <label
        ><span class="label">Description</span
        ><textarea class="input" v-model="draft.description" maxlength="500" />
      </label>
      <label
        ><span class="label">API adapter</span
        ><select class="input" v-model="draft.adapter">
          <option value="bookings">Bookings</option>
          <option value="dashboard">Sales dashboard (read only)</option>
        </select></label
      >
      <label
        ><span class="label">Hosted entry URL</span
        ><input
          class="input"
          type="url"
          v-model.trim="draft.entryUrl"
          required
          placeholder="https://bookings.example.com/bookings"
      /></label>
      <p class="m-0 text-sm text-black/55">
        Use your own hosted app on a separate HTTPS origin for each app.
        Loopback HTTP is allowed when configuring locally. The web app must
        proxy its API on the same origin.
      </p>
      <label
        ><span class="label">Display order</span
        ><input
          class="input"
          type="number"
          min="0"
          step="1"
          v-model.number="draft.displayOrder"
          required
      /></label>
      <label class="flex gap-2 font-bold"
        ><input type="checkbox" v-model="draft.enabled" /> Enable this app
        globally</label
      >
      <p class="m-0 text-sm text-black/55">
        Branches also need permission in Business detail → Branches → Mini apps.
        Disabling or changing this app ends existing app sessions.
      </p>
      <div class="flex gap-2">
        <button class="btn-primary" :disabled="saving">
          {{ saving ? "Saving…" : "Save mini app" }}</button
        ><button type="button" class="btn-soft" @click="draft = null">
          Cancel
        </button>
      </div>
    </form>
    <div v-if="error" role="alert" class="text-red-700">
      <p>{{ error }}</p>
      <button class="btn-soft" @click="load">Try again</button>
    </div>
    <p v-if="notice" role="status" class="text-emerald-700">{{ notice }}</p>
  </div>
</template>
<script setup lang="ts">
import { onMounted, ref } from "vue";
import { api } from "../api";
type App = {
  id: string;
  name: string;
  description: string;
  adapter: string;
  entry_url: string;
  enabled: number;
  display_order: number;
  enabled_branches: number;
};
const apps = ref<App[]>([]),
  loading = ref(false),
  saving = ref(false),
  error = ref(""),
  notice = ref(""),
  editing = ref(false);
const draft = ref<{
  id: string;
  name: string;
  description: string;
  adapter: string;
  entryUrl: string;
  enabled: boolean;
  displayOrder: number;
} | null>(null);
async function load() {
  loading.value = true;
  error.value = "";
  try {
    apps.value = (await api<{ apps: App[] }>("/api/super/mini-apps")).apps;
  } catch (e) {
    error.value = String(e instanceof Error ? e.message : e);
  } finally {
    loading.value = false;
  }
}
function edit(app?: App) {
  editing.value = !!app;
  notice.value = "";
  draft.value = app
    ? {
        ...app,
        entryUrl: app.entry_url,
        enabled: !!app.enabled,
        displayOrder: app.display_order,
      }
    : {
        id: "",
        name: "",
        description: "",
        adapter: "bookings",
        entryUrl: "",
        enabled: false,
        displayOrder: 0,
      };
}
async function save() {
  if (!draft.value) return;
  saving.value = true;
  error.value = "";
  try {
    await api(
      "/api/super/mini-apps" + (editing.value ? "/" + draft.value.id : ""),
      {
        method: editing.value ? "PUT" : "POST",
        body: JSON.stringify(draft.value),
      },
    );
    draft.value = null;
    await load();
    notice.value = "Mini app saved.";
  } catch (e) {
    error.value = String(e instanceof Error ? e.message : e);
  } finally {
    saving.value = false;
  }
}
onMounted(load);
</script>
