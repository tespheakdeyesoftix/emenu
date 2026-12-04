<script setup lang="ts">
import { ref, watch } from "vue";
import { Badge, BottomSheet, Button } from "frappe-ui";
import { SlidersHorizontal } from "lucide-vue-next";
import ModalPanel from "../../components/ModalPanel.vue";
import { useBookingText } from "./bookingLabels";
const props = defineProps<{
  mobile: boolean;
  title: string;
  count?: number;
  invalid?: boolean;
}>();
const emit = defineEmits<{ show: []; apply: [] }>();
const { t } = useBookingText();
const open = ref(false);
function show() {
  emit("show");
  open.value = true;
}
function apply() {
  if (!props.invalid) {
    emit("apply");
    open.value = false;
  }
}
watch(
  () => props.mobile,
  () => {
    open.value = false;
  },
);
</script>
<template>
  <Button
    type="button"
    variant="outline"
    class="filter-trigger shrink-0"
    aria-haspopup="dialog"
    :aria-expanded="open"
    :aria-label="title"
    @click="show"
  >
    <template #prefix
      ><SlidersHorizontal :size="16" aria-hidden="true"
    /></template>
    {{ t("Filters", "តម្រង")
    }}<Badge v-if="count" theme="blue" size="sm" :label="count" class="ml-1" />
  </Button>
  <component
    :is="mobile ? BottomSheet : ModalPanel"
    :open="open"
    :title="title"
    @update:open="open = $event"
    @close="open = false"
  >
    <form
      data-no-sheet-drag
      class="grid gap-4"
      :class="{ 'booking-sheet-body': mobile }"
      @submit.prevent="apply"
    >
      <slot />
      <div
        class="sticky bottom-0 grid grid-cols-2 gap-2 border-t border-outline-gray-1 bg-surface-base py-3"
      >
        <Button
          type="button"
          size="lg"
          :label="t('Cancel', 'បោះបង់')"
          @click="open = false"
        />
        <Button
          type="submit"
          size="lg"
          theme="blue"
          variant="solid"
          :disabled="invalid"
          :label="t('Apply', 'អនុវត្ត')"
        />
      </div>
    </form>
  </component>
</template>
<style scoped>
.booking-sheet-body {
  padding: 0 1.25rem max(0.5rem, env(safe-area-inset-bottom));
}
@media (max-width: 767px) {
  .filter-trigger {
    min-height: 40px;
  }
}
</style>
