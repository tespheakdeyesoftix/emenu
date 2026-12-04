<script setup lang="ts">
import { computed } from "vue";
import {
  businessClassification,
  businessTypeGroups,
  businessTypeGroupLabel,
} from "../../../../shared/businessTypes";
const type = defineModel<string>({ required: true });
defineProps<{ disabled?: boolean }>();
const group = computed(
  () => businessClassification(type.value)?.businessTypeGroup || "",
);
</script>
<template>
  <div class="grid min-w-0 gap-3 sm:grid-cols-2">
    <label class="min-w-0">
      <span class="label">Business type</span>
      <select v-model="type" class="input" :disabled="disabled" required>
        <optgroup
          v-for="item in businessTypeGroups"
          :key="item.value"
          :label="item.label"
        >
          <option
            v-for="option in item.types"
            :key="option.business_type"
            :value="option.business_type"
          >
            {{ option.business_type }}
          </option>
        </optgroup>
      </select>
    </label>
    <label class="min-w-0">
      <span class="label">Business type group</span>
      <input
        :value="businessTypeGroupLabel(group)"
        class="input bg-black/[.03] text-black/60"
        readonly
      />
    </label>
  </div>
</template>
