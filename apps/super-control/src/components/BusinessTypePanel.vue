<script setup lang="ts">
import { computed, ref, watch } from "vue";
import { api } from "../api";
import {
  businessClassification,
  type BusinessClassification,
} from "../../../../shared/businessTypes";
import BusinessTypeFields from "./BusinessTypeFields.vue";
const props = defineProps<{ businessId: string; businessType: string }>();
const emit = defineEmits<{ saved: [value: BusinessClassification] }>();
const selected = ref(props.businessType);
const saving = ref(false),
  error = ref("");
watch(
  () => props.businessType,
  (value) => {
    selected.value = value;
    error.value = "";
  },
);
const dirty = computed(() => selected.value !== props.businessType);
async function save() {
  const classification = businessClassification(selected.value);
  if (!dirty.value || !classification || saving.value) return;
  saving.value = true;
  error.value = "";
  try {
    const result = await api<BusinessClassification>(
      `/api/super/businesses/${props.businessId}/business-type`,
      { method: "PATCH", body: JSON.stringify(classification) },
    );
    emit("saved", result);
  } catch (cause) {
    error.value =
      cause instanceof Error ? cause.message : "Could not save business type";
  } finally {
    saving.value = false;
  }
}
</script>
<template>
  <section class="panel p-6">
    <h2 class="display m-0 text-xl font-extrabold">Business classification</h2>
    <form class="mt-5 grid gap-4" @submit.prevent="save">
      <BusinessTypeFields v-model="selected" :disabled="saving" />
      <p v-if="error" class="m-0 text-sm text-red-700" role="alert">
        {{ error }}
      </p>
      <div v-if="dirty" class="flex flex-wrap gap-2">
        <button class="btn-primary" type="submit" :disabled="saving">
          {{ saving ? "Saving…" : "Save business type" }}
        </button>
        <button
          class="btn-soft"
          type="button"
          :disabled="saving"
          @click="
            selected = businessType;
            error = '';
          "
        >
          Cancel
        </button>
      </div>
    </form>
  </section>
</template>
