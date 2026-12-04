<template>
  <section class="min-w-0" :aria-label="`POS features for ${branchName}`">
    <p class="text-sm text-black/55">
      Applies to every POS register in this branch. Plan, register profile, and
      staff permissions still apply.
    </p>
    <p v-if="loading" role="status">Loading POS features…</p>
    <form v-if="draft" class="grid gap-4" @submit.prevent="save">
      <fieldset
        class="m-0 grid gap-2 border-0 p-0 sm:grid-cols-2"
        :disabled="saving"
      >
        <label
          v-for="[key, label] in options"
          :key="key"
          class="flex items-center gap-3 rounded-xl border border-black/10 p-3 font-bold"
        >
          <input v-model="draft[key]" type="checkbox" />
          {{ label }}
        </label>
      </fieldset>
      <button
        class="btn-primary justify-self-start"
        type="submit"
        :disabled="saving || !Object.keys(changes).length"
      >
        {{ saving ? "Saving…" : "Save POS features" }}
      </button>
    </form>
    <p v-if="error" class="text-sm text-red-700" role="alert">{{ error }}</p>
    <button v-if="error && !draft" class="btn-soft" type="button" @click="load">
      Retry
    </button>
    <p v-if="saved" class="text-sm text-emerald-700" role="status">
      POS features saved.
    </p>
  </section>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue";
import type { PosFeatureSetting } from "../../../../shared/posFeatureSetting";
import { api } from "../api";

const emit = defineEmits<{ "busy-change": [busy: boolean] }>();
const props = defineProps<{
  businessId: string;
  branchId: string;
  branchName: string;
}>();
const options = [
  ["booking", "Booking"],
  ["online_order", "Online Order"],
  ["customer_display", "Customer Display"],
  ["manage", "Manage"],
] as const satisfies readonly (readonly [keyof PosFeatureSetting, string])[];
const endpoint = `/api/super/businesses/${encodeURIComponent(props.businessId)}/branches/${encodeURIComponent(props.branchId)}/pos-features`;
const current = ref<PosFeatureSetting>();
const draft = ref<PosFeatureSetting>();
const loading = ref(false);
const saving = ref(false);
const saved = ref(false);
const error = ref("");
const changes = computed(() =>
  Object.fromEntries(
    options.flatMap(([key]) =>
      draft.value && draft.value[key] !== current.value?.[key]
        ? [[key, draft.value[key]]]
        : [],
    ),
  ),
);

async function request(init?: RequestInit) {
  const result = await api<{ pos_feature_setting: PosFeatureSetting }>(
    endpoint,
    init,
  );
  current.value = result.pos_feature_setting;
  draft.value = { ...current.value };
}

async function load() {
  loading.value = true;
  error.value = "";
  try {
    await request();
  } catch (cause) {
    error.value =
      cause instanceof Error ? cause.message : "Could not load POS features.";
  } finally {
    loading.value = false;
  }
}

async function save() {
  if (saving.value || !Object.keys(changes.value).length) return;
  saving.value = true;
  saved.value = false;
  error.value = "";
  try {
    await request({ method: "PATCH", body: JSON.stringify(changes.value) });
    saved.value = true;
  } catch (cause) {
    error.value =
      cause instanceof Error ? cause.message : "Could not save POS features.";
  } finally {
    saving.value = false;
  }
}

onMounted(load);
watch(saving, (value) => emit("busy-change", value), { flush: "sync" });
</script>
