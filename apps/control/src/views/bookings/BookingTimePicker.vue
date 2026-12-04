<script setup lang="ts">
import { computed, nextTick, ref } from "vue";
import { Button, TimePicker } from "frappe-ui";
import { useBookingText } from "./bookingLabels";

const props = withDefaults(
  defineProps<{
    modelValue: string;
    options?: { value: string }[];
    interval?: number;
    clearLabel?: string;
  }>(),
  { interval: 15 },
);
const emit = defineEmits<{ "update:modelValue": [value: string] }>();
const { t } = useBookingText();
const picker = ref<InstanceType<typeof TimePicker>>();
const query = ref("");
const open = ref(false);

const choices = computed(() => {
  if (props.options?.length) return props.options;
  const interval = Math.max(1, props.interval);
  return Array.from({ length: Math.ceil(1440 / interval) }, (_, index) => {
    const minute = index * interval;
    const hour = String(Math.floor(minute / 60)).padStart(2, "0");
    return { value: hour + ":" + String(minute % 60).padStart(2, "0") };
  });
});
function matchesTime(value: string, search: string) {
  const [hour, minute] = value.split(":");
  if (/[ap]/.test(search)) {
    const meridiem = Number(hour) >= 12 ? "pm" : "am";
    const displayHour = String(Number(hour) % 12 || 12);
    return [
      displayHour + meridiem,
      displayHour + ":" + minute + meridiem,
      displayHour + minute + meridiem,
    ].some((label) => label === search || label === search + "m");
  }
  if (/[:.]/.test(search)) {
    const text = search.replace(".", ":");
    return value.startsWith(text) || value.replace(/^0/, "").startsWith(text);
  }
  if (search.length <= 2)
    return hour.startsWith(search) || String(Number(hour)) === search;
  const digits = search;
  const time = hour + minute;
  return time.startsWith(digits) || time.replace(/^0/, "").startsWith(digits);
}
const filtered = computed(() => {
  const search = query.value.toLowerCase().trim().replace(/\s/g, "");
  if (!search) return choices.value;
  return choices.value.filter((option) => matchesTime(option.value, search));
});
const noMatches = computed(
  () => !!query.value.trim() && !filtered.value.length,
);

function search(event: Event) {
  if (!(event.target instanceof HTMLInputElement)) return;
  query.value = event.target.value;
  open.value = true;
}
function updateOpen(value: boolean) {
  if (noMatches.value) {
    if (value) picker.value?.close();
    return;
  }
  open.value = value;
  if (!value) query.value = "";
}
function leave(event: FocusEvent) {
  if (
    event.relatedTarget instanceof Element &&
    event.relatedTarget.closest("[role=listbox]")
  )
    return;
  open.value = false;
  query.value = "";
}
function select(value: string) {
  query.value = "";
  emit("update:modelValue", value);
}
async function clear() {
  picker.value?.close();
  await nextTick();
  select("");
  await nextTick();
  picker.value?.focus({ preventScroll: true });
}
</script>

<template>
  <TimePicker
    ref="picker"
    :model-value="modelValue"
    :options="filtered"
    :open="open && !noMatches"
    :description="
      noMatches ? t('No matching times', 'រកមិនឃើញម៉ោងដែលត្រូវគ្នា') : undefined
    "
    @input="search"
    @focusout="leave"
    @update:open="updateOpen"
    @update:model-value="select"
  >
    <template v-if="clearLabel && modelValue" #suffix="{ disabled }">
      <Button
        type="button"
        size="xs"
        variant="ghost"
        icon="lucide-x"
        :aria-label="clearLabel"
        :tooltip="clearLabel"
        :disabled="disabled"
        @click="clear"
      />
    </template>
  </TimePicker>
</template>
