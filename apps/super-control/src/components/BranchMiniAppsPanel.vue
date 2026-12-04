<template>
  <section :aria-label="`Mini apps for ${branchName}`">
    <p class="text-sm text-black/55">
      Only Super Control can change these permissions. They are independent of
      Control sidebar settings. The operator’s POS and app permissions still
      apply.
    </p>
    <p v-if="loading" role="status">Loading mini apps…</p>
    <div
      v-for="app in apps"
      :key="app.id"
      class="my-3 flex flex-wrap items-center gap-3 rounded-2xl border border-black/10 p-4"
    >
      <div class="min-w-0 flex-1">
        <strong>{{ app.name }}</strong>
        <p class="m-0 text-sm text-black/55">{{ app.description }}</p>
        <p v-if="!app.enabled" class="m-0 text-sm text-amber-700">
          Disabled in the global catalog
        </p>
      </div>
      <label class="flex gap-2 font-bold"
        ><input
          type="checkbox"
          :checked="!!app.branch_enabled"
          :disabled="saving"
          @change="set(app, ($event.target as HTMLInputElement).checked)"
        />
        Enabled for branch</label
      >
    </div>
    <p v-if="!loading && !apps.length">
      Add an app in the Mini apps catalog first.
    </p>
    <RouterLink class="btn-soft" to="/mini-apps">Manage app catalog</RouterLink>
    <p v-if="error" class="text-red-700" role="alert">{{ error }}</p>
    <p v-if="notice" class="text-emerald-700" role="status">{{ notice }}</p>
  </section>
</template>
<script setup lang="ts">
import { onMounted, ref, watch } from "vue";
import { api } from "../api";
const emit = defineEmits<{ "busy-change": [busy: boolean] }>();
const props = defineProps<{
  businessId: string;
  branchId: string;
  branchName: string;
}>();
type App = {
  id: string;
  name: string;
  description: string;
  enabled: number;
  branch_enabled: number;
};
const apps = ref<App[]>([]),
  loading = ref(false),
  saving = ref(false),
  error = ref(""),
  notice = ref("");
const base = `/api/super/businesses/${props.businessId}/branches/${props.branchId}/mini-apps`;
async function load() {
  loading.value = true;
  try {
    apps.value = (await api<{ apps: App[] }>(base)).apps;
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e);
  } finally {
    loading.value = false;
  }
}
async function set(app: App, enabled: boolean) {
  saving.value = true;
  error.value = "";
  notice.value = "";
  try {
    await api(base + "/" + app.id, {
      method: "PUT",
      body: JSON.stringify({ enabled }),
    });
    app.branch_enabled = Number(enabled);
    notice.value = `${app.name} ${enabled ? "enabled" : "disabled"} for this branch.`;
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e);
    await load();
  } finally {
    saving.value = false;
  }
}
onMounted(load);
watch(saving, (value) => emit("busy-change", value), { flush: "sync" });
</script>
