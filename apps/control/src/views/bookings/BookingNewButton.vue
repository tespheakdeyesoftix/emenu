<script setup lang="ts">
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import { useBookingText } from "./bookingLabels";

defineProps<{
  unavailable: string;
  size?: "sm" | "md" | "lg";
}>();
defineEmits<{ create: [] }>();
const { t } = useBookingText();
</script>

<template>
  <ResponsiveActionButton
    type="button"
    variant="solid"
    :size="size"
    icon="lucide-plus"
    aria-haspopup="dialog"
    :label="t('New Booking', 'បង្កើតការកក់')"
    :disabled="!!unavailable"
    :title="unavailable || undefined"
    :aria-description="unavailable || undefined"
    @click="$emit('create')"
  />
</template>
